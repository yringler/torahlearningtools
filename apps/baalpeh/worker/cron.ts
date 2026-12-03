import { FAMILY } from "../shared/api";
import type { Env } from "./env";

const DAY_MS = 86_400_000;

/** Daily cleanup of expired auth rows, old perek-test links and stale rate-limit windows. */
export async function cleanup(env: Pick<Env, "DB">, now: number): Promise<void> {
  const db = env.DB;
  await db.batch([
    db.prepare("DELETE FROM login_requests WHERE expires_at < ?1").bind(now - DAY_MS),
    db.prepare("DELETE FROM sessions WHERE expires_at < ?1").bind(now),
    db.prepare("DELETE FROM rate_limits WHERE window_start < ?1").bind(now - DAY_MS),
    // Test links 30 days past expiry. perek_verifications is kept for good.
    db.prepare("DELETE FROM perek_tests WHERE expires_at < ?1").bind(now - 30 * DAY_MS),
    // Parent mode (docs/PARENT_MODE.md §4): PIN reset links a day past expiry, change-log rows after a year.
    db.prepare("DELETE FROM pin_resets WHERE expires_at < ?1").bind(now - DAY_MS),
    db.prepare("DELETE FROM audit_log WHERE at < ?1").bind(now - 365 * DAY_MS),
    // Family app (docs/family-app/04-parent-auth.md §6.1): codes a day past expiry, devices silent for 400 days.
    db.prepare("DELETE FROM family_codes WHERE expires_at < ?1").bind(now - DAY_MS),
    db.prepare("DELETE FROM family_devices WHERE last_seen_at < ?1").bind(now - FAMILY.DEVICE_TTL_SEC * 1000),
  ]);
}
