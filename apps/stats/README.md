# stats

https://stats.torahlearningtools.com: one private page showing traffic for every site on the Cloudflare
account, from Cloudflare Web Analytics. It is behind Cloudflare Access.

- **All sites** (default): page views and visits for the range, a per-day chart, and a table of every
  hostname that reported, largest first. Click a site (or use the picker) to drill in.
- **One site**: the same chart, plus top pages, referrers, countries and devices.
- Range: today, 7 days or 30 days (UTC days).

## How it works

Nothing here collects data. Cloudflare does:

1. Each site's pages load Cloudflare's beacon (`static.cloudflareinsights.com/beacon.min.js`). On a site
   proxied through Cloudflare with Web Analytics' **automatic setup** on, Cloudflare injects the beacon
   into the HTML itself; otherwise the page includes a one-line `<script>` with the site's token.
2. The beacon reports each page load to Cloudflare, which stores it in the account-level dataset
   `rumPageloadEventsAdaptiveGroups`.
3. This Worker asks the [GraphQL Analytics API](https://developers.cloudflare.com/analytics/graphql-api/)
   for that dataset grouped by `requestHost`. That is why it needs no list of sites: any hostname that
   reports shows up in the picker by itself.

Views are page loads (`count`). Visits (`sum.visits`) are page loads whose referrer is a different host,
i.e. someone arriving. On busy days Cloudflare may sample, so numbers can be estimates.

Each request is checked twice: Access stops anyone not signed in, and the Worker verifies the Access JWT
(signature against your team's keys, audience, issuer, expiry) and returns 403 otherwise, so the page stays
closed even if the Access app is ever removed. `workers_dev` and preview URLs are off for the same reason.
The page's CSP blocks scripts, so the injected beacon does not count the stats page itself.

## One-time setup

1. **Analytics token.** Cloudflare dashboard → **Account API tokens** → **Create Token** → Custom:
   permission **Account → Account Analytics → Read**, account resources = your account.
   ([docs](https://developers.cloudflare.com/analytics/graphql-api/getting-started/authentication/api-token-auth/))
2. **First deploy.** Merge to `main`; `.github/workflows/stats.yml` deploys the Worker
   `torahlearningtools-stats` and creates the custom domain `stats.torahlearningtools.com` (the
   deploy token already has Workers Routes edit on the zone; see `docs/cloudflare-setup.md`). Until
   step 4 the page answers 403.
3. **Access app.** Zero Trust → **Access → Applications → Add an application → Self-hosted**:
   domain `stats.torahlearningtools.com`, policy **Allow** with your email (or your login method).
   Copy its **Application Audience (AUD) Tag** from the app's overview, and your team domain
   (`<team>.cloudflareaccess.com`) from **Settings → Custom pages / Team domain**.
4. **Secrets** (from `apps/stats`, logged in with `npx wrangler login`):
   ```sh
   npx wrangler secret put CF_API_TOKEN        # token from step 1
   npx wrangler secret put CF_ACCOUNT_ID
   npx wrangler secret put ACCESS_TEAM_DOMAIN  # e.g. yourteam.cloudflareaccess.com
   npx wrangler secret put ACCESS_AUD          # AUD tag from step 3
   ```
   Secrets survive later deploys.
5. **Check which sites report.** Open the page. Every site with traffic should be in the picker. A site
   that's missing isn't sending the beacon:
   - On the `torahlearningtools.com` zone: dashboard → **Analytics & Logs → Web Analytics** → the zone's
     site → **Manage site**: automatic setup should be on for the zone (it covers every subdomain).
   - Sites on another zone (e.g. `tzivoshashem.com`) or not proxied (e.g. `*.pages.dev`): add the site in
     Web Analytics (automatic setup if proxied, otherwise copy its JS snippet into the page's `<head>`).

## Develop

```sh
cp .dev.vars.example .dev.vars   # real token + account id; ALLOW_NO_ACCESS=1 skips the Access check locally
npm ci
npm run dev        # http://localhost:8787
npm test
npm run typecheck
```

Code: `src/index.ts` (routing, Access, range), `src/analytics.ts` (GraphQL queries),
`src/render.ts` (HTML and the SVG chart), `src/access.ts` (JWT check).
