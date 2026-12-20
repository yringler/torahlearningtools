import { verifyAccess } from "./access";
import { getHost, getOverview, type Creds, type Range } from "./analytics";
import { RANGES, errorPage, hostPage, overviewPage, type Days, type PageCtx } from "./render";

export interface Env {
  CF_API_TOKEN: string;
  CF_ACCOUNT_ID: string;
  ACCESS_TEAM_DOMAIN: string;
  ACCESS_AUD: string;
  ALLOW_NO_ACCESS?: string;
}

export function parseDays(v: string | null): Days {
  const n = Number(v);
  return (RANGES as readonly number[]).includes(n) ? (n as Days) : 7;
}

export function rangeFor(days: Days, now: Date): Range {
  const end = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
  const start = new Date(end);
  start.setUTCDate(start.getUTCDate() - (days - 1));
  return { start: start.toISOString().slice(0, 10), end: end.toISOString().slice(0, 10) };
}

const HTML_HEADERS = {
  "Content-Type": "text/html; charset=utf-8",
  "Cache-Control": "private, no-store",
  "X-Robots-Tag": "noindex",
  "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-hashes' 'sha256-osjxnKEPL/pQJbFk1dKsF7PYFmTyMWGmVSiL9inhxJY='; form-action 'self'",
};

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname !== "/") return new Response("Not found", { status: 404 });

    let email: string | null = null;
    if (env.ALLOW_NO_ACCESS !== "1") {
      const access = await verifyAccess(request, { teamDomain: env.ACCESS_TEAM_DOMAIN, aud: env.ACCESS_AUD });
      if (!access.ok) return new Response(`Forbidden: ${access.reason}`, { status: 403 });
      email = access.email;
    }

    const days = parseDays(url.searchParams.get("days"));
    const host = url.searchParams.get("host") || null;
    const range = rangeFor(days, new Date());
    const creds: Creds = { accountId: env.CF_ACCOUNT_ID, apiToken: env.CF_API_TOKEN };
    const ctx: PageCtx = { days, host, hosts: [], email };

    try {
      if (!creds.accountId || !creds.apiToken) throw new Error("CF_ACCOUNT_ID and CF_API_TOKEN secrets are not set");
      const [overview, report] = await Promise.all([
        getOverview(creds, range),
        host ? getHost(creds, range, host) : Promise.resolve(null),
      ]);
      ctx.hosts = overview.hosts.map((h) => h.key).sort();
      if (host && !ctx.hosts.includes(host)) ctx.hosts.push(host);
      const html = report ? hostPage(ctx, report) : overviewPage(ctx, overview);
      return new Response(html, { headers: HTML_HEADERS });
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      return new Response(errorPage(ctx, message), { status: 502, headers: HTML_HEADERS });
    }
  },
} satisfies ExportedHandler<Env>;
