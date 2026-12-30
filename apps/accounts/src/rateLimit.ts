import type { Env } from "./env";
import { HttpError } from "./http";

async function hmacHex(secret: string, text: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(text)));
  return [...mac].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Counts one use in a fixed window, and throws 429 past `max`. The subject (an address, an IP) is stored only as an HMAC. */
export async function limit(env: Env, name: string, subject: string, max: number, windowSec: number): Promise<void> {
  const now = Date.now();
  const windowMs = windowSec * 1000;
  const start = Math.floor(now / windowMs) * windowMs;
  const key = `${name}:${(await hmacHex(env.AUTH_SECRET, "rl:" + subject)).slice(0, 32)}`;
  const row = await env.DB.prepare(
    `INSERT INTO limits (key, window_start, expires_at, count) VALUES (?1, ?2, ?3, 1)
     ON CONFLICT(key) DO UPDATE SET
       count = CASE WHEN limits.window_start = excluded.window_start THEN limits.count + 1 ELSE 1 END,
       window_start = excluded.window_start, expires_at = excluded.expires_at
     RETURNING count`,
  )
    .bind(key, start, start + windowMs)
    .first<{ count: number }>();
  if ((row?.count ?? 0) > max) {
    throw new HttpError(429, "rate_limited", { retryAfterSec: Math.max(1, Math.ceil((start + windowMs - now) / 1000)) });
  }
}
