import { createExecutionContext, env as bindings, waitOnExecutionContext } from "cloudflare:test";
import { beforeEach, describe, expect, it } from "vitest";
import type { Env } from "../src/env";
import worker from "../src/index";
import { PAGE, purge, sync, type Changes, type Item } from "../src/items";

let down = false;
let deleted: { id: string; at: number }[] = [];
const env: Env = {
  ...bindings,
  APP_ORIGINS: bindings.APP_ORIGINS,
  DB: bindings.DB,
  RATE: { limit: async () => ({ success: true }) },
  ACCOUNTS: {
    whoIs: async ({ authorization }) => {
      if (down) throw new Error("down");
      const token = authorization?.replace("Bearer ", "");
      return token && token.length === 1 ? { id: `user-${token}`, email: `${token}@example.com` } : null;
    },
    deletedSince: async (since) => deleted.filter((d) => d.at >= since),
  },
};

beforeEach(async () => {
  down = false;
  deleted = [];
  await env.DB.batch([env.DB.prepare("DELETE FROM item"), env.DB.prepare("DELETE FROM latest"), env.DB.prepare("UPDATE purged SET until = 0")]);
});

async function post(token: string | null, since: number, items: unknown[], o: { app?: string; origin?: string } = {}) {
  const ctx = createExecutionContext();
  const res = await worker.fetch(
    new Request(`https://api.example/v1/${o.app ?? "archive"}/sync`, {
      method: "POST",
      headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), ...(o.origin ? { origin: o.origin } : {}) },
      body: JSON.stringify({ since, items }),
    }),
    env,
    ctx,
  );
  await waitOnExecutionContext(ctx);
  return { status: res.status, headers: res.headers, json: (await res.json()) as Changes & { error?: string } };
}
const goal = (key: string, value: string | null, at: number): Item => ({ kind: "goal", key, value, at });

describe("sync", () => {
  it("brings one device's changes to another, once", async () => {
    const first = await post("a", 0, [goal("1", '{"name":"תניא"}', 100), goal("2", "{}", 100)]);
    expect(first.json).toMatchObject({ rev: 2, more: false });
    const second = await post("a", 0, []);
    expect(second.json.items).toEqual([goal("1", '{"name":"תניא"}', 100), goal("2", "{}", 100)]);
    expect((await post("a", second.json.rev, [])).json).toEqual({ rev: 2, items: [], more: false });
  });

  it("keeps the latest, in whatever order they come; what is deleted stays so", async () => {
    await post("a", 0, [goal("1", "new", 200)]);
    await post("a", 0, [goal("1", "old", 100)]);
    expect((await post("a", 0, [])).json.items).toEqual([goal("1", "new", 200)]);
    await post("a", 0, [goal("1", null, 300)]);
    await post("a", 0, [goal("1", "offline edit", 250)]);
    expect((await post("a", 0, [])).json.items).toEqual([goal("1", null, 300)]);
    await post("a", 0, [goal("1", "again", 400)]);
    expect((await post("a", 0, [])).json.items).toEqual([goal("1", "again", 400)]);
  });

  it("takes no time later than now: a wrong clock would win for good", async () => {
    const before = Date.now();
    const { json } = await post("a", 0, [goal("1", "x", before + 1e10)]);
    expect(json.items[0]?.at).toBeGreaterThanOrEqual(before);
    expect(json.items[0]?.at).toBeLessThanOrEqual(Date.now());
  });

  it("keeps people apart, and apps", async () => {
    await post("a", 0, [goal("1", "mine", 100)]);
    expect((await post("b", 0, [])).json.items).toEqual([]);
    expect((await post("a", 0, [], { app: "emunas" })).json.items).toEqual([]);
    await post("b", 0, [goal("1", "theirs", 900)]);
    expect((await post("a", 0, [])).json.items).toEqual([goal("1", "mine", 100)]);
  });

  it("gives many in pages, losing none", async () => {
    const all = Array.from({ length: PAGE * 2 + 10 }, (_, i) => goal(`k${i}`, "{}", 1));
    for (let i = 0; i < all.length; i += PAGE) await sync(env.DB, "user-a", "archive", 0, all.slice(i, i + PAGE), 10);
    const got = new Set<string>();
    let since = 0;
    for (let more = true, pages = 0; more && pages < 5; pages++) {
      const { json } = await post("a", since, []);
      for (const i of json.items) got.add(i.key);
      since = json.rev;
      more = json.more;
    }
    expect(got.size).toBe(all.length);
  });

  it("loses nothing when devices sync at once", async () => {
    await Promise.all(Array.from({ length: 8 }, (_, i) => post("a", 0, [goal(`x${i}`, "{}", 1), goal(`y${i}`, "{}", 1)])));
    const { json } = await post("a", 0, []);
    expect(json.items).toHaveLength(16);
    const revs = await env.DB.prepare("SELECT count(DISTINCT rev) AS n FROM item").first("n");
    expect(revs).toBe(16);
  });

  it("takes the later of two changes to one item in the same request", async () => {
    const { json } = await post("a", 0, [goal("1", "later", 5), goal("1", "earlier", 4)]);
    expect(json.items).toEqual([goal("1", "later", 5)]);
  });
});

describe("who and what", () => {
  it("is for who is signed in", async () => {
    expect((await post(null, 0, [])).status).toBe(401);
    expect((await post("unknown", 0, [])).json.error).toBe("signed_out");
    down = true;
    expect((await post("a", 0, [])).status).toBe(503);
  });

  it("refuses what isn't a sync", async () => {
    const bad: unknown[][] = [[{}], [{ ...goal("1", "x", 1), kind: "Goal!" }], [{ ...goal("", "x", 1) }], [{ ...goal("1", "x", 1.5) }], [{ ...goal("1", "x", 1), value: 5 }], [null]];
    for (const items of bad) expect((await post("a", 0, items)).status).toBe(400);
    expect((await post("a", -1, [])).status).toBe(400);
    expect((await post("a", 0, [], { app: "other" })).status).toBe(404);
  });

  it("answers the apps' own pages only", async () => {
    expect((await post("a", 0, [], { origin: "https://evil.example" })).status).toBe(403);
    const ok = await post("a", 0, [], { origin: "https://pr-1.preview.example" });
    expect(ok.headers.get("access-control-allow-origin")).toBe("https://pr-1.preview.example");
    expect((await post(null, 0, [], { origin: "https://app.example" })).headers.get("access-control-allow-origin")).toBe("https://app.example");
  });

  it("forgets the accounts that were deleted", async () => {
    await post("a", 0, [goal("1", "x", 1)]);
    await post("b", 0, [goal("1", "x", 1)]);
    deleted = [{ id: "user-a", at: 5000 }];
    await purge(env.DB, env.ACCOUNTS.deletedSince);
    expect((await env.DB.prepare("SELECT DISTINCT user_id AS u FROM item").all()).results).toEqual([{ u: "user-b" }]);
    expect(await env.DB.prepare("SELECT until FROM purged").first("until")).toBe(5000);
  });
});
