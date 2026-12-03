/**
 * The family app's optional parent email link, mounted at /api/family/v1 (docs/family-app/04-parent-auth.md §6.2).
 * JSON only. No cookie is read or set: authenticated routes take `Authorization: Bearer <token>` and find the device
 * by sha256(token). originCheck skips the Origin test for /api/family/ (lib/origin.ts). No PIN data reaches the
 * server: the PIN lives on the device, and the server only emails codes and notices.
 */
import { Hono, type Context, type MiddlewareHandler } from "hono";
import {
  FAMILY,
  type FamilyCodeSentResponse,
  type FamilyDeviceResponse,
  type FamilyLinkConfirmResponse,
  type FamilyOkResponse,
  type FamilyPlatform,
} from "../../shared/api";
import type { AppEnv, FamilyDeviceVars } from "../env";
import {
  familyLinkCodeEmail,
  familyPinChangedEmail,
  familyPinGuessingEmail,
  familyPinResetEmail,
  familyRecoverCodeEmail,
  familyRemovedEmail,
} from "../email/familyEmail";
import type { EmailContent } from "../email/layout";
import { pickFamilySender } from "../email/sender";
import { hmacHex, randomCode, randomToken, safeEqualHex, sha256Hex } from "../lib/crypto";
import { apiError, clientIp, HttpError, readJson } from "../lib/http";
import { maskEmail } from "../lib/mask";
import { limit } from "../lib/rateLimit";
import { now } from "../lib/time";
import {
  validateFamilyLinkConfirm,
  validateFamilyLinkStart,
  validateFamilyNotice,
  validateFamilyRecoverConfirm,
  validateFamilyRecoverStart,
} from "../lib/validate";

const DAY_MS = 86_400_000;
const HOUR_SEC = 3600;
const DAY_SEC = 86_400;
const CODE_TTL_MS = FAMILY.CODE_TTL_SEC * 1000;
/** A recovery code works only this long after it was asked for. The owner chose none (04 §3.3); one constant to change. */
export const RECOVERY_DELAY_SEC = 0;

export const familyRoutes = new Hono<AppEnv>();

// ───────────── helpers ─────────────

function codeHash(secret: string, codeId: string, code: string): Promise<string> {
  return hmacHex(secret, "fam:" + codeId + ":" + code);
}

/** Best effort: run after the response (tests wait for it); inline when there is no execution context. */
function later(c: Context<AppEnv>, p: Promise<unknown>): void {
  const safe = p.catch((err: unknown) => console.error("family background email failed", err));
  try {
    c.executionCtx.waitUntil(safe);
  } catch {
    void safe;
  }
}

function send(c: Context<AppEnv>, to: string, content: EmailContent, idempotencyKey: string): Promise<void> {
  return pickFamilySender(c.env).send({ to, ...content, idempotencyKey });
}

/** POST bodies that may be empty (recover/start): no body and no Content-Type reads as {}. */
async function readOptionalJson(c: Context<AppEnv>): Promise<unknown> {
  if (c.req.header("Content-Type") === undefined && (await c.req.text()) === "") return {};
  return readJson(c);
}

function device(c: Context<AppEnv>): FamilyDeviceVars {
  const d = c.get("familyDevice");
  if (!d) throw new Error("familyDevice not set: bearer middleware missing");
  return d;
}

const NOT_LINKED = "This device is not linked to an email.";
const BEARER_RE = /^Bearer ([A-Za-z0-9_-]{20,128})$/;

/** Bearer auth: 401 unauthorized for a missing or unknown token. Updates last_seen_at at most once a day. */
const bearer: MiddlewareHandler<AppEnv> = async (c, next) => {
  const m = BEARER_RE.exec(c.req.header("Authorization") ?? "");
  if (!m) return apiError(c, 401, "unauthorized", NOT_LINKED);
  const row = await c.env.DB.prepare(
    "SELECT id, install_id, email, label, created_at, last_seen_at FROM family_devices WHERE token_hash = ?1",
  )
    .bind(await sha256Hex(m[1]!))
    .first<{ id: string; install_id: string; email: string; label: string; created_at: number; last_seen_at: number }>();
  if (!row) return apiError(c, 401, "unauthorized", NOT_LINKED);
  const t = now();
  if (t - row.last_seen_at >= DAY_MS) {
    await c.env.DB.prepare("UPDATE family_devices SET last_seen_at = ?2 WHERE id = ?1").bind(row.id, t).run();
  }
  c.set("familyDevice", { id: row.id, installId: row.install_id, email: row.email, label: row.label, createdAt: row.created_at });
  await next();
};

familyRoutes.use("/recover/*", bearer);
familyRoutes.use("/notices", bearer);
familyRoutes.use("/device", bearer);

interface CodeRow {
  id: string;
  code_hash: string;
  attempts: number;
  created_at: number;
  label: string | null;
  platform: FamilyPlatform | null;
}

const CODE_COLS = "id, code_hash, attempts, created_at, label, platform";

function codeExpired(c: Context<AppEnv>): Response {
  return apiError(c, 400, "code_expired", "This code has expired or was replaced. Ask for a new one.");
}

/**
 * Checks `code` against the live row. Right: returns null (the caller consumes it). Wrong: counts the try and
 * answers 400 invalid_code with attemptsLeft; the try that reaches MAX_CODE_ATTEMPTS consumes the code (attemptsLeft 0).
 */
async function checkCode(c: Context<AppEnv>, row: CodeRow, code: string, t: number): Promise<Response | null> {
  if (await safeEqualHex(await codeHash(c.env.AUTH_SECRET, row.id, code), row.code_hash)) return null;
  const upd = await c.env.DB.prepare(
    `UPDATE family_codes SET attempts = attempts + 1,
       consumed_at = CASE WHEN attempts + 1 >= ?3 THEN ?2 ELSE NULL END
     WHERE id = ?1 AND consumed_at IS NULL RETURNING attempts`,
  )
    .bind(row.id, t, FAMILY.MAX_CODE_ATTEMPTS)
    .first<{ attempts: number }>();
  if (!upd) return codeExpired(c);
  return apiError(c, 400, "invalid_code", "That code is wrong.", {
    attemptsLeft: Math.max(0, FAMILY.MAX_CODE_ATTEMPTS - upd.attempts),
  });
}

/** Marks the code used; false when someone else used it first. */
async function consume(c: Context<AppEnv>, id: string, t: number): Promise<boolean> {
  const r = await c.env.DB.prepare("UPDATE family_codes SET consumed_at = ?2 WHERE id = ?1 AND consumed_at IS NULL RETURNING id")
    .bind(id, t)
    .first();
  return r !== null;
}

function codeSent(email: string): FamilyCodeSentResponse {
  return { ok: true, sentTo: maskEmail(email), expiresInSec: FAMILY.CODE_TTL_SEC };
}

// ───────────── link ─────────────

familyRoutes.post("/link/start", async (c) => {
  const v = validateFamilyLinkStart(await readJson(c));
  if (!v.ok) return apiError(c, 400, "bad_request", v.message);
  const { email, installId, platform, label } = v.value;
  const t = now();
  await limit(c, "fam-link-ip", clientIp(c), 10, HOUR_SEC, t);
  await limit(c, "fam-link-install", installId, 5, HOUR_SEC, t);
  await limit(c, "fam-link-email", email, 3, HOUR_SEC, t);
  await limit(c, "fam-link-email-day", email, 6, DAY_SEC, t);

  const id = crypto.randomUUID();
  const code = randomCode();
  const db = c.env.DB;
  await db.batch([
    // Newest only: any live link code of this installation stops working.
    db
      .prepare("UPDATE family_codes SET consumed_at = ?1 WHERE install_id = ?2 AND purpose = 'link' AND consumed_at IS NULL")
      .bind(t, installId),
    db
      .prepare(
        `INSERT INTO family_codes (id, purpose, email, install_id, device_id, code_hash, created_at, expires_at, attempts, label, platform)
         VALUES (?1, 'link', ?2, ?3, NULL, ?4, ?5, ?6, 0, ?7, ?8)`,
      )
      .bind(id, email, installId, await codeHash(c.env.AUTH_SECRET, id, code), t, t + CODE_TTL_MS, label, platform),
  ]);

  const content = familyLinkCodeEmail({ code, label, sentTo: maskEmail(email), at: t, tz: undefined });
  try {
    await send(c, email, content, "fam-link-" + id);
  } catch {
    await db.prepare("UPDATE family_codes SET consumed_at = ?2 WHERE id = ?1 AND consumed_at IS NULL").bind(id, t).run();
    return apiError(c, 502, "email_failed", "The email could not be sent. Please try again later.");
  }
  return c.json(codeSent(email), 200);
});

familyRoutes.post("/link/confirm", async (c) => {
  const v = validateFamilyLinkConfirm(await readJson(c));
  if (!v.ok) return apiError(c, 400, "bad_request", v.message);
  const { email, installId, code } = v.value;
  const t = now();
  await limit(c, "fam-code-ip", clientIp(c), 20, 900, t);

  const db = c.env.DB;
  const row = await db
    .prepare(
      `SELECT ${CODE_COLS} FROM family_codes
       WHERE purpose = 'link' AND install_id = ?1 AND email = ?2 AND consumed_at IS NULL AND expires_at > ?3
       ORDER BY created_at DESC LIMIT 1`,
    )
    .bind(installId, email, t)
    .first<CodeRow>();
  if (!row || row.attempts >= FAMILY.MAX_CODE_ATTEMPTS || !row.label || !row.platform) return codeExpired(c);
  const wrong = await checkCode(c, row, code, t);
  if (wrong) return wrong;
  if (!(await consume(c, row.id, t))) return codeExpired(c);

  // A re-link from the same installation replaces the device: new id, new token; its old recovery codes go.
  const deviceId = crypto.randomUUID();
  const token = randomToken();
  await db.batch([
    db.prepare("DELETE FROM family_codes WHERE install_id = ?1 AND purpose = 'recover'").bind(installId),
    db
      .prepare(
        `INSERT INTO family_devices (id, install_id, email, token_hash, label, platform, created_at, last_seen_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?7)
         ON CONFLICT(install_id) DO UPDATE SET
           id = excluded.id, email = excluded.email, token_hash = excluded.token_hash, label = excluded.label,
           platform = excluded.platform, created_at = excluded.created_at, last_seen_at = excluded.last_seen_at`,
      )
      .bind(deviceId, installId, email, await sha256Hex(token), row.label, row.platform, t),
  ]);
  const body: FamilyLinkConfirmResponse = { deviceId, token, email };
  return c.json(body, 200);
});

// ───────────── recover (bearer) ─────────────

familyRoutes.post("/recover/start", async (c) => {
  const v = validateFamilyRecoverStart(await readOptionalJson(c));
  if (!v.ok) return apiError(c, 400, "bad_request", v.message);
  const d = device(c);
  const t = now();
  await limit(c, "fam-recover", d.id, 3, HOUR_SEC, t);
  await limit(c, "fam-recover-day", d.id, 6, DAY_SEC, t);

  const id = crypto.randomUUID();
  const code = randomCode();
  const db = c.env.DB;
  await db.batch([
    db
      .prepare("UPDATE family_codes SET consumed_at = ?1 WHERE device_id = ?2 AND purpose = 'recover' AND consumed_at IS NULL")
      .bind(t, d.id),
    db
      .prepare(
        `INSERT INTO family_codes (id, purpose, email, install_id, device_id, code_hash, created_at, expires_at, attempts)
         VALUES (?1, 'recover', ?2, ?3, ?4, ?5, ?6, ?7, 0)`,
      )
      .bind(id, d.email, d.installId, d.id, await codeHash(c.env.AUTH_SECRET, id, code), t, t + CODE_TTL_MS),
  ]);

  const content = familyRecoverCodeEmail({ code, label: d.label, sentTo: maskEmail(d.email), at: t, tz: v.value.tz });
  try {
    await send(c, d.email, content, "fam-recover-" + id);
  } catch {
    await db.prepare("UPDATE family_codes SET consumed_at = ?2 WHERE id = ?1 AND consumed_at IS NULL").bind(id, t).run();
    return apiError(c, 502, "email_failed", "The email could not be sent. Please try again later.");
  }
  return c.json(codeSent(d.email), 200);
});

familyRoutes.post("/recover/confirm", async (c) => {
  const v = validateFamilyRecoverConfirm(await readJson(c));
  if (!v.ok) return apiError(c, 400, "bad_request", v.message);
  const d = device(c);
  const t = now();
  await limit(c, "fam-code-ip", clientIp(c), 20, 900, t);

  const row = await c.env.DB.prepare(
    `SELECT ${CODE_COLS} FROM family_codes
     WHERE purpose = 'recover' AND device_id = ?1 AND consumed_at IS NULL AND expires_at > ?2
     ORDER BY created_at DESC LIMIT 1`,
  )
    .bind(d.id, t)
    .first<CodeRow>();
  if (!row || row.attempts >= FAMILY.MAX_CODE_ATTEMPTS) return codeExpired(c);
  const opensAt = row.created_at + RECOVERY_DELAY_SEC * 1000;
  if (t < opensAt) {
    throw new HttpError(429, "rate_limited", "This code works a little later.", {
      retryAfterSec: Math.ceil((opensAt - t) / 1000),
    });
  }
  const wrong = await checkCode(c, row, v.value.code, t);
  if (wrong) return wrong;

  // The reset notice goes out before the device may set a new PIN; if it can't, nothing is used up (04 §5.4).
  const content = familyPinResetEmail({ label: d.label, sentTo: maskEmail(d.email), at: t, tz: v.value.tz });
  try {
    await send(c, d.email, content, "fam-reset-" + row.id);
  } catch {
    return apiError(c, 502, "email_failed", "The notice email could not be sent, so the PIN can't be reset now. Try again later.");
  }
  if (!(await consume(c, row.id, t))) return codeExpired(c);
  const body: FamilyOkResponse = { ok: true };
  return c.json(body, 200);
});

// ───────────── notices (bearer) ─────────────

/**
 * Claims this device's one pin_guessing email per rolling 24 h, in rate_limits (window_start = the last email's
 * time). True when this call may send. The daily cron drops rows older than a day, which are free anyway.
 */
async function claimGuessNotice(c: Context<AppEnv>, deviceId: string, t: number): Promise<boolean> {
  const key = `fam-guess:${(await hmacHex(c.env.AUTH_SECRET, "rl:" + deviceId)).slice(0, 32)}`;
  const row = await c.env.DB.prepare(
    `INSERT INTO rate_limits (key, window_start, count) VALUES (?1, ?2, 1)
     ON CONFLICT(key) DO UPDATE SET window_start = excluded.window_start, count = 1
       WHERE rate_limits.window_start <= ?3
     RETURNING count`,
  )
    .bind(key, t, t - DAY_MS)
    .first();
  return row !== null;
}

familyRoutes.post("/notices", async (c) => {
  const v = validateFamilyNotice(await readJson(c));
  if (!v.ok) return apiError(c, 400, "bad_request", v.message);
  const d = device(c);
  const t = now();
  await limit(c, "fam-notice", d.id, 20, DAY_SEC, t);
  const common = { label: d.label, sentTo: maskEmail(d.email), at: t, tz: v.value.tz };

  if (v.value.kind === "pin_changed") {
    // The app saves the new PIN only on this 200 (04 §5.3).
    try {
      await send(c, d.email, familyPinChangedEmail(common), `fam-changed-${d.id}-${t}`);
    } catch {
      return apiError(c, 502, "email_failed", "The notice email could not be sent, so the PIN wasn't changed.");
    }
  } else if (await claimGuessNotice(c, d.id, t)) {
    later(c, send(c, d.email, familyPinGuessingEmail({ ...common, wrongTries: v.value.detail?.wrongTries }), `fam-guess-${d.id}-${t}`));
  }
  const body: FamilyOkResponse = { ok: true };
  return c.json(body, 200);
});

// ───────────── device (bearer) ─────────────

familyRoutes.get("/device", (c) => {
  const d = device(c);
  const body: FamilyDeviceResponse = { deviceId: d.id, sentTo: maskEmail(d.email), label: d.label, linkedAt: d.createdAt };
  return c.json(body, 200);
});

/** The in-app data deletion (04 §5.6): the row and every code of this installation. The email is best effort. */
familyRoutes.delete("/device", async (c) => {
  const d = device(c);
  const t = now();
  const db = c.env.DB;
  await db.batch([
    db.prepare("DELETE FROM family_codes WHERE install_id = ?1 OR device_id = ?2").bind(d.installId, d.id),
    db.prepare("DELETE FROM family_devices WHERE id = ?1").bind(d.id),
  ]);
  later(c, send(c, d.email, familyRemovedEmail({ label: d.label, sentTo: maskEmail(d.email), at: t, tz: undefined }), `fam-removed-${d.id}-${t}`));
  return c.body(null, 204);
});
