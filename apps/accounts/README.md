# accounts

The one login of torahlearningtools.com: https://accounts.torahlearningtools.com. A Worker with a D1 database,
built on [better-auth](https://www.better-auth.com), with a few plain pages of its own (`web/`).

It knows who someone is, and nothing of what they do: each app's data is with that app's own Worker, which asks this one
who sent a request. So a login is fixed, or gets a new way to sign in, in one place.

## Signing in

- **A six-digit code by email**: 15 minutes, 5 tries. Asking again sends the same code, since people type the one from the
  first email. No sign-up apart: a new address gets an account when its code is right, and nothing says before then
  whether there was one.
- **A link** in the same email. Asked for on this site's own page, it signs in the browser that it opens in, which asks
  first: mail scanners open links. Then it goes to the page that they came from (`to`, checked again there), as typing the
  code does. Asked for by a phone app that can open one (`"link": true`), it is that app's own address
  (`/app/<id>/sign-in`, `appLinkPath`) and opens the app, which signs in with it. Android goes by the app's manifest and
  this site's `assetlinks.json`, an iPhone by its entitlements and this site's `apple-app-site-association`. Where it
  opens as a page instead, that uses nothing up: it shows the code, and on Android a button that opens the app.
- **A passkey**, added on the account page. They belong to `torahlearningtools.com` (`PASSKEY_DOMAIN`), never to be changed.
  The phone apps use the same ones (`/api/passkeys/*`), if they are in `PHONE_APPS` (`src/apps.ts`): by that this Worker
  knows an app's passkeys, and torahlearningtools.com vouches for the app, in two files of `apps/home`. For a new app, or a
  new signing key, add it there, run `npm run app-links`, and deploy both. A web app uses them too, if it is on that domain
  and named in full in `APP_ORIGINS`; staging's are for its own host, which lets the staging web app use them by
  `/.well-known/webauthn` (`scripts/build-web.mjs`).

- **The stores' reviewers** can't get our emails, and Google wants a login that needs none: `REVIEW_EMAIL` (`wrangler.jsonc`)
  signs in with the code in the secret `REVIEW_CODE`, always the same, and is sent no email (`src/review.ts`). It is an
  ordinary account otherwise. To change the code, change the repository secret, deploy, and correct it in Play Console (App
  content, Sign in details) and App Store Connect. To end it, empty `REVIEW_EMAIL`: removing only the repository secret leaves
  the Worker's.

Emails are counted (`countEmail` in `src/app.ts`) so that nobody can keep someone else out by asking for codes in their
name, or use up the day's emails: half of `MAX_EMAILS_PER_DAY` is for addresses that have an account.

Browsers get a cookie for all of torahlearningtools.com. Apps get a token (`POST /api/sign-in`), which they send as
`Authorization: Bearer`. Sessions last 180 days from when they were last used.

## Another Worker that has to know who is asking

```jsonc
"services": [{ "binding": "ACCOUNTS", "service": "tlt-accounts", "entrypoint": "Accounts" }]
```

```ts
const person = await env.ACCOUNTS.whoIs({ authorization: req.headers.get("authorization") }); // { id, email } or null
```

- Key data by `id`, not by the address.
- To take the cookie of a site on torahlearningtools.com, check the request's `Origin` first, then pass `{ cookie }`.
- `whoIs` makes the session longer, but can't make the browser's cookie so: only this site's account page does. Someone who
  never opens it signs in again after 180 days.
- When `whoIs` throws, answer 503. A 401 makes the apps say that the device was signed out.
- `tellUs({ subject, text })` emails us, at `CONTACT_EMAIL`. The caller limits how often (`shiurim-search`: reported AI answers).
- `deletedSince(ms)` lists the deleted accounts, for deleting what they had: run it from a cron (`apps/shiurim-api` does).

A site sends people to `/sign-in?to=<its page>` and gets them back signed in, by the code or by the link in the email. Only https pages of torahlearningtools.com.

## Working on it

```sh
npm ci
npm test
npm run build
npm run dev        # http://localhost:8790; emails are printed. Needs .dev.vars:
```

```
AUTH_SECRET=<32 characters or more>
BASE_URL=http://localhost:8790
COOKIE_DOMAIN=
COOKIE_PREFIX=tlt
PASSKEY_DOMAIN=
```

After changing better-auth's options or version, `npm run schema` says what the tables should be. Migrations only add: the
old Worker runs a moment longer than they do.

## Deploys

`.github/workflows/accounts.yml`: `main` deploys `tlt-accounts`, `staging` deploys `tlt-accounts-staging`
(https://accounts-staging.torahlearningtools.com), which has its own database, cookie and secret. The first deploy makes the
database and `AUTH_SECRET`. It needs the repository secret `RESEND_API_KEY`: see `docs/cloudflare-setup.md`.

## The sites with a login of their own

By Heart (`apps/baalpeh`) has a sign-in it wrote itself; Missions and Kids (the tzivoshashem2.0 repository) each run
better-auth on a database they share. They were left as they are. Any of them can move here on its own:

1. Bind `ACCOUNTS`, and accept its cookie beside the site's own.
2. At the first request with it, find the site's user **by the address** (both sides proved it by email) and note the
   account's `id` on that row.
3. Send new sign-ins to `/sign-in?to=`, and drop the old way once its last session is over.

By Heart's parent PIN and Missions' stored passwords stay with those sites.
