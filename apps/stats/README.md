# stats: page views for every site (Counterscale)

https://stats.torahlearningtools.com is [Counterscale](https://counterscale.dev) 3.4.1, a small self-hosted
analytics Worker on Workers Analytics Engine. Every site loads its tracker, and the dashboard has a site
dropdown (sites ordered by traffic over the last 90 days) with views, visitors, top pages, referrers,
countries, browsers and devices for the chosen site and time range.

Nothing is built here, with one patch: Counterscale 3.4.1's dashboard queries hard-code the dataset
`metricsDataset`, so `scripts/patch-dataset.mjs` (run by `postinstall`) points them at this Worker's own
dataset from `wrangler.jsonc`. The Worker code and the prebuilt dashboard come from the npm package
`@counterscale/server` (pinned in `package.json`); `wrangler.jsonc` points into `node_modules` and replaces
the package's own config, so `npx @counterscale/cli install` is not used. `.github/workflows/stats.yml`
bundles it on pull requests (`npm run check`, a dry run) and deploys from `main`.

## What it records

No cookies and no IP address. Each page view: site ID, host, path, referrer, UTM tags, country, the
user-agent string (browser, version, device type), and whether it starts a new visit (Counterscale works
that out from an `If-Modified-Since` header, not an ID). Analytics Engine keeps 90 days. Counterscale's
optional daily R2 roll-ups for longer history are off (no bucket, `CF_STORAGE_ENABLED` "false").

The public privacy policy (`apps/home/public/privacy.html#page-views`) describes this. Change both together.

## The snippet every site uses

The site ID is the page's host, so the dropdown lists hosts and no list of IDs needs keeping. One snippet,
identical everywhere, runs after the page has loaded and adds the tracker only:

- on `*.torahlearningtools.com` and `shaarhayichudresources.com` (not on localhost or preview hosts), and
- outside our apps: not when the user agent carries `TorahLearningToolsAndroid/` or `TorahLearningToolsFamily/`,
  and not when the family app's `window.TLTFamily` is there. The store listings and the family app promise
  no analytics, and the family app is in Apple's Kids category.

Where it lives:

| Repo | Sites | Where |
| --- | --- | --- |
| torahlearningtools | torahlearningtools.com, byheart., chederflashcards. | inline in `apps/home/public/*.html`, `apps/baalpeh/index.html`, `apps/cheder-flashcards/index.html` |
| tzivoshashem2.0 | kids., missions. | `apps/{kids,sheets}/web/stats.js`; their CSP allows the stats host |
| chassidus-archive | shiurim., archive.shiurim., explore.shiurim., collections.shiurim. | `sites/packages/ui/src/stats.ts`; each site's CSP allows its hash and the stats host |
| shaar-hayichud-sections | www.shaarhayichudresources.com | `site/hugo/layouts/partials/stats.html` |

A site with a Content-Security-Policy needs `https://stats.torahlearningtools.com` in `script-src` (the
tracker) and `connect-src` (it sends with XHR to `/cache` and `/collect`), plus the inline snippet's hash or
a same-origin copy of it.

The dashboard reports itself as the site `counterscale-dev` (hard-coded in Counterscale); ignore that entry.

## One-time setup (owner)

Do 1–3 before the first deploy, so the dashboard is never public.

1. **Read-only API token for the dashboard.** Cloudflare dashboard → Account API tokens → Create token →
   Custom: permission **Account → Account Analytics → Read**, your account only. Add it on GitHub
   (`yringler/torahlearningtools` → Settings → Environments → `production`, or repository secrets) as
   **`COUNTERSCALE_API_TOKEN`**. The deploy writes it to the Worker as the secret `CF_BEARER_TOKEN`. The
   account ID is the `CF_ACCOUNT_ID` var in `wrangler.jsonc` (the `CLOUDFLARE_ACCOUNT_ID` GitHub secret is
   empty; wrangler finds the account from the deploy token). The existing deploy token
   (`docs/cloudflare-setup.md`) already covers the deploy and the custom domain.
2. **Cloudflare Access for the dashboard.** Zero Trust → Access → Applications → Add an application →
   Self-hosted. Name `Stats`. Public hostname: `stats.torahlearningtools.com`, no path. Add a policy: action
   **Allow**, include **Emails** → your address. Login with the default one-time PIN (or Google) is fine.
3. **Let the tracker through.** Add a second self-hosted application, `Stats tracker (public)`, with three
   public hostnames: `stats.torahlearningtools.com` with path `tracker.js`, with path `collect`, and with path
   `cache`. Policy: action **Bypass**, include **Everyone**. Access applies the most specific path, so only
   these three stay public. Without this step the sites' page views are blocked at the Access login.
4. **Deploy.** Merge to `main`, or run the `stats` workflow by hand. It creates the `counterscale` Worker,
   the custom domain and DNS record, and the Analytics Engine dataset `torahlearningtools_stats` on first write. (Not Counterscale's default
   `metricsDataset`: stats.emunas.com, another Counterscale on this account, uses that one.)

Check: https://stats.torahlearningtools.com asks you to log in through Access;
https://stats.torahlearningtools.com/tracker.js loads without a login. The sites start reporting once their
own changes are deployed.

Counterscale's own password is off (`CF_AUTH_ENABLED` "false"): Access is the only gate.

## Upgrading Counterscale

Bump `@counterscale/server` in `package.json`, `npm install` (the patch must still report its queries), `npm run check`. Compare the package's
`wrangler.json` with `wrangler.jsonc` (bindings, `compatibility_date`, flags) and carry over changes; keep
`name`, `routes` and the dataset name (`torahlearningtools_stats`).
