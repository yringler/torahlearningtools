# torahlearningtools monorepo

Small Torah-learning web apps, each deployed as its own Cloudflare Worker.

- `apps/home` — landing page for torahlearningtools.com (static assets).
- `apps/baalpeh` — Mishnah Ba'al Peh (Vite + React client, Worker API in `worker/`, D1 migrations). See its `README.md` and `docs/`.
- `apps/cheder-flashcards` — kids' Hebrew vocabulary flashcards. Read `apps/cheder-flashcards/CLAUDE.md` before changing it.
- `apps/accounts` — the one login (better-auth: email codes, passkeys), at accounts.torahlearningtools.com. Other Workers ask it who a request is from over a service binding; never add another login. Read its `README.md`.
- `apps/shiurim-api` — what listeners of the shiurim apps (lessons2 repository) saved, synced between their devices, at api.shiurim.torahlearningtools.com. Read its `README.md`.
- `apps/stats` — Counterscale page-view analytics for every site, at stats.torahlearningtools.com behind Cloudflare Access. Nothing to build: the Worker comes from the pinned `@counterscale/server` package. Read its `README.md` (the snippet the sites share, privacy, setup).
- `apps/android` — Android WebView wrapper (Gradle, one flavor per web app) published to Google Play by a manual-only workflow. See its `README.md` and `docs/android-play-setup.md`. Never change an `applicationId`.
- `apps/family` — the family app (Flutter, iOS and Android, `com.torahlearningtools.family`): a native launcher, parent PIN and time limits around the web tools. Read its `README.md` and `docs/family-app/` first. Flutter 3.50.1; run `flutter` commands inside `apps/family`. Never change its `applicationId` or bundle id.

Rules:
- No npm workspaces: run `npm ci`, `npm test`, `npm run build` inside the app's folder. Each app has its own `package-lock.json`.
- One GitHub Actions workflow per app in `.github/workflows/<app>.yml`, path-filtered to `apps/<app>/**`; deploys only from `main`. `accounts` and `shiurim-api` also deploy `staging`, to Workers and databases of their own (`…-staging`).
- Never change a Worker `name`, D1 database name/id, or routes in a `wrangler.jsonc`: deploys must keep updating the existing Workers.
- Deploy setup is documented in `docs/cloudflare-setup.md`.
- The family contract `apps/family/contract/tlt-family.ts` has byte-identical copies in `apps/cheder-flashcards/src/family/contract.ts` and `apps/baalpeh/src/family/contract.ts`. Edit only the source, copy it over both, and run `apps/family/tool/check_contract_copies.sh`.
