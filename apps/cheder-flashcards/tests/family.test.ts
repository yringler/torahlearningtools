import { describe, expect, it } from "vitest";
import { getTLTFamily, TLT_FAMILY_CONTRACT } from "../src/family/contract";
import type { FlashcardsSettings, FromShell, TLTFamilyGlobal, ToShell, ToolId } from "../src/family/contract";
import {
  connectFamily, DEFAULT_SETTINGS, isListOpen, normalizeSettings, plainLabel, showNewMix, SUPPORTS,
} from "../src/family/family";
import { COURSE, testsFor } from "../src/courses";

type FakeWindow = Window & { TLTFamily?: TLTFamilyGlobal };

/** A stand-in for `window`: an EventTarget, optionally with the app's global. */
function fakeWindow(): FakeWindow {
  return new EventTarget() as unknown as FakeWindow;
}

function fakeGlobal(settings: unknown, tool: ToolId = "flashcards", contract: number = TLT_FAMILY_CONTRACT) {
  const posted: ToShell[] = [];
  const g = {
    contract, tool, settings, time: null, shell: { platform: "android", version: "1.0.0" },
    post: (m: ToShell) => void posted.push(m),
  } as unknown as TLTFamilyGlobal;
  return { g, posted };
}

const attach = (w: FakeWindow): void => {
  w.dispatchEvent(new CustomEvent<FromShell>("tltfamily", { detail: { type: "attached" } }));
};

const limited = (n: number | null, lockMix = false): FlashcardsSettings => ({ listsOpenUpTo: n, lockMix });

describe("outside the family app (no window.TLTFamily)", () => {
  it("uses today's behavior: every list open, New mix shown, nothing posted", () => {
    const w = fakeWindow();
    const family = connectFamily(() => { throw new Error("no attach outside the app"); }, w);
    expect(family.inApp).toBe(false);
    expect(family.settings).toEqual(DEFAULT_SETTINGS);
    expect(DEFAULT_SETTINGS).toEqual({ listsOpenUpTo: null, lockMix: false });
    for (const t of testsFor(COURSE)) expect(isListOpen(t.list, family.settings)).toBe(true);
    expect(showNewMix(family.settings)).toBe(true);
    // Calls are harmless no-ops.
    family.activity("Learned List 1 א", "lesson");
    family.setBusy(true);
    family.setBusy(false);
  });

  it("ignores a global for another tool or contract version", () => {
    for (const [tool, contract] of [["byheart", 1], ["flashcards", 2]] as const) {
      const w = fakeWindow();
      const { g, posted } = fakeGlobal(limited(1, true), tool, contract);
      w.TLTFamily = g;
      expect(getTLTFamily("flashcards", w)).toBeNull();
      const family = connectFamily(undefined, w);
      expect(family.inApp).toBe(false);
      expect(family.settings).toEqual(DEFAULT_SETTINGS);
      family.setBusy(true);
      expect(posted).toEqual([]);
    }
  });
});

describe("inside the family app", () => {
  it("reads the settings and says ready with the keys it honors", () => {
    const w = fakeWindow();
    const { g, posted } = fakeGlobal({ listsOpenUpTo: 3, lockMix: true });
    w.TLTFamily = g;
    let late = 0;
    const family = connectFamily(() => late++, w);
    expect(family.inApp).toBe(true);
    expect(family.settings).toEqual({ listsOpenUpTo: 3, lockMix: true });
    expect(posted).toEqual([{ type: "ready", contract: 1, supports: ["listsOpenUpTo", "lockMix"] }]);
    expect(SUPPORTS).toEqual(["listsOpenUpTo", "lockMix"]);
    expect(late).toBe(0); // attached at once: no redraw needed
  });

  it("attaches late on the shell's `attached` event and asks for a redraw", () => {
    const w = fakeWindow();
    let late = 0;
    const family = connectFamily(() => late++, w);
    expect(family.inApp).toBe(false);
    family.setBusy(true); // a quiz started before the shell attached
    const { g, posted } = fakeGlobal({ listsOpenUpTo: 2, lockMix: false });
    w.TLTFamily = g;
    attach(w);
    expect(family.inApp).toBe(true);
    expect(family.settings).toEqual({ listsOpenUpTo: 2, lockMix: false });
    expect(late).toBe(1);
    expect(posted).toEqual([
      { type: "ready", contract: 1, supports: ["listsOpenUpTo", "lockMix"] },
      { type: "busy", busy: true },
    ]);
    attach(w); // only once
    expect(late).toBe(1);
  });

  it("posts busy only when it changes", () => {
    const w = fakeWindow();
    const { g, posted } = fakeGlobal({ listsOpenUpTo: null, lockMix: false });
    w.TLTFamily = g;
    const family = connectFamily(undefined, w);
    posted.length = 0;
    family.setBusy(false);
    family.setBusy(true);
    family.setBusy(true);
    family.setBusy(false);
    expect(posted).toEqual([{ type: "busy", busy: true }, { type: "busy", busy: false }]);
  });

  it("posts activity as plain text (no bidi isolates)", () => {
    const w = fakeWindow();
    const { g, posted } = fakeGlobal({ listsOpenUpTo: null, lockMix: false });
    w.TLTFamily = g;
    const family = connectFamily(undefined, w);
    const label = COURSE.weeks[4]?.label ?? "";
    family.activity(`${label} test: 11 / 12`, "test");
    family.activity(`Learned ${label}`, "lesson");
    expect(posted.slice(1)).toEqual([
      { type: "activity", text: "List 2 ב test: 11 / 12", kind: "test" },
      { type: "activity", text: "Learned List 2 ב", kind: "lesson" },
    ]);
    expect(plainLabel("⁨א⁩")).toBe("א");
  });

  it("never lets a throwing shell break the page", () => {
    const w = fakeWindow();
    const { g } = fakeGlobal({ listsOpenUpTo: null, lockMix: false });
    w.TLTFamily = { ...g, post: () => { throw new Error("gone"); } };
    const family = connectFamily(undefined, w);
    expect(() => family.setBusy(true)).not.toThrow();
  });
});

describe("listsOpenUpTo", () => {
  it("opens lists 1..N and locks the rest; null opens all", () => {
    const lists = testsFor(COURSE).map((t) => t.list);
    expect(lists.filter((l) => isListOpen(l, limited(3)))).toEqual([1, 2, 3]);
    expect(lists.filter((l) => isListOpen(l, limited(1)))).toEqual([1]);
    expect(lists.filter((l) => isListOpen(l, limited(null)))).toEqual(lists);
    expect(lists.filter((l) => isListOpen(l, limited(99)))).toEqual(lists);
  });

  it("reads a malformed value as all open", () => {
    for (const v of [0, -1, 2.5, "3", null, undefined, Number.NaN]) {
      expect(normalizeSettings({ listsOpenUpTo: v, lockMix: false }).listsOpenUpTo).toBeNull();
    }
    expect(normalizeSettings({ listsOpenUpTo: 4 }).listsOpenUpTo).toBe(4);
    expect(normalizeSettings(null)).toEqual(DEFAULT_SETTINGS);
    expect(normalizeSettings("x")).toEqual(DEFAULT_SETTINGS);
  });
});

describe("lockMix", () => {
  it("hides New mix only when the parent locked it", () => {
    expect(showNewMix(limited(null, false))).toBe(true);
    expect(showNewMix(limited(null, true))).toBe(false);
    expect(normalizeSettings({ lockMix: "yes" }).lockMix).toBe(false);
    expect(normalizeSettings({ lockMix: true }).lockMix).toBe(true);
  });
});
