import type { AuthenticationResponseJSON, RegistrationResponseJSON } from "@simplewebauthn/browser";
import { Hono, type Context } from "hono";
import { accountView, deleteAccount } from "./account";
import { APPS, appLinkPath, isApp } from "./apps";
import { createAuth } from "./auth";
import { codeEmail, deletedEmail, sendEmail, type CodePurpose, type Lang, type LinkTo } from "./email";
import type { Env } from "./env";
import { HttpError, originAllowed } from "./http";
import { CODE_TRIES, CODE_TTL_SEC } from "./options";
import { limit } from "./rateLimit";
import { returnTo } from "./returnTo";
import { reviewCode } from "./review";

type C = Context<{ Bindings: Env }>;

const HOUR = 3600;
const DAY = 24 * HOUR;

/** The better-auth endpoints open to the world; whatever else it has is not reachable. */
const AUTH_ROUTES = new Set([
  "GET /api/auth/passkey/generate-register-options",
  "POST /api/auth/passkey/verify-registration",
  "GET /api/auth/passkey/generate-authenticate-options",
  "POST /api/auth/passkey/verify-authentication",
  "POST /api/auth/sign-out",
]);

export const app = new Hono<{ Bindings: Env }>();

/**
 * Who may call. A browser says where a page is from (Origin): this site's own pages use the cookie; those of the
 * other apps (APP_ORIGINS) may call too, but only with a token of their own, so their cookies are not looked at.
 * A phone app sends no Origin.
 */
app.use("/api/*", async (c, next) => {
  const origin = c.req.header("origin");
  const foreign = origin !== undefined && origin !== c.env.BASE_URL;
  if (foreign && !originAllowed(origin, c.env.APP_ORIGINS)) throw new HttpError(403, "origin");
  if (foreign) {
    const cors: Record<string, string> = {
      "Access-Control-Allow-Origin": origin,
      "Access-Control-Allow-Methods": "GET, POST",
      "Access-Control-Allow-Headers": "authorization, content-type, x-tlt-client",
      "Access-Control-Max-Age": "86400",
      Vary: "Origin",
    };
    if (c.req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    const headers = new Headers(c.req.raw.headers);
    headers.delete("cookie");
    c.req.raw = new Request(c.req.raw, { headers });
    await next();
    for (const [k, v] of Object.entries(cors)) c.res.headers.set(k, v);
  } else {
    await next();
  }
  c.res.headers.set("Cache-Control", "no-store");
  c.res.headers.set("X-Content-Type-Options", "nosniff");
  return;
});

async function body(c: C, most = 4096): Promise<Record<string, unknown>> {
  if (!c.req.header("content-type")?.startsWith("application/json")) throw new HttpError(400, "bad_request");
  const text = await c.req.text();
  if (text.length > most) throw new HttpError(413, "too_large");
  try {
    const json: unknown = JSON.parse(text);
    if (typeof json === "object" && json !== null && !Array.isArray(json)) return json as Record<string, unknown>;
  } catch {
    // Not JSON.
  }
  throw new HttpError(400, "bad_request");
}

/** What better-auth takes for an address (zod's rule): one that it would refuse must not count towards any limit. */
const ADDRESS = /^(?!\.)(?!.*\.\.)([a-z0-9_'+\-.]*)[a-z0-9_+-]@([a-z0-9][a-z0-9-]*\.)+[a-z]{2,}$/;

function emailOf(value: unknown): string {
  if (typeof value !== "string") throw new HttpError(400, "invalid_email");
  // Marks of direction come along when an address is copied out of Hebrew text.
  const email = value.normalize("NFC").replace(/[\u200e\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g, "").trim().toLowerCase();
  if (email.length > 254 || !ADDRESS.test(email)) throw new HttpError(400, "invalid_email");
  return email;
}

const codeOf = (value: unknown): string => {
  if (typeof value !== "string" || !/^\d{6}$/.test(value)) throw new HttpError(400, "bad_request");
  return value;
};
const langOf = (value: unknown): Lang => (value === "he" ? "he" : "en");
/** An IPv6 network (/48) counts as one: whoever has one has all its addresses. */
const ip = (c: C): string => {
  const at = c.req.header("cf-connecting-ip") ?? "unknown";
  if (!at.includes(":")) return at;
  const [before = "", after] = at.split("::");
  const head = before === "" ? [] : before.split(":");
  const tail = after === undefined || after === "" ? [] : after.split(":");
  const all = after === undefined ? head : [...head, ...Array<string>(Math.max(0, 8 - head.length - tail.length)).fill("0"), ...tail];
  return all.slice(0, 3).join(":");
};

async function signedIn(c: C) {
  const s = await createAuth(c.env).api.getSession({ headers: c.req.raw.headers });
  if (!s) throw new HttpError(401, "signed_out");
  return s;
}

/**
 * Counts an email about to go out. Anyone can ask for one to any address, so what a stranger can use up must not keep
 * its owner out: the tight count is of an address from one network, and someone signed in (`userId`) has a count of
 * their own. The loose one of the address bounds the guesses at its codes. A flood of made-up addresses uses up only
 * the share of the day's emails that new addresses have.
 */
async function countEmail(c: C, email: string, userId: string | undefined): Promise<void> {
  if (userId !== undefined) {
    await limit(c.env, "code-user", userId, 5, HOUR);
    await limit(c.env, "code-user-day", userId, 12, DAY);
  } else {
    const from = ip(c);
    // a+1@, a+2@ … are one mailbox.
    const box = email.replace(/\+[^@]*@/, "@");
    await limit(c.env, "code-ip", from, 20, HOUR);
    await limit(c.env, "code-ip-day", from, 40, DAY);
    await limit(c.env, "code-email-ip", `${box} ${from}`, 5, HOUR);
    await limit(c.env, "code-email-ip-day", `${box} ${from}`, 12, DAY);
    await limit(c.env, "code-email", box, 20, HOUR);
    await limit(c.env, "code-email-day", box, 40, DAY);
  }
  const known = userId !== undefined || (await c.env.DB.prepare(`SELECT 1 AS yes FROM user WHERE email = ?1`).bind(email).first("yes")) !== null;
  await limit(c.env, known ? "code-all-known" : "code-all-new", "all", Math.ceil(Number(c.env.MAX_EMAILS_PER_DAY) / 2), DAY);
}

/** Makes the code of `type` for `email` (or takes the one that still works), and emails it. */
async function emailCode(
  c: C,
  o: { email: string; type: "sign-in" | "email-verification"; purpose: CodePurpose; lang: Lang; app: string; link?: { path: string; to: LinkTo; back?: URL | null } | undefined; userId?: string | undefined },
): Promise<Response> {
  await countEmail(c, o.email, o.userId);
  let made: { email: string; code: string } | undefined;
  const auth = createAuth(c.env, async (to) => {
    made = to;
  });
  await auth.api.sendVerificationOTP({ body: { email: o.email, type: o.type }, headers: c.req.raw.headers });
  if (!made) throw new HttpError(502, "email_failed");
  // Nobody reads that mailbox: its code is known already.
  if (reviewCode(c.env, o.email) !== undefined) return c.json({ ok: true, expiresInSec: CODE_TTL_SEC });
  // In the fragment, which no server or log gets to see. No page uses it before it is asked to: mail scanners open links.
  const given = new URLSearchParams({ e: o.email, c: made.code });
  if (o.link?.back) given.set("to", o.link.back.href);
  const link = o.link && { to: o.link.to, href: `${c.env.BASE_URL}${o.link.path}#${given.toString()}` };
  await sendEmail(c.env, o.email, codeEmail({ lang: o.lang, purpose: o.purpose, code: made.code, app: o.app, link }));
  return c.json({ ok: true, expiresInSec: CODE_TTL_SEC });
}

/** What was wrong with a code: how many tries are left, or that a new one is needed. */
async function codeError(env: Env, type: "sign-in" | "email-verification", email: string): Promise<HttpError> {
  const row = await env.DB.prepare(`SELECT value, expiresAt FROM verification WHERE identifier = ?1 ORDER BY createdAt DESC LIMIT 1`)
    .bind(`${type}-otp-${email}`)
    .first<{ value: string; expiresAt: string }>();
  if (!row || new Date(row.expiresAt).getTime() < Date.now()) return new HttpError(400, "code_expired");
  const left = CODE_TRIES - Number(row.value.slice(row.value.lastIndexOf(":") + 1));
  return left > 0 ? new HttpError(400, "code_wrong", { triesLeft: left }) : new HttpError(400, "code_locked");
}

const isApiError = (e: unknown): boolean => e instanceof Error && e.name === "APIError" && Number((e as { statusCode?: number }).statusCode) < 500;

/** Signed in: who it is, a token for an app, and the cookie for a browser. */
async function signedInAnswer(c: C, done: { response: { user: { id: string; email: string } }; headers: Headers }, before: string | undefined): Promise<Response> {
  // This device was signed in already (it confirmed who it is, or changes accounts): the new session is instead of that.
  if (before !== undefined) await c.env.DB.prepare(`DELETE FROM session WHERE id = ?1`).bind(before).run();
  const { user } = done.response;
  const res = c.json({ email: user.email, userId: user.id, token: done.headers.get("set-auth-token") });
  for (const cookie of done.headers.getSetCookie()) res.headers.append("Set-Cookie", cookie);
  return res;
}

/** better-auth's cookie of what a passkey was asked for, and no other. */
const TICKET = /^[\w.-]*better-auth-passkey=[^;,\s]+$/;

/** A device's answer to `/api/passkeys/options`, with its ticket as the cookie that better-auth looks for. */
async function passkeyAnswer(c: C): Promise<{ headers: Headers; response: Record<string, unknown>; name: string }> {
  const b = await body(c, 16384);
  const { ticket, response, name } = b;
  if (typeof ticket !== "string" || !TICKET.test(ticket) || typeof response !== "object" || response === null) throw new HttpError(400, "bad_request");
  await limit(c.env, "auth-ip", ip(c), 120, HOUR);
  const headers = new Headers(c.req.raw.headers);
  headers.set("cookie", ticket);
  return { headers, response: response as Record<string, unknown>, name: typeof name === "string" ? name.trim().slice(0, 40) : "" };
}

/** An app takes a 401 for its session having ended, so only that is one. */
function passkeyError(e: unknown): never {
  if (!isApiError(e)) throw e;
  const code = (e as { body?: { code?: string } }).body?.code;
  if (code === "SESSION_NOT_FRESH") throw new HttpError(403, "not_fresh");
  if (code === "PASSKEY_NOT_FOUND") throw new HttpError(400, "passkey_unknown");
  if (code === "CHALLENGE_NOT_FOUND") throw new HttpError(400, "passkey_expired");
  if ((e as { statusCode?: number }).statusCode === 401 && code !== "AUTHENTICATION_FAILED") throw new HttpError(401, "signed_out");
  throw new HttpError(400, "passkey_failed");
}

app.post("/api/code", async (c) => {
  const b = await body(c);
  const email = emailOf(b["email"]);
  const appId = isApp(b["app"]) ? b["app"] : "accounts";
  const confirm = b["purpose"] === "confirm";
  // One signs in the browser that it opens in: only for this site's own page. The other opens an app, if that asked for it:
  // its web version can't be opened, nor can a version from before there were links. The browser's goes back to the page
  // that they came from (`to`), as typing the code does.
  const link = appId === "accounts" ? { path: "/confirm", to: "browser" as const, back: returnTo(b["to"]) } : b["link"] === true ? { path: appLinkPath(appId), to: "app" as const } : undefined;
  const me = confirm ? await createAuth(c.env).api.getSession({ headers: c.req.raw.headers }) : null;
  return emailCode(c, {
    email,
    type: "sign-in",
    purpose: confirm ? "confirm" : "sign-in",
    lang: langOf(b["lang"]),
    app: APPS[appId],
    link: confirm ? undefined : link,
    userId: me?.user.email === email ? me.user.id : undefined,
  });
});

app.post("/api/sign-in", async (c) => {
  const b = await body(c);
  const email = emailOf(b["email"]);
  const code = codeOf(b["code"]);
  await limit(c.env, "try-ip", ip(c), 40, HOUR);
  const auth = createAuth(c.env);
  const before = await auth.api.getSession({ headers: c.req.raw.headers });
  let done;
  try {
    done = await auth.api.signInEmailOTP({ body: { email, otp: code }, headers: c.req.raw.headers, returnHeaders: true });
  } catch (e) {
    if (isApiError(e)) throw await codeError(c.env, "sign-in", email);
    throw e;
  }
  return signedInAnswer(c, done, before?.session.id);
});

/**
 * A passkey in an app. better-auth keeps what it asked for in a cookie, which an app has no place for, so it gets it as a
 * `ticket` and sends it back with the answer. A phone app has one made only on the phone itself, for it looks nowhere else;
 * a web app (only a browser sends an Origin) leaves it to the browser, as this site's own page does.
 */
app.post("/api/passkeys/options", async (c) => {
  const b = await body(c);
  await limit(c.env, "auth-ip", ip(c), 120, HOUR);
  const { api } = createAuth(c.env);
  const o = { headers: c.req.raw.headers, returnHeaders: true } as const;
  const query = c.req.header("origin") === undefined ? { authenticatorAttachment: "platform" as const } : {};
  const made = await (b["purpose"] === "add" ? api.generatePasskeyRegistrationOptions({ ...o, query }) : api.generatePasskeyAuthenticationOptions(o)).catch(passkeyError);
  const ticket = made.headers.getSetCookie().map((cookie) => cookie.split(";")[0] ?? "").find((cookie) => TICKET.test(cookie));
  if (ticket === undefined) throw new Error("no challenge cookie");
  return c.json({ options: made.response, ticket });
});

app.post("/api/passkeys/sign-in", async (c) => {
  const { headers, response } = await passkeyAnswer(c);
  const auth = createAuth(c.env);
  const before = await auth.api.getSession({ headers: c.req.raw.headers });
  const done = await auth.api.verifyPasskeyAuthentication({ body: { response: response as unknown as AuthenticationResponseJSON }, headers, returnHeaders: true }).catch(passkeyError);
  return signedInAnswer(c, done, before?.session.id);
});

app.post("/api/passkeys/add", async (c) => {
  const { headers, response, name } = await passkeyAnswer(c);
  await createAuth(c.env)
    .api.verifyPasskeyRegistration({ body: { response: response as unknown as RegistrationResponseJSON, name }, headers })
    .catch(passkeyError);
  return c.json({ ok: true });
});

app.get("/api/account", async (c) => {
  const { response: s, headers } = await createAuth(c.env).api.getSession({ headers: c.req.raw.headers, returnHeaders: true });
  if (!s) throw new HttpError(401, "signed_out");
  const res = c.json({ userId: s.user.id, ...(await accountView(c.env, s)) });
  // A session in use is made longer, and its cookie has to be too.
  if (c.req.header("cookie")) for (const cookie of headers.getSetCookie()) res.headers.append("Set-Cookie", cookie);
  return res;
});

app.post("/api/devices/sign-out", async (c) => {
  const b = await body(c);
  const s = await signedIn(c);
  await c.env.DB.prepare(`DELETE FROM session WHERE id = ?1 AND userId = ?2`).bind(String(b["id"]), s.user.id).run();
  return c.json({ ok: true });
});

app.post("/api/passkeys/remove", async (c) => {
  const b = await body(c);
  const s = await signedIn(c);
  await c.env.DB.prepare(`DELETE FROM passkey WHERE id = ?1 AND userId = ?2`).bind(String(b["id"]), s.user.id).run();
  return c.json({ ok: true });
});

app.post("/api/delete/code", async (c) => {
  const b = await body(c);
  const s = await signedIn(c);
  return emailCode(c, {
    email: s.user.email,
    type: "email-verification",
    purpose: "delete",
    lang: langOf(b["lang"]),
    app: APPS.accounts,
    userId: s.user.id,
  });
});

/** Always with a code of its own: a shared device that is signed in must not be enough. */
app.post("/api/delete", async (c) => {
  const b = await body(c);
  const code = codeOf(b["code"]);
  const s = await signedIn(c);
  await limit(c.env, "try-ip", ip(c), 40, HOUR);
  const auth = createAuth(c.env);
  try {
    await auth.api.verifyEmailOTP({ body: { email: s.user.email, otp: code }, headers: c.req.raw.headers });
  } catch (e) {
    if (isApiError(e)) throw await codeError(c.env, "email-verification", s.user.email);
    throw e;
  }
  await deleteAccount(c.env, s.user);
  const { headers } = await auth.api.signOut({ headers: c.req.raw.headers, returnHeaders: true }).catch(() => ({ headers: new Headers() }));
  if (reviewCode(c.env, s.user.email) === undefined)
    c.executionCtx.waitUntil(sendEmail(c.env, s.user.email, deletedEmail(langOf(b["lang"]), c.env.CONTACT_EMAIL)).catch(() => undefined));
  const res = c.json({ ok: true });
  for (const cookie of headers.getSetCookie()) res.headers.append("Set-Cookie", cookie);
  return res;
});

app.all("/api/auth/*", async (c) => {
  if (!AUTH_ROUTES.has(`${c.req.method} ${c.req.path}`)) throw new HttpError(404, "not_found");
  await limit(c.env, "auth-ip", ip(c), 120, HOUR);
  return createAuth(c.env).handler(c.req.raw);
});

app.all("/api/*", () => {
  throw new HttpError(404, "not_found");
});

app.onError((e, c) => {
  if (e instanceof HttpError) return c.json({ error: e.code, ...e.extra }, e.status);
  console.error(e);
  return c.json({ error: "server" }, 500);
});
