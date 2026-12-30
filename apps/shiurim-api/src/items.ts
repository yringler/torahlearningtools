export const APPS: ReadonlySet<string> = new Set(["archive", "emunas", "shaar_hayichud"]);

/** The most that are sent, or taken, at once; a device with more asks again. */
export const PAGE = 500;
/** An account's most items in one app: many times what anyone learns, and little to store. */
export const MOST_ITEMS = 50_000;
const MOST_VALUE_CHARS = 200_000;
/** D1 takes no string over 2 MB, and all the items go to it as one. */
const MOST_BYTES = 1_900_000;

export interface Item {
  kind: string;
  key: string;
  /** The app's own JSON, as text; null for deleted. */
  value: string | null;
  at: number;
}

export interface Changes {
  /** To ask from next time. */
  rev: number;
  items: Item[];
  more: boolean;
}

/** What a device sent, or null when it isn't that. */
export function parseSync(json: unknown): { since: number; items: Item[] } | null {
  if (typeof json !== "object" || json === null) return null;
  const { since, items } = json as Record<string, unknown>;
  if (!Number.isSafeInteger(since) || (since as number) < 0 || !Array.isArray(items) || items.length > PAGE) return null;
  const out = new Map<string, Item>();
  for (const x of items as unknown[]) {
    if (typeof x !== "object" || x === null) return null;
    const { kind, key, value, at } = x as Record<string, unknown>;
    if (typeof kind !== "string" || !/^[a-z_]{1,24}$/.test(kind)) return null;
    if (typeof key !== "string" || key.length === 0 || key.length > 300) return null;
    if (value !== null && (typeof value !== "string" || value.length > MOST_VALUE_CHARS)) return null;
    if (!Number.isSafeInteger(at) || (at as number) < 0) return null;
    // One statement can't write a row twice.
    const id = `${kind}\n${key}`;
    const before = out.get(id);
    if (!before || before.at < (at as number)) out.set(id, { kind, key, value, at: at as number });
  }
  return { since: since as number, items: [...out.values()] };
}

export class TooMany extends Error {}
export class TooLarge extends Error {}

/**
 * Takes a device's changes, and gives what changed since it last asked, its own among them: and where a
 * later change was here already, that one, whatever the device had heard of.
 */
export async function sync(db: D1Database, userId: string, app: string, since: number, items: Item[], now: number): Promise<Changes> {
  const sent = JSON.stringify(items);
  if (new TextEncoder().encode(sent).length > MOST_BYTES) throw new TooLarge();
  if (items.length > 0) {
    // There are never more items than revs, so few accounts are ever counted.
    const rev = (await db.prepare(`SELECT rev FROM latest WHERE user_id = ?1 AND app = ?2`).bind(userId, app).first<number>("rev")) ?? 0;
    if (rev > MOST_ITEMS) {
      // Only what is new counts: who has too many can still change them.
      const n = await db
        .prepare(
          `SELECT (SELECT count(*) FROM item WHERE user_id = ?1 AND app = ?2) AS n, (
             SELECT count(*) FROM json_each(?3) AS j WHERE NOT EXISTS (
               SELECT 1 FROM item WHERE user_id = ?1 AND app = ?2 AND kind = j.value ->> 'kind' AND key = j.value ->> 'key')) AS more`,
        )
        .bind(userId, app, sent)
        .first<{ n: number; more: number }>();
      if (n && n.more > 0 && n.n + n.more > MOST_ITEMS) throw new TooMany();
    }
  }
  const read = db
    .prepare(`SELECT kind, key, value, at, rev FROM item WHERE user_id = ?1 AND app = ?2 AND rev > ?3 ORDER BY rev LIMIT ?4`)
    .bind(userId, app, since, PAGE + 1);
  const latest = db.prepare(`SELECT rev FROM latest WHERE user_id = ?1 AND app = ?2`).bind(userId, app);
  // A batch is one transaction, so no two devices get the same revs.
  const results = await db.batch<Record<string, unknown>>(
    items.length === 0
      ? [latest, read]
      : [
          db.prepare(`INSERT INTO latest (user_id, app, rev) VALUES (?1, ?2, 0) ON CONFLICT DO NOTHING`).bind(userId, app),
          db
            .prepare(
              `INSERT INTO item (user_id, app, kind, key, value, at, rev)
               SELECT ?1, ?2, j.value ->> 'kind', j.value ->> 'key', j.value ->> 'value', min(j.value ->> 'at', ?4), latest.rev + 1 + j.key
               FROM json_each(?3) AS j, latest
               WHERE latest.user_id = ?1 AND latest.app = ?2
               ON CONFLICT (user_id, app, kind, key) DO UPDATE SET
                 value = CASE WHEN excluded.at > item.at THEN excluded.value ELSE item.value END,
                 at = max(excluded.at, item.at),
                 rev = excluded.rev`,
            )
            .bind(userId, app, sent, now),
          db.prepare(`UPDATE latest SET rev = rev + ?3 WHERE user_id = ?1 AND app = ?2`).bind(userId, app, items.length),
          latest,
          read,
        ],
  );
  const rows = (results.at(-1)?.results ?? []) as unknown as (Item & { rev: number })[];
  const more = rows.length > PAGE;
  const page = more ? rows.slice(0, PAGE) : rows;
  return {
    rev: more ? (page.at(-1)?.rev ?? since) : Number(results.at(-2)?.results[0]?.["rev"] ?? 0),
    items: page.map(({ kind, key, value, at }) => ({ kind, key, value, at })),
    more,
  };
}

/** Deletes what the accounts deleted lately had here. */
export async function purge(db: D1Database, deletedSince: (since: number) => Promise<{ id: string; at: number }[]>): Promise<void> {
  // A day over again: a sync may have been under way when its account went.
  const until = (await db.prepare(`SELECT until FROM purged`).first<number>("until")) ?? 0;
  const gone = await deletedSince(Math.max(0, until - 24 * 3600 * 1000));
  const last = gone.at(-1);
  if (!last) return;
  const ids = JSON.stringify(gone.map((g) => g.id));
  await db.batch([
    db.prepare(`DELETE FROM item WHERE user_id IN (SELECT value FROM json_each(?1))`).bind(ids),
    db.prepare(`DELETE FROM latest WHERE user_id IN (SELECT value FROM json_each(?1))`).bind(ids),
    db.prepare(`UPDATE purged SET until = max(until, ?1)`).bind(last.at),
  ]);
}
