import type { Auth } from "./auth";
import type { Env } from "./env";

export interface AccountView {
  email: string;
  passkeys: { id: string; name: string | null; createdAt: string | null }[];
  /** Never their tokens. */
  devices: { id: string; client: string; lastUsed: string; current: boolean }[];
}

type Session = NonNullable<Awaited<ReturnType<Auth["api"]["getSession"]>>>;

export async function accountView(env: Env, s: Session): Promise<AccountView> {
  const [passkeys, devices] = await env.DB.batch<Record<string, string | null>>([
    env.DB.prepare(`SELECT id, name, createdAt FROM passkey WHERE userId = ?1 ORDER BY createdAt`).bind(s.user.id),
    env.DB.prepare(`SELECT id, client, updatedAt FROM session WHERE userId = ?1 AND expiresAt > ?2 ORDER BY updatedAt DESC`).bind(
      s.user.id,
      new Date().toISOString(),
    ),
  ]);
  return {
    email: s.user.email,
    passkeys: (passkeys?.results ?? []).map((p) => ({ id: p["id"] ?? "", name: p["name"] ?? null, createdAt: p["createdAt"] ?? null })),
    devices: (devices?.results ?? []).map((d) => ({
      id: d["id"] ?? "",
      client: d["client"] ?? "",
      lastUsed: d["updatedAt"] ?? "",
      current: d["id"] === s.session.id,
    })),
  };
}

/** All of it or none: a batch is one transaction. */
export async function deleteAccount(env: Env, user: { id: string; email: string }): Promise<void> {
  const by = (sql: string): D1PreparedStatement => env.DB.prepare(sql).bind(user.id);
  await env.DB.batch([
    env.DB.prepare(`INSERT INTO deleted_user (id, deleted_at) VALUES (?1, ?2) ON CONFLICT(id) DO NOTHING`).bind(user.id, Date.now()),
    by(`DELETE FROM passkey WHERE userId = ?1`),
    by(`DELETE FROM session WHERE userId = ?1`),
    by(`DELETE FROM account WHERE userId = ?1`),
    env.DB.prepare(`DELETE FROM verification WHERE identifier IN (?1, ?2)`).bind(`sign-in-otp-${user.email}`, `email-verification-otp-${user.email}`),
    by(`DELETE FROM user WHERE id = ?1`),
  ]);
}

/** How long a deletion is remembered: far longer than a Worker with data of its own could be down. */
const DELETED_KEPT_MS = 90 * 24 * 3600 * 1000;

export async function cleanUp(env: Env): Promise<void> {
  const now = Date.now();
  const iso = new Date(now).toISOString();
  await env.DB.batch([
    env.DB.prepare(`DELETE FROM limits WHERE expires_at < ?1`).bind(now),
    env.DB.prepare(`DELETE FROM verification WHERE expiresAt < ?1`).bind(iso),
    env.DB.prepare(`DELETE FROM session WHERE expiresAt < ?1`).bind(iso),
    env.DB.prepare(`DELETE FROM deleted_user WHERE deleted_at < ?1`).bind(now - DELETED_KEPT_MS),
  ]);
}
