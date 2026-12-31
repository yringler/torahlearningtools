import { WorkerEntrypoint } from "cloudflare:workers";
import { cleanUp } from "./account";
import { app } from "./app";
import { createAuth } from "./auth";
import { noticeEmail, sendEmail } from "./email";
import type { Env } from "./env";

export interface Person {
  id: string;
  email: string;
}

/**
 * What the other Workers of this Cloudflare account use, over a service binding with `"entrypoint": "Accounts"`:
 * none of them reads this database, or signs anyone in. Not reachable from outside.
 */
export class Accounts extends WorkerEntrypoint<Env> {
  /**
   * Who sent a request, by its `Authorization` header or its cookies; null for nobody. A Worker that passes on
   * cookies has to have checked the request's Origin itself.
   */
  async whoIs(credentials: { authorization?: string | null; cookie?: string | null }): Promise<Person | null> {
    const headers = new Headers();
    if (credentials.authorization) headers.set("authorization", credentials.authorization);
    else if (credentials.cookie) headers.set("cookie", credentials.cookie);
    else return null;
    const s = await createAuth(this.env).api.getSession({ headers });
    return s && { id: s.user.id, email: s.user.email };
  }

  /** The accounts deleted since a time (ms), whose data is to go everywhere. Kept for 90 days. */
  async deletedSince(since: number): Promise<{ id: string; at: number }[]> {
    const { results } = await this.env.DB.prepare(`SELECT id, deleted_at AS at FROM deleted_user WHERE deleted_at >= ?1 ORDER BY deleted_at LIMIT 1000`)
      .bind(since)
      .all<{ id: string; at: number }>();
    return results;
  }

  /**
   * An email to whoever runs these sites (`CONTACT_EMAIL`), for something they should see at once. It counts for no
   * limit here: the Worker that calls it keeps its own, so that it can't use up the emails people sign in with.
   */
  async tellUs(message: { subject: string; text: string }): Promise<void> {
    await sendEmail(this.env, this.env.CONTACT_EMAIL, noticeEmail(message.subject, message.text));
  }
}

export default {
  fetch: (req, env, ctx) => (new URL(req.url).pathname.startsWith("/api/") ? app.fetch(req, env, ctx) : env.ASSETS.fetch(req)),
  scheduled: (_event, env, ctx) => ctx.waitUntil(cleanUp(env)),
} satisfies ExportedHandler<Env>;
