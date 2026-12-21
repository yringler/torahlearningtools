/** Family app parent email link (docs/family-app/04-parent-auth.md §6.6). */
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { ApiError, FamilyCodeSentResponse, FamilyDeviceResponse, FamilyLinkConfirmResponse } from "../../shared/api";
import { hmacHex } from "../lib/crypto";
import { db, login, mockTurnstile, req, sentEmails, sha256, testEnv, uniqueEmail, uniqueIp, type ReqOptions, type SentEmail } from "./helpers";

const BASE = "/api/family/v1";

beforeEach(() => {
  mockTurnstile(true);
});
afterEach(() => {
  vi.restoreAllMocks();
});

async function err(res: Response): Promise<ApiError> {
  return res.json<ApiError>();
}

/** A native-app request: no Origin, no cookie. */
function fam(path: string, o: ReqOptions & { token?: string } = {}): Promise<Response> {
  const headers = { ...(o.headers ?? {}) };
  if (o.token) headers.Authorization = `Bearer ${o.token}`;
  return req(BASE + path, { origin: null, ...o, headers });
}

/** Every email provider call fails (Resend answers 500). */
function failEmails(): void {
  vi.restoreAllMocks();
  vi.spyOn(globalThis, "fetch").mockResolvedValue(new Response("{\"message\":\"down\"}", { status: 500 }));
  vi.spyOn(console, "error").mockImplementation(() => {});
}

function okEmails(): void {
  vi.restoreAllMocks();
  mockTurnstile(true);
}

function mailsTo(email: string, since = 0): SentEmail[] {
  return sentEmails.slice(since).filter((m) => m.to === email);
}

function lastMail(email: string): SentEmail {
  const m = [...sentEmails].reverse().find((x) => x.to === email);
  if (!m) throw new Error("no email to " + email);
  return m;
}

function codeOf(m: SentEmail): string {
  const code = /^(\d{6}) /.exec(m.subject)?.[1];
  if (!code) throw new Error("no code in " + m.subject);
  return code;
}

function wrongOf(code: string): string {
  return code === "000000" ? "111111" : "000000";
}

/** The rate_limits key `limit()` uses, so a test can skip past the hourly window to reach the daily one. */
async function rlKey(name: string, subject: string): Promise<string> {
  return `${name}:${(await hmacHex(testEnv.AUTH_SECRET, "rl:" + subject)).slice(0, 32)}`;
}
async function clearLimit(name: string, subject: string): Promise<void> {
  await db.prepare("DELETE FROM rate_limits WHERE key = ?1").bind(await rlKey(name, subject)).run();
}

interface Linkup {
  email: string;
  installId: string;
  label: string;
}

function startLink(l: Partial<Linkup> & { email: string; installId: string }, o: ReqOptions = {}) {
  return fam("/link/start", { body: { email: l.email, installId: l.installId, platform: "android", label: l.label ?? "Yossi's tablet" }, ...o });
}

function confirmLink(email: string, installId: string, code: string, o: ReqOptions = {}) {
  return fam("/link/confirm", { body: { email, installId, code }, ...o });
}

/** A linked device: its token, id and the address. */
async function linked(label = "Yossi's tablet"): Promise<{ token: string; deviceId: string; email: string; installId: string }> {
  const email = uniqueEmail("fam");
  const installId = crypto.randomUUID();
  const r1 = await startLink({ email, installId, label });
  if (r1.status !== 200) throw new Error("link/start " + r1.status + " " + (await r1.text()));
  const r2 = await confirmLink(email, installId, codeOf(lastMail(email)));
  if (r2.status !== 200) throw new Error("link/confirm " + r2.status + " " + (await r2.text()));
  const b = await r2.json<FamilyLinkConfirmResponse>();
  return { token: b.token, deviceId: b.deviceId, email, installId };
}

function noCookie(res: Response): void {
  expect(res.headers.getSetCookie()).toEqual([]);
}

describe("link", () => {
  it("happy path: code email, confirm, device; only hashes stored", async () => {
    const email = uniqueEmail("fam");
    const installId = crypto.randomUUID();
    const before = sentEmails.length;
    const r1 = await startLink({ email: `  ${email.toUpperCase()} `, installId: installId.toUpperCase(), label: "Yossi's‮ tablet" });
    expect(r1.status).toBe(200);
    const b1 = await r1.json<FamilyCodeSentResponse>();
    expect(b1).toEqual({ ok: true, sentTo: `f•••@example.com`, expiresInSec: 900 });
    const mine = mailsTo(email, before);
    expect(mine).toHaveLength(1);
    const mail = mine[0]!;
    expect(mail.from).toBe("Family Test <family@app.test>");
    const code = codeOf(mail);
    expect(mail.subject).toBe(`${code} is your Torah Learning Tools code`);
    expect(mail.text).toContain(`${code.slice(0, 3)} ${code.slice(3)}`);
    expect(mail.text).toContain(`"Yossi's tablet"`);
    expect(mail.text).toContain("Only the newest code works. It expires in 15 minutes.");
    expect(mail.text).toContain("(UTC)");
    expect(mail.text).toContain("f•••@example.com");
    expect(mail.text).not.toMatch(/https?:\/\//);
    expect(mail.html).toContain("Torah Learning Tools");

    const codeRow = await db.prepare("SELECT * FROM family_codes WHERE install_id = ?1").bind(installId).first<Record<string, unknown>>();
    expect(codeRow).toMatchObject({ purpose: "link", email, attempts: 0, consumed_at: null, label: "Yossi's tablet", platform: "android" });
    expect(Object.values(codeRow!).map(String).join("|")).not.toContain(code);

    const r2 = await confirmLink(email, installId, `${code.slice(0, 3)} ${code.slice(3)}`);
    expect(r2.status).toBe(200);
    noCookie(r2);
    const b2 = await r2.json<FamilyLinkConfirmResponse>();
    expect(b2.email).toBe(email);
    expect(b2.token).toHaveLength(43);
    const dev = await db.prepare("SELECT * FROM family_devices WHERE install_id = ?1").bind(installId).first<Record<string, unknown>>();
    expect(dev).toMatchObject({ id: b2.deviceId, email, label: "Yossi's tablet", platform: "android", token_hash: await sha256(b2.token) });
    expect(Object.values(dev!).map(String).join("|")).not.toContain(b2.token);

    const g = await fam("/device", { token: b2.token });
    expect(g.status).toBe(200);
    expect(await g.json<FamilyDeviceResponse>()).toEqual({
      deviceId: b2.deviceId,
      sentTo: "f•••@example.com",
      label: "Yossi's tablet",
      linkedAt: dev!.created_at,
    });

    // The code works once.
    expect((await err(await confirmLink(email, installId, code))).error).toBe("code_expired");
  });

  it("a re-link from the same installation replaces the device", async () => {
    const a = await linked();
    const r1 = await startLink({ email: a.email, installId: a.installId, label: "New name" });
    expect(r1.status).toBe(200);
    const r2 = await confirmLink(a.email, a.installId, codeOf(lastMail(a.email)));
    const b = await r2.json<FamilyLinkConfirmResponse>();
    expect(b.deviceId).not.toBe(a.deviceId);
    expect((await fam("/device", { token: a.token })).status).toBe(401);
    expect((await (await fam("/device", { token: b.token })).json<FamilyDeviceResponse>()).label).toBe("New name");
    expect((await db.prepare("SELECT COUNT(*) AS n FROM family_devices WHERE install_id = ?1").bind(a.installId).first<{ n: number }>())!.n).toBe(1);
  });

  it("5 wrong codes consume the code", async () => {
    const email = uniqueEmail("fam");
    const installId = crypto.randomUUID();
    await startLink({ email, installId });
    const code = codeOf(lastMail(email));
    for (const left of [4, 3, 2, 1, 0]) {
      const r = await confirmLink(email, installId, wrongOf(code));
      expect(r.status).toBe(400);
      const b = await err(r);
      expect(b.error).toBe("invalid_code");
      expect(b.attemptsLeft).toBe(left);
    }
    const right = await confirmLink(email, installId, code);
    expect(right.status).toBe(400);
    expect((await err(right)).error).toBe("code_expired");
  });

  it("a new code supersedes the old one", async () => {
    const email = uniqueEmail("fam");
    const installId = crypto.randomUUID();
    await startLink({ email, installId });
    const first = codeOf(lastMail(email));
    await startLink({ email, installId });
    const second = codeOf(lastMail(email));
    const rows = await db.prepare("SELECT consumed_at FROM family_codes WHERE install_id = ?1 ORDER BY created_at, rowid").bind(installId).all<{ consumed_at: number | null }>();
    expect(rows.results.map((r) => r.consumed_at === null)).toEqual([false, true]);
    if (first !== second) expect((await err(await confirmLink(email, installId, first))).error).toBe("invalid_code");
    expect((await confirmLink(email, installId, second)).status).toBe(200);
  });

  it("an expired code is code_expired", async () => {
    const email = uniqueEmail("fam");
    const installId = crypto.randomUUID();
    await startLink({ email, installId });
    await db.prepare("UPDATE family_codes SET expires_at = ?2 WHERE install_id = ?1").bind(installId, Date.now() - 1).run();
    expect((await err(await confirmLink(email, installId, codeOf(lastMail(email))))).error).toBe("code_expired");
  });

  it("a code is bound to its installId (another install can't use it)", async () => {
    const email = uniqueEmail("fam");
    const installId = crypto.randomUUID();
    await startLink({ email, installId });
    const code = codeOf(lastMail(email));
    const other = await confirmLink(email, crypto.randomUUID(), code);
    expect(other.status).toBe(400);
    expect((await err(other)).error).toBe("code_expired");
    // ...nor with another address.
    expect((await err(await confirmLink(uniqueEmail(), installId, code))).error).toBe("code_expired");
    expect((await confirmLink(email, installId, code)).status).toBe(200);
  });

  it("a send failure returns 502 email_failed and leaves no live code", async () => {
    const email = uniqueEmail("fam");
    const installId = crypto.randomUUID();
    failEmails();
    const r = await startLink({ email, installId });
    expect(r.status).toBe(502);
    expect((await err(r)).error).toBe("email_failed");
    const row = await db.prepare("SELECT consumed_at FROM family_codes WHERE install_id = ?1").bind(installId).first<{ consumed_at: number | null }>();
    expect(row!.consumed_at).not.toBeNull();
  });

  it("validates its bodies", async () => {
    const good = { email: uniqueEmail(), installId: crypto.randomUUID(), platform: "ios", label: "iPad" };
    for (const body of [
      { ...good, email: "nope" },
      { ...good, installId: "not-a-uuid" },
      { ...good, platform: "windows" },
      { ...good, label: "" },
      { ...good, label: "\u0000\u0001 " },
      { ...good, label: "x".repeat(41) },
      "string",
    ]) {
      const r = await fam("/link/start", { body });
      expect(r.status).toBe(400);
      expect((await err(r)).error).toBe("bad_request");
    }
    expect((await fam("/link/start", { body: { ...good, label: "x".repeat(40) } })).status).toBe(200);
    expect((await err(await fam("/link/confirm", { body: { email: good.email, installId: good.installId, code: "12345" } }))).error).toBe("bad_request");
  });

  it("escapes the label in the HTML", async () => {
    const email = uniqueEmail("fam");
    await startLink({ email, installId: crypto.randomUUID(), label: `<b>"Avi"</b>` });
    const m = lastMail(email);
    expect(m.html).not.toContain("<b>");
    expect(m.html).toContain("&#60;b&#62;");
  });
});

describe("bearer auth", () => {
  it("is required on every authenticated route, and a deleted device gives 401", async () => {
    const d = await linked();
    const routes: [string, ReqOptions][] = [
      ["/recover/start", { body: {} }],
      ["/recover/confirm", { body: { code: "123456" } }],
      ["/notices", { body: { kind: "pin_changed" } }],
      ["/device", {}],
      ["/device", { method: "DELETE" }],
    ];
    for (const [path, o] of routes) {
      for (const auth of [undefined, "Bearer", "Bearer short", `Basic ${d.token}`, `Bearer ${"A".repeat(43)}`]) {
        const r = await fam(path, { ...o, headers: auth ? { Authorization: auth } : {} });
        expect(r.status, `${path} ${auth}`).toBe(401);
        expect((await err(r)).error).toBe("unauthorized");
      }
    }
    expect((await fam("/device", { method: "DELETE", token: d.token })).status).toBe(204);
    for (const [path, o] of routes) {
      const r = await fam(path, { ...o, token: d.token });
      expect(r.status, path).toBe(401);
    }
  });

  it("updates last_seen_at at most once a day", async () => {
    const d = await linked();
    const t0 = Date.now() - 2 * 86_400_000;
    await db.prepare("UPDATE family_devices SET last_seen_at = ?2 WHERE id = ?1").bind(d.deviceId, t0).run();
    await fam("/device", { token: d.token });
    const seen = (await db.prepare("SELECT last_seen_at FROM family_devices WHERE id = ?1").bind(d.deviceId).first<{ last_seen_at: number }>())!.last_seen_at;
    expect(seen).toBeGreaterThan(Date.now() - 60_000);
    const t1 = Date.now() - 3_600_000;
    await db.prepare("UPDATE family_devices SET last_seen_at = ?2 WHERE id = ?1").bind(d.deviceId, t1).run();
    await fam("/device", { token: d.token });
    expect((await db.prepare("SELECT last_seen_at FROM family_devices WHERE id = ?1").bind(d.deviceId).first<{ last_seen_at: number }>())!.last_seen_at).toBe(t1);
  });
});

describe("recover", () => {
  it("start emails a code to the linked address in the parent's tz; confirm sends the reset notice", async () => {
    const d = await linked("Kids iPad");
    const before = sentEmails.length;
    const r1 = await fam("/recover/start", { token: d.token, body: { tz: "America/New_York" } });
    expect(r1.status).toBe(200);
    expect(await r1.json<FamilyCodeSentResponse>()).toEqual({ ok: true, sentTo: "f•••@example.com", expiresInSec: 900 });
    const m = lastMail(d.email);
    const code = codeOf(m);
    expect(m.subject).toBe(`${code} is your code to reset the parent PIN on Kids iPad`);
    expect(m.text).toContain("Someone tapped Forgot PIN");
    expect(m.text).toContain("(America/New_York)");

    const r2 = await fam("/recover/confirm", { token: d.token, body: { code, tz: "Not/AZone" } });
    expect(r2.status).toBe(200);
    expect(await r2.json()).toEqual({ ok: true });
    const mine = mailsTo(d.email, before);
    expect(mine).toHaveLength(2);
    expect(mine[1]!.subject).toBe("Your parent PIN was reset");
    expect(mine[1]!.text).toContain("Kids iPad");
    expect(mine[1]!.text).toContain("(UTC)");
    expect((await err(await fam("/recover/confirm", { token: d.token, body: { code } }))).error).toBe("code_expired");
  });

  it("start works with no body at all", async () => {
    const d = await linked();
    const r = await req(BASE + "/recover/start", { method: "POST", origin: null, headers: { Authorization: `Bearer ${d.token}` } });
    expect(r.status).toBe(200);
  });

  it("confirm refuses and keeps the code when the notice can't be sent", async () => {
    const d = await linked();
    await fam("/recover/start", { token: d.token, body: {} });
    const code = codeOf(lastMail(d.email));
    failEmails();
    const r = await fam("/recover/confirm", { token: d.token, body: { code } });
    expect(r.status).toBe(502);
    expect((await err(r)).error).toBe("email_failed");
    const row = await db.prepare("SELECT consumed_at, attempts FROM family_codes WHERE device_id = ?1").bind(d.deviceId).first<{ consumed_at: number | null; attempts: number }>();
    expect(row).toEqual({ consumed_at: null, attempts: 0 });
    okEmails();
    expect((await fam("/recover/confirm", { token: d.token, body: { code } })).status).toBe(200);
  });

  it("5 wrong codes consume it; a new start supersedes the old code", async () => {
    const d = await linked();
    await fam("/recover/start", { token: d.token, body: {} });
    const first = codeOf(lastMail(d.email));
    await fam("/recover/start", { token: d.token, body: {} });
    const second = codeOf(lastMail(d.email));
    if (first !== second) expect((await err(await fam("/recover/confirm", { token: d.token, body: { code: first } }))).error).toBe("invalid_code");
    const fresh = await linked();
    await fam("/recover/start", { token: fresh.token, body: {} });
    const code = codeOf(lastMail(fresh.email));
    for (const left of [4, 3, 2, 1, 0]) {
      const b = await err(await fam("/recover/confirm", { token: fresh.token, body: { code: wrongOf(code) } }));
      expect(b).toMatchObject({ error: "invalid_code", attemptsLeft: left });
    }
    expect((await err(await fam("/recover/confirm", { token: fresh.token, body: { code } }))).error).toBe("code_expired");
    expect((await fam("/recover/confirm", { token: d.token, body: { code: second } })).status).toBe(200);
  });

  it("a recovery code works only on its own device", async () => {
    const a = await linked();
    const b = await linked();
    await fam("/recover/start", { token: a.token, body: {} });
    const code = codeOf(lastMail(a.email));
    expect((await err(await fam("/recover/confirm", { token: b.token, body: { code } }))).error).toBe("code_expired");
  });
});

describe("notices", () => {
  it("pin_changed sends the notice and answers 200", async () => {
    const d = await linked("Tablet");
    const before = sentEmails.length;
    const r = await fam("/notices", { token: d.token, body: { kind: "pin_changed", tz: "Asia/Jerusalem" } });
    expect(r.status).toBe(200);
    const mine = mailsTo(d.email, before);
    expect(mine).toHaveLength(1);
    expect(mine[0]!.subject).toBe("Your parent PIN was changed");
    expect(mine[0]!.text).toContain("(Asia/Jerusalem)");
  });

  it("takes the app's whole-hour tz (Etc/GMT±N) and shows it as UTC±N", async () => {
    const d = await linked("Tablet");
    const before = sentEmails.length;
    const r = await fam("/notices", { token: d.token, body: { kind: "pin_changed", tz: "Etc/GMT-2" } });
    expect(r.status).toBe(200);
    const r2 = await fam("/recover/start", { token: d.token, body: { tz: "Etc/GMT+5" } });
    expect(r2.status).toBe(200);
    const r3 = await fam("/notices", { token: d.token, body: { kind: "pin_guessing", tz: "Etc/GMT+99", detail: { wrongTries: 5 } } });
    expect(r3.status).toBe(200);
    const mine = mailsTo(d.email, before);
    expect(mine[0]!.text).toContain("(UTC+2)");
    expect(mine[1]!.text).toContain("(UTC-5)");
  });

  it("pin_changed returns 502 when the send fails", async () => {
    const d = await linked();
    failEmails();
    const r = await fam("/notices", { token: d.token, body: { kind: "pin_changed" } });
    expect(r.status).toBe(502);
    expect((await err(r)).error).toBe("email_failed");
  });

  it("pin_guessing emails at most once a day, and answers 200 regardless", async () => {
    const d = await linked();
    const before = sentEmails.length;
    for (let i = 0; i < 3; i++) {
      expect((await fam("/notices", { token: d.token, body: { kind: "pin_guessing", detail: { wrongTries: 10 + i } } })).status).toBe(200);
    }
    const mine = mailsTo(d.email, before);
    expect(mine).toHaveLength(1);
    expect(mine[0]!.subject).toContain("Someone is guessing the parent PIN");
    expect(mine[0]!.text).toContain("10 wrong parent PIN tries in a row");
    // A day later, one more.
    await db
      .prepare("UPDATE rate_limits SET window_start = ?2 WHERE key = ?1")
      .bind(await rlKey("fam-guess", d.deviceId), Date.now() - 86_400_000 - 1000)
      .run();
    expect((await fam("/notices", { token: d.token, body: { kind: "pin_guessing" } })).status).toBe(200);
    expect(mailsTo(d.email, before)).toHaveLength(2);
    // Best effort: a failed send is still 200.
    await db.prepare("DELETE FROM rate_limits WHERE key = ?1").bind(await rlKey("fam-guess", d.deviceId)).run();
    failEmails();
    expect((await fam("/notices", { token: d.token, body: { kind: "pin_guessing" } })).status).toBe(200);
  });

  it("validates kind and detail", async () => {
    const d = await linked();
    for (const body of [{ kind: "pin_set" }, {}, { kind: "pin_guessing", detail: { wrongTries: 0 } }, { kind: "pin_guessing", detail: "x" }]) {
      expect((await err(await fam("/notices", { token: d.token, body }))).error).toBe("bad_request");
    }
  });
});

describe("DELETE /device", () => {
  it("removes the row and its codes, and emails the old address", async () => {
    const d = await linked("Shelf tablet");
    await fam("/recover/start", { token: d.token, body: {} });
    await startLink({ email: uniqueEmail(), installId: d.installId });
    expect((await db.prepare("SELECT COUNT(*) AS n FROM family_codes WHERE install_id = ?1").bind(d.installId).first<{ n: number }>())!.n).toBeGreaterThan(1);
    const before = sentEmails.length;
    const r = await fam("/device", { method: "DELETE", token: d.token });
    expect(r.status).toBe(204);
    noCookie(r);
    expect(await db.prepare("SELECT 1 FROM family_devices WHERE id = ?1").bind(d.deviceId).first()).toBeNull();
    expect((await db.prepare("SELECT COUNT(*) AS n FROM family_codes WHERE install_id = ?1 OR device_id = ?2").bind(d.installId, d.deviceId).first<{ n: number }>())!.n).toBe(0);
    const mine = mailsTo(d.email, before);
    expect(mine).toHaveLength(1);
    expect(mine[0]!.subject).toBe("This email was removed");
    expect(mine[0]!.text).toContain("Shelf tablet");
  });

  it("still deletes when the email can't be sent", async () => {
    const d = await linked();
    failEmails();
    expect((await fam("/device", { method: "DELETE", token: d.token })).status).toBe(204);
    expect(await db.prepare("SELECT 1 FROM family_devices WHERE id = ?1").bind(d.deviceId).first()).toBeNull();
  });
});

describe("originCheck and cookies", () => {
  it("exempts only /api/family/ from the Origin test", async () => {
    const evil = "https://evil.test";
    expect((await startLink({ email: uniqueEmail(), installId: crypto.randomUUID() }, { origin: evil })).status).toBe(200);
    expect((await startLink({ email: uniqueEmail(), installId: crypto.randomUUID() }, { origin: null })).status).toBe(200);
    // Cross-origin By Heart routes are still refused.
    const body = { email: uniqueEmail(), turnstileToken: "t" };
    expect((await req("/api/auth/request", { body, origin: evil })).status).toBe(403);
    expect((await req("/api/auth/request", { body, origin: null })).status).toBe(403);
    expect((await req("/api/auth/request", { body: { email: uniqueEmail() }, origin: evil })).status).toBe(403);
    // A look-alike prefix is not exempt.
    expect((await req("/api/familyx/v1/link/start", { body: {}, origin: evil })).status).toBe(403);
    expect((await req("/api/family", { body: {}, origin: evil })).status).toBe(403);
  });

  it("keeps the JSON and size checks on family routes", async () => {
    const plain = await fam("/link/start", { rawBody: "{}", contentType: "text/plain" });
    expect(plain.status).toBe(400);
    expect((await err(plain)).error).toBe("bad_request");
    const big = await fam("/link/start", { rawBody: JSON.stringify({ email: "a@b.cd", label: "x".repeat(1_000_001) }) });
    expect(big.status).toBe(413);
  });

  it("family routes never set a cookie, and a By Heart session cookie doesn't stand in for the bearer token", async () => {
    const { cookie } = await login();
    const email = uniqueEmail("fam");
    const installId = crypto.randomUUID();
    const responses: Response[] = [];
    responses.push(await startLink({ email, installId }, { cookie }));
    responses.push(await confirmLink(email, installId, codeOf(lastMail(email)), { cookie }));
    const { token } = await responses[1]!.clone().json<FamilyLinkConfirmResponse>();
    for (const [path, o] of [
      ["/recover/start", { body: {} }],
      ["/recover/confirm", { body: { code: "123456" } }],
      ["/notices", { body: { kind: "pin_changed" } }],
      ["/device", {}],
    ] as [string, ReqOptions][]) {
      responses.push(await fam(path, { ...o, cookie, token }));
      const anon = await fam(path, { ...o, cookie });
      expect(anon.status).toBe(401);
      responses.push(anon);
    }
    responses.push(await fam("/device", { method: "DELETE", cookie, token }));
    for (const r of responses) noCookie(r);
  });

  it("no family source reads cookies or sessions", () => {
    const sources = import.meta.glob<string>(["../routes/family.ts", "../email/family*.ts"], { query: "?raw", import: "default", eager: true });
    expect(Object.keys(sources).length).toBeGreaterThanOrEqual(2);
    for (const [path, src] of Object.entries(sources)) {
      expect(src, path).not.toMatch(/getCookie|setCookie|deleteCookie|lib\/session|header\(\s*["']Cookie["']/);
    }
  });
});

describe("rate limits", () => {
  it("link/start: 10 an hour per IP", async () => {
    const ip = uniqueIp();
    for (let i = 0; i < 10; i++) expect((await startLink({ email: uniqueEmail(), installId: crypto.randomUUID() }, { ip })).status).toBe(200);
    const r = await startLink({ email: uniqueEmail(), installId: crypto.randomUUID() }, { ip });
    expect(r.status).toBe(429);
    const b = await err(r);
    expect(b.error).toBe("rate_limited");
    expect(b.retryAfterSec).toBeGreaterThan(0);
  });

  it("link/start: 3 an hour and 6 a day per email", async () => {
    const email = uniqueEmail("fam");
    const go = () => startLink({ email, installId: crypto.randomUUID() });
    for (let i = 0; i < 3; i++) expect((await go()).status).toBe(200);
    expect((await go()).status).toBe(429);
    // A new hour: 3 more make 6 today.
    await clearLimit("fam-link-email", email);
    for (let i = 0; i < 3; i++) expect((await go()).status).toBe(200);
    await clearLimit("fam-link-email", email);
    const r = await go();
    expect(r.status).toBe(429);
    expect((await db.prepare("SELECT count FROM rate_limits WHERE key = ?1").bind(await rlKey("fam-link-email-day", email)).first<{ count: number }>())!.count).toBe(7);
  });

  it("link/start: 5 an hour per installation", async () => {
    const installId = crypto.randomUUID();
    for (let i = 0; i < 5; i++) expect((await startLink({ email: uniqueEmail(), installId })).status).toBe(200);
    expect((await startLink({ email: uniqueEmail(), installId })).status).toBe(429);
  });

  it("both confirms: 20 per 15 minutes per IP", async () => {
    const ip = uniqueIp();
    const d = await linked();
    for (let i = 0; i < 10; i++) {
      expect((await confirmLink(uniqueEmail(), crypto.randomUUID(), "123456", { ip })).status).toBe(400);
      expect((await fam("/recover/confirm", { token: d.token, body: { code: "123456" }, ip })).status).toBe(400);
    }
    expect((await confirmLink(uniqueEmail(), crypto.randomUUID(), "123456", { ip })).status).toBe(429);
    expect((await fam("/recover/confirm", { token: d.token, body: { code: "123456" }, ip })).status).toBe(429);
  });

  it("recover/start: 3 an hour and 6 a day per device", async () => {
    const d = await linked();
    const go = () => fam("/recover/start", { token: d.token, body: {}, ip: uniqueIp() });
    for (let i = 0; i < 3; i++) expect((await go()).status).toBe(200);
    expect((await go()).status).toBe(429);
    await clearLimit("fam-recover", d.deviceId);
    for (let i = 0; i < 3; i++) expect((await go()).status).toBe(200);
    await clearLimit("fam-recover", d.deviceId);
    expect((await go()).status).toBe(429);
  });

  it("notices: 20 a day per device", async () => {
    const d = await linked();
    for (let i = 0; i < 20; i++) expect((await fam("/notices", { token: d.token, body: { kind: "pin_guessing" } })).status).toBe(200);
    expect((await fam("/notices", { token: d.token, body: { kind: "pin_changed" } })).status).toBe(429);
  });
});
