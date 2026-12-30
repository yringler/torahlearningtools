import { createExecutionContext, env, waitOnExecutionContext } from "cloudflare:test";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { cleanUp } from "../src/account";
import worker, { Accounts } from "../src/index";

const BASE = "https://accounts.example.com";
interface Sent {
  to: string[];
  subject: string;
  text: string;
}
let sent: Sent[];
let resendStatus: number;

beforeEach(async () => {
  sent = [];
  resendStatus = 200;
  vi.spyOn(globalThis, "fetch").mockImplementation(async (_url, init) => {
    if (resendStatus === 200) sent.push(JSON.parse(String(init?.body)) as Sent);
    return new Response("{}", { status: resendStatus });
  });
  await env.DB.batch(["user", "session", "verification", "limits", "deleted_user", "passkey"].map((t) => env.DB.prepare(`DELETE FROM "${t}"`)));
});
afterEach(() => vi.restoreAllMocks());

interface Answer {
  status: number;
  json: Record<string, unknown>;
  headers: Headers;
}

async function call(path: string, body?: unknown, headers: Record<string, string> = {}): Promise<Answer> {
  const ctx = createExecutionContext();
  const res = await worker.fetch!(
    new Request(BASE + path, {
      ...(body === undefined ? {} : { method: "POST", body: JSON.stringify(body) }),
      headers: { "content-type": "application/json", "cf-connecting-ip": "1.2.3.4", ...headers },
    }) as Parameters<NonNullable<typeof worker.fetch>>[0],
    env,
    ctx,
  );
  await waitOnExecutionContext(ctx);
  const text = await res.text();
  return { status: res.status, json: text.startsWith("{") ? (JSON.parse(text) as Record<string, unknown>) : {}, headers: res.headers };
}

const lastCode = (): string => /\b\d{6}\b/.exec(sent.at(-1)?.text ?? "")?.[0] ?? "none";
const wrong = (code: string): string => (code === "000000" ? "111111" : "000000");

async function signIn(email: string, headers: Record<string, string> = {}): Promise<{ token: string; cookie: string; userId: string }> {
  await call("/api/code", { email, app: "archive" });
  const a = await call("/api/sign-in", { email, code: lastCode() }, headers);
  expect(a.status).toBe(200);
  return { token: String(a.json["token"]), userId: String(a.json["userId"]), cookie: (a.headers.getSetCookie()[0] ?? "").split(";")[0] ?? "" };
}
const bearer = (token: string) => ({ authorization: `Bearer ${token}` });

describe("signing in with a code", () => {
  it("emails a code that makes an account, with a token for an app and a cookie for a browser", async () => {
    const asked = await call("/api/code", { email: " \u200fDana@Example.com ", app: "emunas", lang: "he" });
    expect(asked).toMatchObject({ status: 200, json: { ok: true, expiresInSec: 900 } });
    expect(sent[0]).toMatchObject({ to: ["dana@example.com"] });
    expect(sent[0]?.text).toContain("Emunas");
    expect(sent[0]?.text).not.toContain("http");

    const done = await call("/api/sign-in", { email: "dana@example.com", code: lastCode() }, { "x-tlt-client": "emunas/android" });
    expect(done.json["email"]).toBe("dana@example.com");
    expect(done.headers.getSetCookie()[0]).toMatch(/^__Secure-tlt\.session_token=.*Domain=example\.com/);

    const account = await call("/api/account", undefined, bearer(String(done.json["token"])));
    expect(account.json).toMatchObject({ email: "dana@example.com", passkeys: [], devices: [{ client: "Emunas, Android", current: true }] });
    expect(JSON.stringify(account.json)).not.toContain(String(done.json["token"]).split(".")[0]);
  });

  it("puts a link in the email only for this site's own page", async () => {
    await call("/api/code", { email: "a@example.com" });
    expect(sent[0]?.text).toContain(`${BASE}/confirm#e=a%40example.com&c=${lastCode()}`);
    await call("/api/code", { email: "a@example.com", purpose: "confirm" });
    expect(sent[1]?.text).not.toContain("http");
  });

  it("sends the same code again, and keeps count of the wrong ones", async () => {
    const email = "b@example.com";
    await call("/api/code", { email });
    const code = lastCode();
    expect((await call("/api/sign-in", { email, code: wrong(code) })).json).toEqual({ error: "code_wrong", triesLeft: 4 });
    await call("/api/code", { email });
    expect(lastCode()).toBe(code);
    expect((await call("/api/sign-in", { email, code: wrong(code) })).json).toEqual({ error: "code_wrong", triesLeft: 3 });
    expect((await call("/api/sign-in", { email, code })).status).toBe(200);
    expect((await call("/api/sign-in", { email, code })).json).toEqual({ error: "code_expired" });
  });

  it("locks a code after five wrong ones; a new one works", async () => {
    const email = "c@example.com";
    await call("/api/code", { email });
    const code = lastCode();
    for (let i = 0; i < 4; i++) await call("/api/sign-in", { email, code: wrong(code) });
    expect((await call("/api/sign-in", { email, code: wrong(code) })).json).toEqual({ error: "code_locked" });
    expect((await call("/api/sign-in", { email, code })).json).toEqual({ error: "code_expired" }); // it is gone
    await call("/api/code", { email });
    expect((await call("/api/sign-in", { email, code: lastCode() })).status).toBe(200);
  });

  it("says when a code is too old", async () => {
    const email = "d@example.com";
    await call("/api/code", { email });
    await env.DB.prepare(`UPDATE verification SET expiresAt = ?1`).bind(new Date(Date.now() - 1000).toISOString()).run();
    expect((await call("/api/sign-in", { email, code: lastCode() })).json).toEqual({ error: "code_expired" });
  });

  it("refuses what is no address, and says when the email can't be sent", async () => {
    for (const email of ["x", "a@b", "a b@example.com", "a@example.com,b@example.com", 5]) {
      expect((await call("/api/code", { email })).json).toEqual({ error: "invalid_email" });
    }
    resendStatus = 500;
    vi.spyOn(console, "error").mockImplementation(() => undefined);
    expect((await call("/api/code", { email: "e@example.com" })).json).toEqual({ error: "email_failed" });
  });

  it("counts no address that it won't write to", async () => {
    for (const email of ["a..b@example.com", ".a@example.com", "a!b@example.com", "א@example.com"]) {
      expect((await call("/api/code", { email })).json).toEqual({ error: "invalid_email" });
    }
    expect(await env.DB.prepare(`SELECT count(*) AS n FROM limits`).first("n")).toBe(0);
  });

  it("lets no stranger use up an address's codes, but bounds them all", async () => {
    const from = (ip: string) => ({ "cf-connecting-ip": ip });
    const email = "victim@example.com";
    for (let i = 0; i < 5; i++) await call("/api/code", { email }, from("9.9.9.9"));
    expect((await call("/api/code", { email }, from("9.9.9.9"))).status).toBe(429);
    expect((await call("/api/code", { email: "victim+1@example.com" }, from("9.9.9.9"))).status).toBe(429);
    const me = await signIn(email);
    for (let i = 0; i < 20; i++) await call("/api/code", { email }, from(`9.9.8.${i}`));
    expect((await call("/api/code", { email }, from("9.9.7.1"))).status).toBe(429);
    // Signed in, one has a count of one's own.
    expect((await call("/api/code", { email, purpose: "confirm" }, bearer(me.token))).status).toBe(200);
    expect((await call("/api/delete/code", {}, bearer(me.token))).status).toBe(200);
  });

  it("counts an IPv6 network as one", async () => {
    for (let i = 0; i < 20; i++) await call("/api/code", { email: `n${i}@example.com` }, { "cf-connecting-ip": `2001:db8:1:${i}::1` });
    expect((await call("/api/code", { email: "n@example.com" }, { "cf-connecting-ip": "2001:db8:1::5" })).status).toBe(429);
    expect((await call("/api/code", { email: "n@example.com" }, { "cf-connecting-ip": "2001:db8:2::5" })).status).toBe(200);
  });

  it("keeps half of the day's emails for those who have an account", async () => {
    await signIn("known@example.com");
    const each = Math.ceil(Number(env.MAX_EMAILS_PER_DAY) / 2);
    let status = 200;
    for (let i = 0; i <= each && status === 200; i++) status = (await call("/api/code", { email: `new${i}@example.com` }, { "cf-connecting-ip": `7.7.${i >> 8}.${i & 255}` })).status;
    expect(status).toBe(429);
    expect((await call("/api/code", { email: "known@example.com" })).status).toBe(200);
  });

  it("sends an address five codes an hour", async () => {
    for (let i = 0; i < 5; i++) expect((await call("/api/code", { email: "f@example.com" })).status).toBe(200);
    const no = await call("/api/code", { email: "f@example.com" });
    expect(no.status).toBe(429);
    expect(no.json["retryAfterSec"]).toBeGreaterThan(0);
  });

  it("replaces the session of a device that signs in again", async () => {
    const first = await signIn("g@example.com");
    const second = await signIn("g@example.com", bearer(first.token));
    expect(second.userId).toBe(first.userId);
    expect((await call("/api/account", undefined, bearer(first.token))).status).toBe(401);
    expect((await call("/api/account", undefined, bearer(second.token))).json["devices"]).toHaveLength(1);
  });
});

describe("who may call", () => {
  it("lets the other apps' pages in with a token, never with a cookie", async () => {
    const me = await signIn("h@example.com");
    expect((await call("/api/account", undefined, { cookie: me.cookie })).status).toBe(200);
    for (const origin of ["https://app.example.com", "https://pr-1.preview.example"]) {
      expect((await call("/api/account", undefined, { origin, cookie: me.cookie })).status).toBe(401);
      const ok = await call("/api/account", undefined, { origin, ...bearer(me.token) });
      expect(ok.status).toBe(200);
      expect(ok.headers.get("access-control-allow-origin")).toBe(origin);
      expect(ok.headers.get("access-control-allow-credentials")).toBeNull();
    }
  });

  it("keeps every other page out", async () => {
    const me = await signIn("i@example.com");
    for (const origin of ["https://evil.example", "https://other.example.com", "https://a.b.preview.example", "null"]) {
      expect((await call("/api/account", undefined, { origin, ...bearer(me.token) })).status).toBe(403);
    }
  });

  it("opens only the better-auth endpoints that are in use", async () => {
    for (const path of ["/api/auth/sign-in/email-otp", "/api/auth/email-otp/send-verification-otp", "/api/auth/email-otp/check-verification-otp", "/api/auth/update-user", "/api/auth/list-sessions"]) {
      expect((await call(path, { email: "a@example.com", type: "sign-in" })).status).toBe(404);
    }
    expect((await call("/api/auth/list-sessions")).status).toBe(404);
  });

  it("takes no unsigned token", async () => {
    const me = await signIn("j@example.com");
    const raw = decodeURIComponent(me.token).split(".")[0] ?? "";
    expect((await call("/api/account", undefined, bearer(raw))).status).toBe(401);
  });
});

describe("the account", () => {
  it("makes the cookie last as long as the session does", async () => {
    const me = await signIn("r@example.com");
    expect((await call("/api/account", undefined, { cookie: me.cookie })).headers.getSetCookie()).toEqual([]);
    const soon = new Date(Date.now() + 100 * 24 * 3600_000).toISOString();
    await env.DB.prepare(`UPDATE session SET expiresAt = ?1`).bind(soon).run();
    expect((await call("/api/account", undefined, { cookie: me.cookie })).headers.getSetCookie()[0]).toMatch(/session_token=/);
  });

  it("signs out another device, and only one's own", async () => {
    const phone = await signIn("k@example.com");
    const tablet = await signIn("k@example.com");
    const other = await signIn("l@example.com");
    const devices = (await call("/api/account", undefined, bearer(phone.token))).json["devices"] as { id: string; current: boolean }[];
    const id = devices.find((d) => !d.current)?.id;
    await call("/api/devices/sign-out", { id }, bearer(other.token));
    expect((await call("/api/account", undefined, bearer(tablet.token))).status).toBe(200);
    await call("/api/devices/sign-out", { id }, bearer(phone.token));
    expect((await call("/api/account", undefined, bearer(tablet.token))).status).toBe(401);
  });

  it("signs this device out", async () => {
    const me = await signIn("m@example.com");
    expect((await call("/api/auth/sign-out", {}, { origin: BASE, ...bearer(me.token) })).status).toBe(200);
    expect((await call("/api/account", undefined, bearer(me.token))).status).toBe(401);
  });

  it("offers a passkey only after a recent sign-in", async () => {
    const me = await signIn("n@example.com");
    const ask = "/api/auth/passkey/generate-register-options";
    expect((await call(ask, undefined, bearer(me.token))).json).toMatchObject({ rp: { id: "example.com" }, authenticatorSelection: { userVerification: "required" } });
    await env.DB.prepare(`UPDATE session SET createdAt = ?1`).bind(new Date(Date.now() - 3600_000).toISOString()).run();
    expect((await call(ask, undefined, bearer(me.token))).status).toBe(403);
  });

  it("is deleted only with a code for that, wholly, and other Workers hear of it", async () => {
    const service = new Accounts(createExecutionContext() as never, env);
    const start = Date.now();
    const me = await signIn("o@example.com");
    const other = await signIn("p@example.com");
    expect(await service.whoIs({ authorization: `Bearer ${me.token}` })).toEqual({ id: me.userId, email: "o@example.com" });
    expect(await service.whoIs({ cookie: me.cookie })).toMatchObject({ id: me.userId });
    expect(await service.whoIs({})).toBeNull();

    await call("/api/code", { email: "o@example.com" });
    const signInCode = lastCode();
    await call("/api/delete/code", {}, bearer(me.token));
    expect(sent.at(-1)?.subject).toContain("delete your account");
    if (signInCode !== lastCode()) expect((await call("/api/delete", { code: signInCode }, bearer(me.token))).json["error"]).toBe("code_wrong");
    expect((await call("/api/delete", { code: lastCode() }, bearer(me.token))).status).toBe(200);
    expect(sent.at(-1)?.subject).toBe("Your account was deleted");

    expect(await service.whoIs({ authorization: `Bearer ${me.token}` })).toBeNull();
    expect(await service.whoIs({ authorization: `Bearer ${other.token}` })).toMatchObject({ id: other.userId });
    expect((await service.deletedSince(start)).map((d) => d.id)).toEqual([me.userId]);
    expect((await signIn("o@example.com")).userId).not.toBe(me.userId);
  });

  it("cleans up what is past", async () => {
    const me = await signIn("q@example.com");
    await env.DB.prepare(`UPDATE limits SET expires_at = 1`).run();
    await env.DB.prepare(`INSERT INTO deleted_user (id, deleted_at) VALUES ('old', 1), ('new', ?1)`).bind(Date.now()).run();
    await cleanUp(env);
    expect(await env.DB.prepare(`SELECT count(*) AS n FROM limits`).first("n")).toBe(0);
    expect(await env.DB.prepare(`SELECT id FROM deleted_user`).first("id")).toBe("new");
    expect((await call("/api/account", undefined, bearer(me.token))).status).toBe(200);
  });
});
