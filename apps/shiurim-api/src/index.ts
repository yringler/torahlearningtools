import { Hono } from "hono";
import type { Env, Person } from "./env";
import { APPS, parseSync, purge, sync, TooLarge, TooMany } from "./items";

const MOST_BODY_CHARS = 1_500_000;

/** Whether `origin` is one of `allowed`; a "*" there stands for one host label. */
function originAllowed(origin: string, allowed: string): boolean {
  return allowed.split(",").some((entry) => {
    const [before = "", after] = entry.trim().split("*");
    if (after === undefined) return before === origin;
    return origin.startsWith(before) && origin.endsWith(after) && /^[a-z0-9-]+$/.test(origin.slice(before.length, -after.length));
  });
}

const app = new Hono<{ Bindings: Env; Variables: { person: Person } }>();

app.use("*", async (c, next) => {
  const origin = c.req.header("origin");
  if (origin !== undefined) {
    if (!originAllowed(origin, c.env.APP_ORIGINS)) return c.json({ error: "origin" }, 403);
    const cors = { "Access-Control-Allow-Origin": origin, "Access-Control-Allow-Headers": "authorization, content-type", "Access-Control-Max-Age": "86400", Vary: "Origin" };
    if (c.req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    await next();
    for (const [k, v] of Object.entries(cors)) c.res.headers.set(k, v);
  } else {
    await next();
  }
  c.res.headers.set("Cache-Control", "no-store");
  return;
});

/** Everything here is somebody's own. Only a token is asked about: with no cookies, no page can act for a visitor. */
app.use("/v1/*", async (c, next) => {
  const authorization = c.req.header("authorization");
  let person: Person | null = null;
  if (authorization) {
    try {
      person = await c.env.ACCOUNTS.whoIs({ authorization });
    } catch (e) {
      // Not 401: the apps would take it for signed out.
      console.error(e);
      return c.json({ error: "accounts_unavailable" }, 503);
    }
  }
  if (!person) return c.json({ error: "signed_out" }, 401);
  if (!(await c.env.RATE.limit({ key: person.id })).success) return c.json({ error: "rate_limited", retryAfterSec: 60 }, 429);
  c.set("person", person);
  return next();
});

/** Sends a device's changes and gets the others': README.md, "Sync". */
app.post("/v1/:app/sync", async (c) => {
  const name = c.req.param("app");
  if (!APPS.has(name)) return c.json({ error: "not_found" }, 404);
  const text = await c.req.text();
  if (text.length > MOST_BODY_CHARS) return c.json({ error: "too_large" }, 413);
  let asked: ReturnType<typeof parseSync> = null;
  try {
    asked = parseSync(JSON.parse(text));
  } catch {
    // Not JSON.
  }
  if (!asked) return c.json({ error: "bad_request" }, 400);
  return c.json(await sync(c.env.DB, c.var.person.id, name, asked.since, asked.items, Date.now()));
});

app.notFound((c) => c.json({ error: "not_found" }, 404));
app.onError((e, c) => {
  if (e instanceof TooMany) return c.json({ error: "too_many_items" }, 413);
  if (e instanceof TooLarge) return c.json({ error: "too_large" }, 413);
  console.error(e);
  return c.json({ error: "server" }, 500);
});

export default {
  fetch: app.fetch,
  scheduled: (_event, env, ctx) => ctx.waitUntil(purge(env.DB, (since) => env.ACCOUNTS.deletedSince(since))),
} satisfies ExportedHandler<Env>;
