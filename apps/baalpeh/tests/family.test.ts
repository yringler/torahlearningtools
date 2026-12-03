import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { getTLTFamily, TLT_FAMILY_CONTRACT } from "../src/family/contract";
import type { ByHeartSettings, FromShell, TLTFamilyGlobal, ToShell, ToolId } from "../src/family/contract";
import {
  childrenKey, childrenMessage, createFamilyStore, DEFAULT_SETTINGS, familyFrom, fixedChildId, fixedChildView, guestAllowed,
  initialSignInGate, libraryOpener, libraryShown, mayLoadTurnstile, normalizeSettings, OUTSIDE_APP, opensLibraryPath,
  screenRedirect, showAndroidApp, showPricing, SIGN_IN_NEEDED, signInGateAfter, signInGateOnAttach, signInRequestBody,
  SUPPORTS, type ByHeartFamily, type SignInGate,
} from "../src/family/family";
import { bootRoute } from "../src/guest";

type FakeWindow = Window & { TLTFamily?: TLTFamilyGlobal };

/** A stand-in for `window` (the client tests run in node): an EventTarget, optionally with the app's global. */
const fakeWindow = (): FakeWindow => new EventTarget() as unknown as FakeWindow;

function fakeGlobal(settings: unknown, tool: ToolId = "byheart", contract: number = TLT_FAMILY_CONTRACT) {
  const posted: ToShell[] = [];
  const g = {
    contract, tool, settings, time: null, shell: { platform: "ios", version: "1.0.0" },
    post: (m: ToShell) => void posted.push(m),
  } as unknown as TLTFamilyGlobal;
  return { g, posted };
}

const attached = (w: FakeWindow): void => {
  w.dispatchEvent(new CustomEvent<FromShell>("tltfamily", { detail: { type: "attached" } }));
};

const settings = (s: Partial<ByHeartSettings>): ByHeartSettings => ({ ...DEFAULT_SETTINGS, ...s });

/** A family as the app would give it, posting into `posted`. */
function inApp(s: Partial<ByHeartSettings> = {}): { f: ByHeartFamily; posted: ToShell[] } {
  const { g, posted } = fakeGlobal(settings(s));
  return { f: familyFrom(g as TLTFamilyGlobal<"byheart">), posted };
}

describe("the contract copy", () => {
  it("is byte-identical to the canonical apps/family/contract/tlt-family.ts", () => {
    const here = dirname(fileURLToPath(import.meta.url));
    const copy = readFileSync(resolve(here, "../src/family/contract.ts"), "utf8");
    const canonical = readFileSync(resolve(here, "../../family/contract/tlt-family.ts"), "utf8");
    expect(copy).toBe(canonical);
  });
});

describe("outside the family app (no window.TLTFamily): exactly today's behavior", () => {
  it("stays OUTSIDE_APP with today's defaults and posts nothing", () => {
    const store = createFamilyStore();
    store.connect(fakeWindow());
    const f = store.get();
    expect(f).toBe(OUTSIDE_APP);
    expect(f.inApp).toBe(false);
    expect(f.settings).toEqual({ deviceChild: { kind: "ask" }, guestAllowed: true, libraryShown: true });
    expect(() => f.post(SIGN_IN_NEEDED)).not.toThrow();
  });

  it("keeps every decision as today", () => {
    const f = OUTSIDE_APP;
    expect(guestAllowed(f)).toBe(true);
    expect(libraryShown(f)).toBe(true);
    const open = () => undefined;
    expect(libraryOpener(open, f)).toBe(open);
    expect(opensLibraryPath(true, f)).toBe(true);
    expect(opensLibraryPath(false, f)).toBe(false);
    expect(fixedChildId(f)).toBeNull();
    expect(fixedChildView(f, [], false)).toEqual({ kind: "ask" });
    expect(fixedChildView(f, [{ id: "c1" }], true)).toEqual({ kind: "ask" });
    expect(screenRedirect({ s: "profiles" }, { kind: "ask" }, true)).toBe("keep");
    expect(screenRedirect({ s: "guest" }, { kind: "ask" }, true)).toBe("keep");
    expect(screenRedirect({ s: "home", id: "c2" }, { kind: "ask" }, true)).toBe("keep");
    expect(showPricing(f)).toBe(true);
    expect(showAndroidApp(f)).toBe(true);
    expect(mayLoadTurnstile(f)).toBe(true);
  });

  it("boots as today: the stored guest choice is honored", () => {
    for (const cachedUser of [false, true]) {
      expect(bootRoute({ verifyToken: null, guest: true, cachedUser })).toBe("guest");
      expect(bootRoute({ verifyToken: null, guest: true, cachedUser, guestAllowed: guestAllowed(OUTSIDE_APP) })).toBe("guest");
      expect(bootRoute({ verifyToken: null, guest: false, cachedUser, guestAllowed: true })).toBe(cachedUser ? "app" : "boot");
    }
    expect(bootRoute({ verifyToken: "t", guest: true, cachedUser: true, guestAllowed: true })).toBe("verify");
  });

  it("signs in with Turnstile: the form is open, needs the token, and sends it", () => {
    const gate = initialSignInGate(OUTSIDE_APP);
    expect(gate).toBe("open");
    expect(signInRequestBody("a@b.co", "learner", gate, null)).toBeNull();
    expect(signInRequestBody("a@b.co", "parent", gate, "tok")).toEqual({ email: "a@b.co", turnstileToken: "tok", as: "parent" });
    // Messages from the app mean nothing outside it.
    expect(signInGateAfter(gate, { type: "parentResult", ok: true })).toBe("open");
    expect(signInGateOnAttach(gate, OUTSIDE_APP)).toBe("open");
  });
});

describe("connecting to the app", () => {
  it("reads the global at once and says ready with the keys By Heart honors", () => {
    const w = fakeWindow();
    const { g, posted } = fakeGlobal(settings({ guestAllowed: false }));
    w.TLTFamily = g;
    const store = createFamilyStore();
    store.connect(w);
    expect(store.get().inApp).toBe(true);
    expect(store.get().settings.guestAllowed).toBe(false);
    expect(posted).toEqual([{ type: "ready", contract: 1, supports: ["deviceChild", "guestAllowed", "libraryShown"] }]);
    expect(SUPPORTS).toEqual(["deviceChild", "guestAllowed", "libraryShown"]);
    store.connect(w); // once per page
    expect(posted).toHaveLength(1);
  });

  it("ignores a global for another tool or another contract version", () => {
    for (const [tool, contract] of [["flashcards", 1], ["byheart", 2]] as const) {
      const w = fakeWindow();
      const { g, posted } = fakeGlobal(settings({ guestAllowed: false }), tool, contract);
      w.TLTFamily = g;
      expect(getTLTFamily("byheart", w)).toBeNull();
      const store = createFamilyStore();
      store.connect(w);
      expect(store.get()).toBe(OUTSIDE_APP);
      expect(posted).toEqual([]);
    }
  });

  it("attaches late on `attached`, notifying subscribers", () => {
    const w = fakeWindow();
    const store = createFamilyStore();
    let changes = 0;
    const unsubscribe = store.subscribe(() => changes++);
    store.connect(w);
    expect(store.get()).toBe(OUTSIDE_APP);
    attached(w); // no global yet: nothing happens
    expect(changes).toBe(0);
    const { g, posted } = fakeGlobal(settings({ libraryShown: false }));
    w.TLTFamily = g;
    attached(w);
    expect(changes).toBe(1);
    expect(store.get().inApp).toBe(true);
    expect(store.get().settings.libraryShown).toBe(false);
    expect(posted.map((m) => m.type)).toEqual(["ready"]);
    attached(w);
    expect(changes).toBe(1);
    unsubscribe();
  });

  it("never lets a throwing app break the page", () => {
    const { g } = fakeGlobal(DEFAULT_SETTINGS);
    const f = familyFrom({ ...g, post: () => { throw new Error("gone"); } } as unknown as TLTFamilyGlobal<"byheart">);
    expect(() => f.post(SIGN_IN_NEEDED)).not.toThrow();
  });

  it("reads malformed settings field by field, defaulting each", () => {
    expect(normalizeSettings(null)).toEqual(DEFAULT_SETTINGS);
    expect(normalizeSettings({})).toEqual(DEFAULT_SETTINGS);
    expect(normalizeSettings({ guestAllowed: "no", libraryShown: 0 })).toEqual(DEFAULT_SETTINGS);
    expect(normalizeSettings({ deviceChild: { kind: "fixed" } }).deviceChild).toEqual({ kind: "ask" });
    expect(normalizeSettings({ deviceChild: { kind: "fixed", childId: "" } }).deviceChild).toEqual({ kind: "ask" });
    expect(normalizeSettings({ deviceChild: { kind: "fixed", childId: "c1" }, guestAllowed: false, libraryShown: false })).toEqual({
      deviceChild: { kind: "fixed", childId: "c1" }, guestAllowed: false, libraryShown: false,
    });
  });
});

describe("guestAllowed", () => {
  it("false hides guest mode and boot ignores the stored guest choice", () => {
    const { f } = inApp({ guestAllowed: false });
    expect(guestAllowed(f)).toBe(false);
    const allowed = guestAllowed(f);
    expect(bootRoute({ verifyToken: null, guest: true, cachedUser: false, guestAllowed: allowed })).toBe("boot");
    expect(bootRoute({ verifyToken: null, guest: true, cachedUser: true, guestAllowed: allowed })).toBe("app");
    expect(bootRoute({ verifyToken: "t", guest: true, cachedUser: false, guestAllowed: allowed })).toBe("verify");
  });

  it("false sends a guest screen back to the picker (or the fixed child's Home)", () => {
    expect(screenRedirect({ s: "guest" }, { kind: "ask" }, false)).toBe("picker");
    expect(screenRedirect({ s: "guest" }, { kind: "child", id: "c1" }, false)).toEqual({ home: "c1" });
    expect(screenRedirect({ s: "home", id: "c1" }, { kind: "ask" }, false)).toBe("keep");
  });

  it("true (the default in the app) keeps guest mode", () => {
    const { f } = inApp({});
    expect(guestAllowed(f)).toBe(true);
    expect(bootRoute({ verifyToken: null, guest: true, cachedUser: false, guestAllowed: guestAllowed(f) })).toBe("guest");
    expect(screenRedirect({ s: "guest" }, { kind: "child", id: "c1" }, true)).toBe("keep");
  });
});

describe("libraryShown", () => {
  it("false gives no opener (no library entry) and /library falls back to the shell", () => {
    const { f } = inApp({ libraryShown: false });
    const open = () => undefined;
    expect(libraryOpener(open, f)).toBeNull();
    expect(opensLibraryPath(true, f)).toBe(false);
  });

  it("true keeps the library", () => {
    const { f } = inApp({ libraryShown: true });
    const open = () => undefined;
    expect(libraryOpener(open, f)).toBe(open);
    expect(opensLibraryPath(true, f)).toBe(true);
  });
});

describe("deviceChild", () => {
  const kids = [{ id: "c1", name: "Yossi" }, { id: "c2", name: "Chana" }];

  it("ask: the normal picker", () => {
    const { f } = inApp({ deviceChild: { kind: "ask" } });
    expect(fixedChildId(f)).toBeNull();
    expect(fixedChildView(f, kids, true)).toEqual({ kind: "ask" });
  });

  it("fixed: skips the picker and never shows another child", () => {
    const { f } = inApp({ deviceChild: { kind: "fixed", childId: "c2" } });
    expect(fixedChildId(f)).toBe("c2");
    const view = fixedChildView(f, kids, true);
    expect(view).toEqual({ kind: "child", id: "c2" });
    expect(screenRedirect({ s: "profiles" }, view, true)).toEqual({ home: "c2" });
    expect(screenRedirect({ s: "home", id: "c1" }, view, true)).toEqual({ home: "c2" });
    expect(screenRedirect({ s: "perek", id: "c2" }, view, true)).toBe("keep");
    // Known from the cached store before any sync: no wait.
    expect(fixedChildView(f, kids, false)).toEqual({ kind: "child", id: "c2" });
  });

  it("fixed to a child the account doesn't have: loading until synced, then Ask a parent", () => {
    const { f } = inApp({ deviceChild: { kind: "fixed", childId: "gone" } });
    expect(fixedChildView(f, kids, false)).toEqual({ kind: "loading" });
    expect(fixedChildView(f, kids, true)).toEqual({ kind: "missing" });
    expect(fixedChildView(f, [], true)).toEqual({ kind: "missing" });
    expect(screenRedirect({ s: "profiles" }, { kind: "missing" }, true)).toBe("keep");
  });

  it("children are reported as {id, name}, keyed so only list changes are posted again", () => {
    const profiles = kids.map((k) => ({ ...k, color: "#000", emoji: "🙂" }));
    expect(childrenMessage(profiles)).toEqual({ type: "children", children: kids });
    expect(childrenKey(profiles)).toBe(childrenKey(kids));
    expect(childrenKey([...kids, { id: "c3", name: "Dovid" }])).not.toBe(childrenKey(kids));
    expect(childrenKey([{ id: "c1", name: "Yosef" }, kids[1]!])).not.toBe(childrenKey(kids));
  });
});

describe("store text, links and third-party scripts inside the app", () => {
  it("hides PricingNote and AndroidAppSection, and never loads Turnstile", () => {
    const { f } = inApp({});
    expect(showPricing(f)).toBe(false);
    expect(showAndroidApp(f)).toBe(false);
    expect(mayLoadTurnstile(f)).toBe(false);
  });
});

describe("sign-in inside the app", () => {
  it("starts waiting: the form first asks the app for the parent PIN", () => {
    const { f } = inApp({});
    expect(initialSignInGate(f)).toBe("waiting");
    expect(SIGN_IN_NEEDED).toEqual({ type: "parentNeeded", reason: "signIn" });
  });

  it("waiting → ok only on parentResult{ok:true}; ok:false and other messages keep waiting", () => {
    const steps: [FromShell, SignInGate][] = [
      [{ type: "attached" }, "waiting"],
      [{ type: "time", time: { secondsLeft: 60, warning: true } }, "waiting"],
      [{ type: "stopping" }, "waiting"],
      [{ type: "parentResult", ok: false }, "waiting"],
      [{ type: "parentResult", ok: true }, "ok"],
      [{ type: "parentResult", ok: false }, "ok"], // once open, it stays open
    ];
    let gate: SignInGate = "waiting";
    for (const [msg, want] of steps) {
      gate = signInGateAfter(gate, msg);
      expect(gate).toBe(want);
    }
    expect(signInGateAfter("waiting", null)).toBe("waiting");
    expect(signInGateAfter("waiting", { type: "parentResult", ok: "yes" } as unknown as FromShell)).toBe("waiting");
  });

  it("an app that attaches after the form opened makes it ask too", () => {
    const { f } = inApp({});
    expect(signInGateOnAttach("open", f)).toBe("waiting");
    expect(signInGateOnAttach("ok", f)).toBe("ok");
  });

  it("can't be sent while waiting; once ok, it goes without turnstileToken", () => {
    expect(signInRequestBody("a@b.co", "learner", "waiting", null)).toBeNull();
    expect(signInRequestBody("a@b.co", "learner", "waiting", "tok")).toBeNull();
    const body = signInRequestBody("a@b.co", "parent", "ok", null);
    expect(body).toEqual({ email: "a@b.co", as: "parent" });
    expect(body && "turnstileToken" in body).toBe(false);
    expect(JSON.stringify(signInRequestBody("a@b.co", "learner", "ok", "stray"))).toBe('{"email":"a@b.co","as":"learner"}');
  });
});

describe("guest offers and the fixed child's parent entry (rendered)", () => {
  it("GuestOffer and the locked sheet show no guest offer without onGuest", async () => {
    const { createElement } = await import("react");
    const { renderToStaticMarkup } = await import("react-dom/server");
    const { GuestOffer, LockedSheet } = await import("../src/components/PerekGate");
    expect(renderToStaticMarkup(createElement(GuestOffer, { onGuest: () => undefined }))).toContain("Continue as a guest");
    expect(renderToStaticMarkup(createElement(GuestOffer, {}))).toBe("");
    const sheet = (onGuest?: () => void) => renderToStaticMarkup(createElement(LockedSheet, {
      perek: 3, frontier: 1, saved: false, testReady: false, onGoFrontier: () => undefined, onClose: () => undefined, ...(onGuest ? { onGuest } : {}),
    }));
    expect(sheet(() => undefined)).toContain("guest-offer");
    expect(sheet()).not.toContain("guest-offer");
    expect(sheet()).toContain("is waiting for you");
  });

  it("LearningApp hides guest offers through props, not CSS", () => {
    const src = readFileSync(resolve(dirname(fileURLToPath(import.meta.url)), "../src/LearningApp.tsx"), "utf8");
    expect(src).not.toContain("display:none");
    expect(src).not.toContain("<style>");
  });

  it("Home shows the parent sign-in only when given (the fixed child's Home)", async () => {
    const { createElement } = await import("react");
    const { renderToStaticMarkup } = await import("react-dom/server");
    const { MasechtaProvider } = await import("../src/components/MasechtaGate");
    const { Home } = await import("../src/screens/Home");
    const { newProfile } = await import("../src/storage");
    const { DEFAULT_MASECHTA_ID } = await import("../src/data");
    const noop = () => undefined;
    const render = (extra: Record<string, unknown>) => renderToStaticMarkup(createElement(MasechtaProvider, { id: DEFAULT_MASECHTA_ID },
      createElement(Home, {
        profile: newProfile("Dovi", 0), onStart: noop, onOpenMishnah: noop, onOpenPerek: noop, onChooseMasechta: noop, ...extra,
      })));
    expect(render({})).not.toContain("Sign in as parent");
    expect(render({ onParentSignIn: async () => undefined })).toContain("Parent? Sign in as parent");
  });

  it("LearningApp passes the parent entry to Home only for a fixed child", () => {
    const src = readFileSync(resolve(dirname(fileURLToPath(import.meta.url)), "../src/LearningApp.tsx"), "utf8");
    expect(src).toMatch(/fixed\.kind === "child" \? \{ onParentSignIn: \(\) => onParentSignIn\(account\.syncNow\) \} : \{\}/);
  });
});
