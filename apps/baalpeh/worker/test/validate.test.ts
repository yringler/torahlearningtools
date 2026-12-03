import { describe, expect, it } from "vitest";
import {
  childMeta,
  validateAuthRequest,
  validateFamilyLinkConfirm,
  validateFamilyLinkStart,
  validateFamilyNotice,
  validateFamilyRecoverConfirm,
  validateFamilyRecoverStart,
  validateSync,
} from "../lib/validate";

const base = { name: "Avi", color: "#336699", emoji: "🐮", sort: 0 };

describe("child settings", () => {
  it("has no break setting unless one is sent", () => {
    expect(childMeta({ ...base, settings: { fontScale: 1 } }, "meta").settings).toEqual({ fontScale: 1 });
  });

  it("drops the retired dailyMinutes that older clients send", () => {
    expect(childMeta({ ...base, settings: { fontScale: 1, dailyMinutes: 15 } }, "meta").settings).toEqual({ fontScale: 1 });
  });

  it("keeps breakMinutes in range", () => {
    expect(childMeta({ ...base, settings: { fontScale: 1, breakMinutes: 20 } }, "meta").settings).toEqual({ fontScale: 1, breakMinutes: 20 });
    expect(() => childMeta({ ...base, settings: { fontScale: 1, breakMinutes: 0 } }, "meta")).toThrow();
  });
});

describe("recite events", () => {
  const sync = (task: string) => validateSync({
    cursor: 0, children: [], records: [],
    events: [{ id: crypto.randomUUID(), childId: crypto.randomUUID(), at: Date.now(), day: "2026-11-03", type: "recite", task, perek: 2, mishnah: 1, step: 3, grade: "help", peeks: 1, ms: 4000 }],
  });

  it("accepts practice of a known mishnah", () => {
    const r = sync("practice");
    expect(r.ok).toBe(true);
    if (r.ok) expect(r.value.events[0]).toMatchObject({ type: "recite", task: "practice", step: 3 });
  });

  it("still rejects an unknown task", () => {
    expect(sync("cramming").ok).toBe(false);
  });
});

describe("perek records", () => {
  const p = (data: unknown) => validateSync({
    cursor: 0, children: [], events: [],
    records: [{ kind: "p", childId: crypto.randomUUID(), key: "2", updatedAt: Date.now(), data }],
  });

  it("accepts chains", () => {
    const r = p({ chainedThrough: 4, complete: false, chains: ["1-4", "5-6"] });
    expect(r.ok).toBe(true);
    if (r.ok) expect(r.value.records[0]?.data).toEqual({ chainedThrough: 4, complete: false, chains: ["1-4", "5-6"] });
  });

  it("rejects a non-array, a bad string, from > to and more than 64 entries", () => {
    expect(p({ chainedThrough: 0, complete: false, chains: "1-2" }).ok).toBe(false);
    expect(p({ chainedThrough: 0, complete: false, chains: ["1-x"] }).ok).toBe(false);
    expect(p({ chainedThrough: 0, complete: false, chains: [3] }).ok).toBe(false);
    expect(p({ chainedThrough: 0, complete: false, chains: ["0-2"] }).ok).toBe(false);
    expect(p({ chainedThrough: 0, complete: false, chains: ["3-1"] }).ok).toBe(false);
    expect(p({ chainedThrough: 0, complete: false, chains: Array.from({ length: 65 }, (_, i) => `${i + 1}-${i + 1}`) }).ok).toBe(false);
    expect(p({ chainedThrough: 0, complete: false, chains: Array.from({ length: 64 }, (_, i) => `${i + 1}-${i + 1}`) }).ok).toBe(true);
  });

  it("leaves an absent chains key absent", () => {
    const r = p({ chainedThrough: 2, complete: false });
    expect(r.ok).toBe(true);
    if (r.ok) expect("chains" in (r.value.records[0]?.data ?? {})).toBe(false);
  });
});

describe("perek-level recite ranges", () => {
  const ev = (extra: Record<string, unknown>) => validateSync({
    cursor: 0, children: [], records: [],
    events: [{ id: crypto.randomUUID(), childId: crypto.randomUUID(), at: Date.now(), day: "2026-11-03", type: "recite", task: "perek-chain", perek: 2, mishnah: null, step: 9, grade: "pass", peeks: 0, ms: 4000, ...extra }],
  });

  it("accepts from/to, rejects from > to, and still accepts an event without them", () => {
    const r = ev({ from: 5, to: 7 });
    expect(r.ok).toBe(true);
    if (r.ok) expect(r.value.events[0]).toMatchObject({ task: "perek-chain", from: 5, to: 7 });
    expect(ev({ from: 7, to: 5 }).ok).toBe(false);
    expect(ev({ from: 0, to: 5 }).ok).toBe(false);
    const old = ev({});
    expect(old.ok).toBe(true);
    if (old.ok) expect("from" in (old.value.events[0] ?? {})).toBe(false);
  });
});

describe("multi-masechta keys and ids", () => {
  const rec = (kind: "m" | "p", key: string) => {
    const data = kind === "m" ? { stepIndex: 1, state: "learning", fails: {} } : { chainedThrough: 1, complete: false };
    return validateSync({ cursor: 0, children: [], events: [], records: [{ kind, childId: crypto.randomUUID(), key, updatedAt: Date.now(), data }] });
  };

  it("accepts Berakhot's unqualified keys and other masechtos' qualified keys", () => {
    for (const k of ["1:2", "peah/1:2", "demai/7:8", "bava_kamma/10:3"]) expect(rec("m", k).ok, k).toBe(true);
    for (const k of ["1", "peah/1", "demai/7"]) expect(rec("p", k).ok, k).toBe(true);
  });

  it("rejects berakhot/ keys and bad shapes", () => {
    for (const k of ["berakhot/1:2", "Peah/1:2", "peah/", "peah/1:2:3", "../1:2", "1234:1", "peah/1:1000", "peah/1", "x"]) expect(rec("m", k).ok, k).toBe(false);
    for (const k of ["berakhot/1", "Peah/1", "peah/", "peah/1:2", "../1", "1000"]) expect(rec("p", k).ok, k).toBe(false);
  });

  it("keeps a valid lastMasechta and rejects an invalid one", () => {
    expect(childMeta({ ...base, settings: { fontScale: 1, lastMasechta: "peah" } }, "meta").settings).toEqual({ fontScale: 1, lastMasechta: "peah" });
    for (const v of ["Peah", "p", "../x", 3, null, "a".repeat(33)]) {
      expect(() => childMeta({ ...base, settings: { fontScale: 1, lastMasechta: v } }, "meta"), String(v)).toThrow();
    }
  });

  it("keeps a valid libraryPlace and rejects an invalid one", () => {
    expect(childMeta({ ...base, settings: { fontScale: 1, libraryPlace: "peah/2/3" } }, "meta").settings).toEqual({ fontScale: 1, libraryPlace: "peah/2/3" });
    for (const v of ["peah/0/1", "peah/2", "../x/1/1", "Peah/1/1", "peah/1/1/1", "peah/01/1", 3, null]) {
      expect(() => childMeta({ ...base, settings: { fontScale: 1, libraryPlace: v } }, "meta"), String(v)).toThrow();
    }
  });

  it("validates and carries event.masechta on every event type; absent stays absent", () => {
    const env = { id: crypto.randomUUID(), childId: crypto.randomUUID(), at: Date.now(), day: "2026-11-03" };
    const bodies = [
      { type: "recite", task: "learn", perek: 1, mishnah: 1, step: 0, grade: "pass", peeks: 0, ms: 1000 },
      { type: "check", scope: "mishnah", perek: 1, mishnah: 1, through: null, grade: "pass", slipped: [], slipWords: 0 },
      { type: "session", startedAt: Date.now() - 1000, ms: 1000, steps: 1 },
      { type: "reset", perek: 1, mishnah: 1 },
    ];
    for (const b of bodies) {
      const withM = validateSync({ cursor: 0, children: [], records: [], events: [{ ...env, ...b, masechta: "peah" }] });
      expect(withM.ok, b.type).toBe(true);
      if (withM.ok) expect(withM.value.events[0]?.masechta).toBe("peah");
      const without = validateSync({ cursor: 0, children: [], records: [], events: [{ ...env, ...b }] });
      expect(without.ok).toBe(true);
      if (without.ok) expect("masechta" in (without.value.events[0] ?? {})).toBe(false);
      for (const bad of ["Peah", "../x", 1, null]) {
        expect(validateSync({ cursor: 0, children: [], records: [], events: [{ ...env, ...b, masechta: bad }] }).ok, `${b.type} ${String(bad)}`).toBe(false);
      }
    }
  });
});

describe("auth request: optional turnstileToken (tokenless lane)", () => {
  it("accepts a missing token and keeps a present one", () => {
    expect(validateAuthRequest({ email: "A@B.cd " })).toEqual({ ok: true, value: { email: "a@b.cd", as: "learner" } });
    expect(validateAuthRequest({ email: "a@b.cd", turnstileToken: "t", as: "parent" })).toEqual({
      ok: true,
      value: { email: "a@b.cd", turnstileToken: "t", as: "parent" },
    });
  });

  it("refuses a present but empty, oversize or non-string token", () => {
    for (const turnstileToken of ["", "x".repeat(2049), 1, null]) {
      expect(validateAuthRequest({ email: "a@b.cd", turnstileToken }).ok).toBe(false);
    }
  });
});

describe("family validators", () => {
  const installId = "0F8FAD5B-D9CB-469F-A165-70867728950E";

  it("link/start: normalizes email and installId, cleans the label", () => {
    const r = validateFamilyLinkStart({ email: " Dad@Example.com", installId, platform: "ios", label: "  Yossi's‮\u0007  tablet ", extra: 1 });
    expect(r).toEqual({
      ok: true,
      value: { email: "dad@example.com", installId: installId.toLowerCase(), platform: "ios", label: "Yossi's tablet" },
    });
  });

  it("link/start: refuses bad fields", () => {
    const good = { email: "a@b.cd", installId, platform: "android", label: "Tab" };
    for (const bad of [
      { email: "x" },
      { installId: "nope" },
      { installId: installId.slice(0, -1) },
      { platform: "web" },
      { label: "" },
      { label: "‮" },
      { label: "é".repeat(41) },
      { label: 5 },
    ]) {
      expect(validateFamilyLinkStart({ ...good, ...bad }).ok, JSON.stringify(bad)).toBe(false);
    }
    expect(validateFamilyLinkStart({ ...good, label: "é".repeat(40) }).ok).toBe(true);
  });

  it("confirms: a 6-digit code, spaces ignored; tz dropped when unknown", () => {
    expect(validateFamilyLinkConfirm({ email: "a@b.cd", installId, code: "123 456" })).toEqual({
      ok: true,
      value: { email: "a@b.cd", installId: installId.toLowerCase(), code: "123456" },
    });
    expect(validateFamilyLinkConfirm({ email: "a@b.cd", installId, code: "12345" }).ok).toBe(false);
    expect(validateFamilyRecoverConfirm({ code: "654321", tz: "Europe/London" })).toEqual({ ok: true, value: { code: "654321", tz: "Europe/London" } });
    expect(validateFamilyRecoverConfirm({ code: "654321", tz: "Mars/Base" })).toEqual({ ok: true, value: { code: "654321" } });
    expect(validateFamilyRecoverStart({})).toEqual({ ok: true, value: {} });
    // The family app sends whole-hour offsets as Etc/GMT±N (inverted sign), or UTC.
    for (const z of ["Etc/GMT-14", "Etc/GMT-2", "Etc/GMT+5", "Etc/GMT+12", "UTC"]) {
      expect(validateFamilyRecoverStart({ tz: z }), z).toEqual({ ok: true, value: { tz: z } });
    }
    expect(validateFamilyRecoverStart({ tz: "Etc/GMT+99" })).toEqual({ ok: true, value: {} });
    expect(validateFamilyRecoverStart([]).ok).toBe(false);
  });

  it("notices: kind, and detail.wrongTries only for pin_guessing", () => {
    expect(validateFamilyNotice({ kind: "pin_guessing", detail: { wrongTries: 12, x: 1 } })).toEqual({
      ok: true,
      value: { kind: "pin_guessing", detail: { wrongTries: 12 } },
    });
    expect(validateFamilyNotice({ kind: "pin_changed", detail: { wrongTries: 12 } })).toEqual({ ok: true, value: { kind: "pin_changed" } });
    expect(validateFamilyNotice({ kind: "pin_guessing", detail: { wrongTries: 1.5 } }).ok).toBe(false);
    expect(validateFamilyNotice({ kind: "other" }).ok).toBe(false);
  });
});
