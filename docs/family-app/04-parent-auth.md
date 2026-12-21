# Family app: parent authentication

Status: decision for the owner and the implementation team. It refines `01-concept.md` §3.1 ("Getting in: the
parent gate") and §4.4, and replaces its "forgot PIN means reinstall" rule for parents who link an email. Claims
about By Heart were checked against `apps/baalpeh` (worker, migrations 0001–0008, `docs/PARENT_MODE.md`).

---

## 0. Decision in one table

| Question | Decision |
|---|---|
| Model | **(b) A local PIN, plus an optional parent email linked to the device** for PIN recovery and change notices. No account, no sign-in, no password. Without an email the app works exactly as the concept says (reinstall to reset). |
| What proves "parent" day to day | The 4-digit PIN, checked **on the device**, always offline-capable. The email is never a way into the parent area by itself. |
| What the email adds | (1) **Forgot PIN:** an emailed 6-digit code, typed on the same device, lets the parent choose a new PIN. Settings are kept. (2) **Notices:** an email whenever the PIN is changed or reset, when the email is removed, and when someone keeps guessing the PIN. |
| Magic link or code | **Code only.** The email has no link that does anything. Works when the inbox is on another device (the usual case: the app is on the child's tablet, the email on the parent's phone), needs no universal links / App Links, and nothing for a link scanner to trigger. |
| Child who can read the parent's email | Can reset the PIN. We do not pretend otherwise. It is **always detected**: the parent's own PIN stops working, a notice email goes out, and the parent area shows a permanent "PIN was reset by email" entry. A parent whose child can read that inbox turns **"Allow PIN reset by email" off** (notices stay on). No cool-down (reasoning in §3.3). |
| Backend | **The existing `baalpeh` Worker** (`byheart.torahlearningtools.com`), new cookieless routes under `/api/family/v1/*`, one additive migration `0009_family_link.sql`. Reuses Resend, `AUTH_SECRET`, `limit()`, crypto helpers, email layout and cron. No new Worker, no renamed Worker, D1 or route. |
| Turnstile | **Not on the family routes.** No third-party script in the Kids app. Abuse is held by tight per-email, per-IP and per-device limits (§6.4). |
| Same account as By Heart? | **Same email, separate record, separate PIN, in v1.** Linking an email does not create a By Heart `users` row and does not touch By Heart's parent PIN. The concept's rule stands: the native PIN never unlocks By Heart's parent mode (§4). |
| Settings sync across devices | **Later.** v1 stores nothing about settings on the server. The design leaves a clean path (§8). |
| Where the PIN hash lives | **Only on the device**, in the Keychain / Android Keystore-backed secure storage. The server never sees the PIN or a hash of it. |

---

## 1. What exists in By Heart, and what is reusable

By Heart (`apps/baalpeh`, Worker `baalpeh`, D1 `baalpeh`, origin `https://byheart.torahlearningtools.com`, email
from `noreply@mail.torahlearningtools.com` through Resend) has:

| Piece | Where | Reuse for the family app |
|---|---|---|
| Email sign-in, link **or** 6-digit code, 15 min, 5 tries, newest-only, Turnstile on request | `worker/routes/auth.ts`, `login_requests` | **Pattern reused, endpoint not.** `/api/auth/request` needs a Turnstile token and creates a By Heart session cookie and a `users` row on verify. `login_requests.scope` has a `CHECK (scope IN ('learner','parent'))` that SQLite can't widen without a table rebuild. The family app gets its own code table and routes (§6). |
| Cookie sessions `__Host-bp_session` / `__Host-bp_parent` | `worker/lib/session.ts` | **Not used.** A native app should hold a bearer token in secure storage, not cookies. |
| CSRF check: every non-GET `/api/*` must carry `Origin == APP_ORIGIN` or `Sec-Fetch-Site: same-origin` | `worker/lib/origin.ts` | **Must be changed** to skip the Origin test for `/api/family/*` (cookieless, bearer-auth routes are not CSRF-able). The JSON content-type and body-size checks stay. |
| Server-checked account PIN (PBKDF2, 5 tries then lock, reset by link) | `worker/lib/pin.ts`, `account_pins`, `pin_resets` | **Not used** (the family PIN is local). Its notice rule is copied: *a PIN change is emailed before it is committed; if the email can't be sent, the PIN is not changed.* |
| Notice / reset / lockout emails | `worker/email/pinNoticeEmail.ts`, `pinResetEmail.ts`, `pinLockedEmail.ts`, `layout.ts`, `sender.ts` | **Reused** layout, `pickSender`, `deviceLabel`-style formatting and the tz handling. New templates with family wording. |
| Rate limits (`rate_limits`, HMAC'd subjects) | `worker/lib/rateLimit.ts` | **Reused as-is** with new bucket names. |
| `randomCode`, `randomToken`, `hmacHex`, `sha256Hex`, `safeEqualHex`, `maskEmail` | `worker/lib/crypto.ts`, `mask.ts` | **Reused as-is.** |
| Daily cron cleanup | `worker/cron.ts` | **Extended** with two deletes. |
| Android App Links for `/auth/verify` | `apps/android/.../baalpeh/AndroidManifest.xml`, `assetlinks.json` planned in `public/.well-known/` (not yet present) | **Not needed.** The code flow avoids App Links on Android and `apple-app-site-association` + Associated Domains on iOS, and the "link opened on the wrong device" problem. |

Can the native app use By Heart's existing sign-in unchanged? Only by sending a forged `Origin` header, solving
Turnstile in a hidden WebView (a third-party script in a Kids app, concept open question 2) and holding a cookie it
doesn't need. Not worth it: the new routes are about 250 lines on top of existing helpers.

---

## 2. The three models, weighed

| | (a) Local PIN only | **(b) Local PIN + optional linked email** | (c) Mandatory account |
|---|---|---|---|
| Forgot PIN | Reinstall, lose settings and on-device progress | Emailed code, keep everything; reinstall still works | Email sign-in |
| Notices of PIN changes | None | Yes | Yes |
| Onboarding | Fastest | Same as (a); email is one optional step | Email + code before the child can use anything |
| Offline | Full | Full for unlock; email steps need a connection | Unlock can stay local, but setup needs a connection |
| Kids category / privacy | Collects nothing | Collects a parent email, optional, behind the gate; in-app removal = deletion | Collects an email from every family; 5.1.1(v) "let people use it without a login" pushes against it |
| Child with email access | n/a (reinstall is the only reset) | Can reset, always detected; parent can turn reset-by-email off | Same as (b), plus can sign in elsewhere |
| Server work | None | Small (§6) | Large: accounts, sessions, deletion, probably sync |
| Fits the concept's "no account in v1" | Yes | Yes: a device link, not an account; nothing to sign in to | No |

**(b) wins.** It keeps (a) as the default experience and the v1 no-account stance, answers the owner's two wishes
(recovery and "your PIN was changed"), and costs a small, additive change to a Worker that already sends exactly
these emails. (c) buys nothing v1 needs; its real value (multi-device settings) is the later family account (§8).

---

## 3. Threat model

### 3.1 Who can do what

| Actor | Can | Cannot | How it's noticed |
|---|---|---|---|
| **Child with the device**, no PIN, no email | Use allowed tools; tap Parents and guess | Open the parent area; change anything; reset by email | Growing delay after wrong tries; after 10 wrong in a row an email (if linked), at most one a day; a "wrong PIN entered N times" line in the parent area |
| Same child, **if the OS lets them delete apps** | Reinstall: fresh app, defaults, new PIN | Keep the parent's settings | Parent's PIN no longer works; tiles/limits are back to defaults. The parent area says to block app deletion in Screen Time / Family Link. |
| **Child who saw the PIN** (shoulder-surfing) | Everything the parent can, including changing the PIN | Change the PIN without an email going out (when linked) | PIN-change notice email; parent's PIN stops working; the parent-area log |
| **Child with the device + the parent's email** (e.g. it's the parent's phone) | Tap Forgot PIN, read the code, set a new PIN | Do it silently; do it if "Allow PIN reset by email" is off; do it from another device | The code email itself ("someone tapped Forgot PIN"); the reset notice; **the parent's own PIN stops working**; a permanent log entry "PIN reset by email" in the parent area |
| **Lost or stolen device** (finder has no email access) | What a child can | Reset the PIN; the device token only lets them trigger rate-limited emails *to the parent* | Recovery-code emails the parent didn't ask for |
| **Internet attacker** | Ask for link codes to any address (email bombing) | More than 3 an hour / 6 a day per address; guess a code (5 tries per code, 10^6 space, 15 min); read anything (there is nothing to read) | Rate limits; codes say "ignore if you didn't ask" |
| **Someone who breaches the server** | Read linked emails and device labels; send emails | Learn or change any PIN (no PIN data on the server); change device settings | n/a |

### 3.2 What we deliberately don't stop

- A child who reads the parent's inbox **and** the parent leaves reset-by-email on. We make it loud, not impossible.
- Reinstall, clock changes and app deletion: OS controls own these (concept §1).
- Extraction of the local PIN hash from a rooted/jailbroken device: a 4-digit PIN falls to brute force once the hash
  is out. Secure storage and the fact that it guards only this device's settings make that acceptable. This is also
  why the hash must never protect anything server-side (§4).

### 3.3 Why no cool-down on recovery

A delay ("the code works from 1 hour after asking") only helps if the parent sees the request email before the child
does. In the case the owner raised, the inbox is on the device the child holds, so the child sees and deletes it
first; the delay just makes every honest parent wait. Detection that the child **can't** suppress already exists:
the child doesn't know the old PIN, so after a reset the parent's PIN fails the next time they use it, and the
log entry says why. The real lever for a family whose child reads that inbox is the switch that turns
reset-by-email off. The cool-down stays a one-constant server change (`RECOVERY_DELAY_SEC`, default 0) if the owner
wants it later.

---

## 4. Relation to By Heart's account and parent mode

- **One email, two records.** The family link is a `family_devices` row keyed by email. It does not create or
  touch `users`, `sessions` or `account_pins`. A parent may use the same address for both, and will usually.
- **Two PINs.** The family PIN is local to each device; By Heart's PIN is account-wide and server-checked with a
  hard lockout. Making them one would mean either the family app needing the network to unlock (breaks offline and
  the time's-up "add 15 minutes"), or keeping a local copy of By Heart's PIN hash, which a rooted device could
  brute-force in seconds and which would then open perek verification. That is the exact thing concept §4.4
  forbids. **The §4.4 decision stands, unchanged.**
- The parent may of course choose the same 4 digits for both. The family app should not suggest it.
- **Deletion stays separate.** "Remove email" in the family app deletes only family rows; By Heart's own in-app
  account deletion deletes only By Heart data. Neither surprises the other.
- **Later** (§8), when the family account arrives, it should be the By Heart `users` row (one email, one account
  across torahlearningtools.com), with family devices attached to it. The PIN separation should be revisited then,
  not before.

---

## 5. v1 flows

All PIN entry uses one native PIN pad. "Online" below means the step needs the server; every other step works
offline. Every flow writes a line to the local parent log (§7.3).

### 5.1 First-run setup
1. Adult check (concept §3.1).
2. Choose a 4-digit PIN, then repeat it. Refuse all-same digits, `1234`, `4321` and `0000`-style sequences on the
   device (as By Heart's client does).
3. **"Add a parent email (recommended)"**, with Skip. Copy: "Get a code by email if you forget the PIN, and an email
   whenever it changes. We use it for nothing else." If chosen, run §5.5 here. If it fails or is skipped, setup
   continues; the parent area offers it later.
4. Pick tools and limits. Done.

No PIN-set notice is sent in setup: the code email of §5.5 already tells the inbox that this device was linked.

### 5.2 Unlock (the Parents button, "add 15 minutes", a tool's own grown-up prompt)

Links out don't use this: they are never opened, so there is no PIN for them (`05-open-mode.md` §5, `06-allowlist.md`).
- Local check of the PIN. Right: open the parent area, reset the wrong-try counter, and **cancel any pending
  recovery code** on the device (forget the recovery request id).
- Wrong: tries 1–4 no delay; then 30 s, 1 min, 5 min, 15 min, then 1 h per try (no permanent lockout: a child must
  never be able to lock the parent out). The counter and the last-wrong time live in secure storage; a clock that
  moved backwards counts as "still waiting" (fail closed, using the monotonic uptime where the platform gives it).
- At 10 wrong in a row, if an email is linked and online: `POST /notices {kind:"pin_guessing"}` (best effort, at
  most one a day). Offline: skipped, not queued.
- The parent area re-locks when left, when the app goes to the background, and after 5 min with no input.

### 5.3 Change PIN (in the parent area)
1. Enter the current PIN again (even though unlocked), then the new one twice.
2. **No email linked:** store it. Done.
3. **Email linked:** online is required. `POST /notices {kind:"pin_changed", tz}`. On 200, store the new PIN. On
   any failure, keep the old PIN and say "We couldn't send the notice email, so the PIN wasn't changed" (By Heart's
   rule: no unannounced change). Offline: "Connect to the internet to change the PIN. We email you whenever it
   changes."

### 5.4 Forgot PIN (on the PIN pad)
- **No email linked, or reset-by-email turned off:** the pad says how to reset: delete and reinstall the app, which
  clears its settings and on-device progress (By Heart progress follows the By Heart account).
- **Email linked and allowed** (online):
  1. "Email a code to y•••@gmail.com?" → `POST /recover/start {tz}`. The code email goes out (§6.5 #2).
  2. Type the 6-digit code (5 tries, 15 min, newest only). `POST /recover/confirm {code, tz}`.
  3. The server sends the reset notice first; if it can't, the confirm fails and the code stays unused.
  4. On 200, the device asks for a new PIN twice and stores it. Settings, limits and the wrong-try counter's history
     are kept; the counter is cleared. The log gets a permanent "PIN reset by email" entry, shown on the parent
     area's front page for 30 days.
  - If the app is killed between steps 1 and 2 (the parent went to read the email), the PIN pad opens Forgot PIN at
    the code step while the request is still good (`recoveryStartedAt` in `family.link`, 15 min).
  - If the app is killed between steps 3 and 4, the confirm response's grant is held in secure storage for 15
    minutes so the PIN choice resumes; after that, start again.

### 5.5 Link an email (setup, or parent area → "Parent email")
1. Parent types the email and, optionally, a device name ("Yossi's tablet"; default the model, e.g. "iPad").
2. `POST /link/start {email, installId, platform, label}` → code email (§6.5 #1).
3. Type the code. `POST /link/confirm {email, installId, code}` → `{deviceId, token}`. The app keeps the token, the
   email and the label in secure storage.
   - Between 2 and 3 the parent leaves the app to read the email, and the system may close it. The address, label
     and expiry are held in secure storage (`family.pendingLink`) until the code is confirmed, refused as expired,
     replaced by "Change the address or send a new code", or past its expiry. While it is held, setup resumes at the
     PIN (no adult check) and then the code; the parent area, once unlocked, opens Parent email at the code.
4. The parent area shows "PIN reset by email: on" with a switch, and "Notices go to y•••@gmail.com".

Change email = §5.6 then §5.5. One email per device in v1.

### 5.6 Remove the email (parent area; needs the PIN again)
- `DELETE /device` (online; the server emails the old address "This email was removed from Torah Learning Tools on
  {label}", best effort) and the row is deleted. The local token and email are wiped either way. Offline: wipe
  locally and show "We'll remove it from our server next time you're online"; the token is kept only as a pending
  delete and sent on the next launch with a connection.
- This is the in-app **data deletion** for 5.1.1(v): it removes everything the server holds for this device.

### 5.7 "Allow PIN reset by email" switch
Local setting, default on, behind the PIN. Off: Forgot PIN behaves as with no email; notices still go out. Turning it
off or on is logged locally, not emailed.

### 5.8 What is emailed, and when

| # | Email | Trigger | Must succeed? |
|---|---|---|---|
| 1 | "{code} is your Torah Learning Tools code": links this address to {label} | `/link/start` | yes (else 502, nothing changes) |
| 2 | "{code} is your code to reset the parent PIN on {label}": "Someone tapped Forgot PIN on {label} at {time}. If it wasn't you, don't share this code; a child may be trying to get into the parent area. Ignore it and nothing changes." | `/recover/start` | yes |
| 3 | "Your parent PIN was reset" on {label} at {time} with the emailed code | `/recover/confirm` | yes, sent **before** the 200 |
| 4 | "Your parent PIN was changed" on {label} at {time} | `/notices pin_changed` | yes, the app commits only on 200 |
| 5 | "Someone is guessing the parent PIN" on {label}: N wrong tries | `/notices pin_guessing` | no, best effort, ≤ 1/day/device |
| 6 | "This email was removed" from {label} | `DELETE /device` | no, best effort |

Not emailed in v1: unlocks, setting changes, "add 15 minutes", the reset-by-email switch. A daily or weekly digest
of setting changes is a later candidate. No email contains a link that changes anything; the only link is to the
torahlearningtools.com help page.

From address: a new var `FAMILY_EMAIL_FROM = "Torah Learning Tools <noreply@mail.torahlearningtools.com>"`, so these
don't arrive as "Mishnah Ba'al Peh".

---

## 6. Server changes (apps/baalpeh Worker)

Everything is additive. The Worker `name`, the D1 name/id and the routes in `wrangler.jsonc` do not change; only a
`vars` entry is added. The app calls `https://byheart.torahlearningtools.com/api/family/v1/…` (a constant in the app;
the server keeps this path for as long as any app version uses it).

### 6.1 Migration `migrations/0009_family_link.sql`

```sql
-- Family app parent email link (docs/family-app/04-parent-auth.md). Additive. No PIN data is stored.
CREATE TABLE family_devices (
  id            TEXT PRIMARY KEY,              -- public id (randomUUID), shown in emails as a short ref
  install_id    TEXT NOT NULL UNIQUE,          -- random per installation, from the app; a re-link replaces the row
  email         TEXT NOT NULL,                 -- normalized like users.email
  token_hash    TEXT NOT NULL UNIQUE,          -- sha256 of the bearer token; the token is never stored
  label         TEXT NOT NULL,                 -- parent-chosen or model name, max 40 chars
  platform      TEXT NOT NULL CHECK (platform IN ('ios', 'android')),
  created_at    INTEGER NOT NULL,
  last_seen_at  INTEGER NOT NULL
);
CREATE INDEX family_devices_email ON family_devices (email);

-- Emailed 6-digit codes for linking and for PIN recovery. The code is never stored.
CREATE TABLE family_codes (
  id           TEXT PRIMARY KEY,
  purpose      TEXT NOT NULL CHECK (purpose IN ('link', 'recover')),
  email        TEXT NOT NULL,
  install_id   TEXT NOT NULL,                  -- the code only works from the installation that asked
  device_id    TEXT,                           -- recover: family_devices.id
  code_hash    TEXT NOT NULL,                  -- HMAC(AUTH_SECRET, "fam:"+id+":"+code)
  created_at   INTEGER NOT NULL,
  expires_at   INTEGER NOT NULL,               -- created_at + 15 min
  attempts     INTEGER NOT NULL DEFAULT 0,
  consumed_at  INTEGER,                        -- used, superseded, too many tries, or send failed
  -- link: the label and platform sent to /link/start, stored on the device row by /link/confirm (its body has neither)
  label        TEXT,
  platform     TEXT CHECK (platform IS NULL OR platform IN ('ios', 'android'))
);
CREATE INDEX family_codes_install_purpose ON family_codes (install_id, purpose, created_at);
CREATE INDEX family_codes_expires ON family_codes (expires_at);
```

Cron (`worker/cron.ts`) adds:
- `DELETE FROM family_codes WHERE expires_at < now - 1 day`;
- `DELETE FROM family_devices WHERE last_seen_at < now - 400 days` (a device not heard from in over a year; stated
  in the privacy policy).

### 6.2 Routes (`worker/routes/family.ts`, mounted at `/api/family/v1`)

JSON only, no cookies read or set. Authenticated routes take `Authorization: Bearer <token>` and find the device by
`token_hash`; a missing or unknown token is 401 `unauthorized` (the app then treats the email as unlinked and says so).
Each authenticated call updates `last_seen_at` (at most once a day).

| Route | Auth | Behaviour |
|---|---|---|
| `POST /link/start {email, installId, platform, label}` | none | Validate (email as `validateAuthRequest` does; `installId` UUID; label ≤ 40 chars, stripped of control chars). Limits. Supersede live `link` codes for this `installId`; insert (with `label` and `platform`, which `/link/confirm` copies to the device row); send email #1. 200 `{ok, sentTo: maskEmail, expiresInSec}`. Send failure: mark consumed, 502 `email_failed`. |
| `POST /link/confirm {email, installId, code}` | none | Newest live `link` code for `(installId, email)`; 5 attempts as in `verify-code`. On success, consume it and upsert `family_devices` by `install_id` (new token, new id). 200 `{deviceId, token, email}`. |
| `POST /recover/start {tz?}` | bearer | Limits. Supersede live `recover` codes of the device; insert (`email` = the device's); send #2. 200 `{ok, sentTo, expiresInSec}`. |
| `POST /recover/confirm {code, tz?}` | bearer | Newest live `recover` code of the device, 5 attempts. On a right code: **send #3 first**; on failure 502 `email_failed`, code not consumed. Then consume. 200 `{ok: true}`. |
| `POST /notices {kind, tz?, detail?}` | bearer | `kind` ∈ `pin_changed`, `pin_guessing` (`detail.wrongTries` for the latter). `pin_changed` sends #4 and returns 502 on failure; `pin_guessing` sends #5 via `waitUntil`, 200 regardless, at most one per device per day. |
| `GET /device` | bearer | `{deviceId, sentTo, label, linkedAt}`. Lets the app check on launch that the link still exists. |
| `DELETE /device` | bearer | Send #6 best effort, delete the row and its codes. 204. |

`originCheck` change (`worker/lib/origin.ts`): if the path starts with `/api/family/`, skip the Origin /
`Sec-Fetch-Site` test (these routes have no cookies, so CSRF does not apply) and keep the size and JSON checks.
A test asserts that no family route reads a cookie.

`tz` is validated with `Intl.DateTimeFormat` as in By Heart; missing or invalid means UTC, labelled "UTC". The app
has no IANA zone name without a plugin, so it sends the device's current UTC offset when it is a whole number of
hours, as `Etc/GMT±N` (POSIX sign, inverted: `Etc/GMT-2` is UTC+2), `UTC` for a zero offset, and no `tz` for a
half-hour offset (India, parts of Australia) or anything outside −12…+14. Emails show `Etc/GMT±N` as "UTC±N"
(`zoneLabel` in `worker/email/layout.ts`); a DST change between the request and the email is not reflected.

### 6.3 Shared contract
Add the request/response types to `apps/baalpeh/shared/api.ts` under a new `FAMILY` section (additive; `shared/api.ts`
is marked FIXED, so this needs the owner's sign-off like every earlier addition). The Dart client mirrors them by hand.

### 6.4 Rate limits (`limit()`, subjects HMAC'd as today)

| Bucket | Subject | Max / window |
|---|---|---|
| `fam-link-ip` | IP | 10 / 1 h |
| `fam-link-email` / `fam-link-email-day` | email | 3 / 1 h, 6 / 24 h |
| `fam-link-install` | installId | 5 / 1 h |
| `fam-code-ip` | IP | 20 / 15 min (both confirms) |
| per code | code row | 5 wrong tries, then consumed |
| `fam-recover` / `fam-recover-day` | device id | 3 / 1 h, 6 / 24 h |
| `fam-notice` | device id | 20 / 24 h (`pin_guessing` also ≤ 1/day) |

If link-code abuse appears despite these, add App Attest / Play Integrity on `/link/start` (later), not Turnstile.

### 6.5 Emails (`worker/email/family*.ts`)
Same card layout as `loginEmail.ts`, HTML and text versions, `escapeHtml` on the label. Texts as in §5.8. Every email
names the device label, the masked address it was sent to, and the time in the parent's `tz`. Code emails say
"Only the newest code works. It expires in 15 minutes."

### 6.6 Tests (worker)
Link happy path; wrong code ×5 consumes; supersede; code bound to `installId` (another install can't use it);
recover confirm refuses and keeps the code when the notice can't be sent; `pin_changed` 502 on send failure;
bearer required; deleted device → 401; originCheck skips only `/api/family/`; family routes never set a cookie;
cron deletes; rate limits.

### 6.7 v1 vs. later (server)

| v1 | Later |
|---|---|
| Migration 0009, `family.ts`, 6 emails, originCheck exemption, cron, `FAMILY_EMAIL_FROM` | Family account on `users` (one email across the site), settings sync and remote changes from the parent's phone |
| | App Attest / Play Integrity on `/link/start` |
| | A web page to see and remove linked devices (for a lost device) |
| | Digest email of setting changes |
| | Optional recovery cool-down (`RECOVERY_DELAY_SEC`) |

---

## 7. Device side

### 7.1 Storage
- **Secure storage** (`flutter_secure_storage`: iOS Keychain, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`;
  Android EncryptedSharedPreferences / Keystore):
  - `pin.v1` = `{alg:"pbkdf2-sha256", iterations: 50000, salt: 16 bytes, hash: 32 bytes, setAt}`. The input is
    `"family-pin:" + installId + ":" + pin`.
  - `pin.throttle` = `{wrongInARow, lastWrongAt, lastWrongUptimeMs, lastGuessNoticeAt}`.
  - `family.link` = `{deviceId, token, email, label, recoveryAllowed}`; `family.pendingUnlink` (token only).
  - `family.recoveryGrant` = `{grantedAt}` (15 min, §5.4).
  - `family.pendingLink` = `{email, label, sentTo, startedAt, expiresAt}` (until the link code expires, §5.5).
- **Not in secure storage:** the local parent log and settings (the app's normal store).
- **iOS Keychain survives uninstall.** On launch, if a "this install has run" flag in the app's normal storage
  (which an uninstall does clear) is missing, wipe every secure-storage key before anything else. Without this,
  "reinstall resets the PIN" is false on iOS.
- **Android backup:** exclude secure storage and the settings store from Auto Backup / device transfer
  (`dataExtractionRules`), so a restore never brings back an old PIN hash or token.
- `installId`: a random UUID made on first launch, stored with the PIN, wiped with it.

### 7.2 Hashing
PBKDF2-HMAC-SHA256 via pure-Dart `package:cryptography` in `Isolate.run` (no `cryptography_flutter`: see 02 §4),
**50 000 iterations**, constant-time compare. 120 000 measured 480 ms on one desktop x86 core (AOT), so on a
mid-range phone (assumed 2–2.5× slower) it would be over the 500 ms budget; 50 000 measured about 200 ms on that
core, so roughly 400–500 ms on a phone (`defaultPinIterations` in `lib/auth/pin_hash.dart`; to be confirmed on a real
device). The iteration count is stored per hash, so a different count rehashes on the next right PIN.

### 7.3 Local parent log
Append-only, last 200 entries, shown in the parent area: PIN set/changed/reset by email, email linked/removed,
reset-by-email switched, wrong PIN streaks (count, time), and every settings change (tool on/off, limit changed,
time added). No UI deletes entries. Shown on the front page for 30 days: any "PIN reset by email" entry.

### 7.4 The Dart interface

The rest of the app codes against `ParentAuth`. Build `LocalParentAuth` now with `FamilyApi` stubbed
(`OfflineFamilyApi` that throws `ParentAuthError.unavailable`), and plug in `HttpFamilyApi` when §6 ships.
`emailFeaturesEnabled` lets a platform ship with the email part hidden (§9).

```dart
/// Outcome of a PIN check.
sealed class PinCheck {}
class PinOk extends PinCheck {}
class PinWrong extends PinCheck { final int wrongInARow; final Duration? waitBeforeNext; }
class PinThrottled extends PinCheck { final Duration retryAfter; }

/// Errors from the email/server part.
sealed class ParentAuthError implements Exception {}
class Unavailable extends ParentAuthError {}            // offline, server down, or email features off
class EmailNotSent extends ParentAuthError {}           // 502 email_failed: nothing was changed
class InvalidCode extends ParentAuthError { final int? attemptsLeft; }
class CodeExpired extends ParentAuthError {}            // expired, superseded or too many tries: ask again
class RateLimited extends ParentAuthError { final Duration? retryAfter; }
class NotLinked extends ParentAuthError {}              // no email, or the server no longer knows this device
class RecoveryNotAllowed extends ParentAuthError {}     // switch off, or no email

class LinkedEmail { final String masked; final String label; final bool recoveryAllowed; }
class CodeSent { final String sentTo; final Duration expiresIn; }
class RecoveryGrant { final DateTime grantedAt; }       // opaque to callers; valid 15 min

abstract class ParentAuth {
  /// Local PIN. All of these work offline.
  Future<bool> isPinSet();
  Future<PinCheck> verifyPin(String pin);               // also cancels a pending recovery on PinOk
  Future<void> setInitialPin(String pin);               // only when !isPinSet(); throws StateError otherwise
  /// Re-checks currentPin; when an email is linked, sends the notice first (needs a connection).
  /// Throws EmailNotSent / Unavailable and leaves the old PIN in place.
  Future<void> changePin({required String currentPin, required String newPin});
  bool isWeakPin(String pin);

  /// Email link.
  bool get emailFeaturesEnabled;
  Future<LinkedEmail?> linkedEmail();                   // local; cheap
  Future<void> refreshLink();                           // GET /device; on 401 clears the link (NotLinked)
  Future<CodeSent> startEmailVerification(String email, {String? deviceLabel});
  Future<LinkedEmail> confirmEmailCode(String code);
  Future<void> unlinkEmail({required String currentPin}); // works offline (pending server delete)
  Future<void> setRecoveryAllowed(bool allowed, {required String currentPin});

  /// Forgot PIN.
  Future<bool> canRecoverByEmail();                     // linked && recoveryAllowed && emailFeaturesEnabled
  Future<CodeSent> startRecovery();
  Future<RecoveryGrant> confirmRecoveryCode(String code);
  Future<RecoveryGrant?> pendingRecoveryGrant();        // resume after the app was killed
  Future<void> setPinWithGrant(RecoveryGrant grant, String newPin);

  /// Wrong-guess notices are sent by the implementation itself from verifyPin.
  Stream<ParentAuthEvent> get events;                   // for the local log
}

/// Server half, mirrored from apps/baalpeh/shared/api.ts (FAMILY section).
abstract class FamilyApi {
  Future<CodeSent> linkStart({required String email, required String installId,
      required String platform, required String label});
  Future<({String deviceId, String token})> linkConfirm({required String email,
      required String installId, required String code});
  Future<CodeSent> recoverStart(String token, {String? tz});
  Future<void> recoverConfirm(String token, String code, {String? tz});
  Future<void> notice(String token, String kind, {String? tz, Map<String, Object?>? detail});
  Future<({String sentTo, String label, DateTime linkedAt})> device(String token);
  Future<void> deleteDevice(String token);
}
```

The parent-area session (unlocked / re-lock on background, 5 min idle) is a separate small `ParentSession`
controller that calls `verifyPin`; `ParentAuth` holds no "unlocked" state, so a sensitive action always re-asks
for `currentPin` explicitly.

---

## 8. Later: the family account

When settings sync or remote control from the parent's phone is wanted, the family account becomes the By Heart
`users` row: sign in with the same emailed code (`scope` would need a rebuild of `login_requests` or a new table),
attach `family_devices.user_id`, and store per-device settings server-side. Then revisit: an account-wide family
PIN checked by the server (with By Heart's lockout model) versus keeping it per device, and whether By Heart's
parent sign-in inside the app can be pre-filled. None of this is needed for v1, and nothing in v1 blocks it.

---

## 9. Store and privacy notes

- **Apple 4.8 (Login Services)** applies only to third-party/social login used for the primary account, and is
  waived when an app "exclusively uses your company's own account setup and sign-in systems". An emailed code to our
  own backend is not third-party login. **Does not apply** (guideline text checked 2026-12-03).
- **5.1.1(v)**: the app works without a login (the email is optional), and removing the email in-app deletes the
  server data (§5.6). That covers the account-deletion rule even if a reviewer calls the link an account.
- **1.3 / 5.1.4**: the email is the **parent's**, typed in the parent area behind the PIN, optional, used only for
  the parent's own PIN. 5.1.4(a) says kids apps "may ask for … parental contact information only for the purpose of
  complying with these statutes"; a strict reviewer could read our use as outside that. Mitigations: optional,
  behind the gate, explained in review notes; and `emailFeaturesEnabled` is a compile-time flag per
  platform, so iOS can ship with email linking hidden (back to the concept's reinstall rule) if review objects,
  without touching Android. No PII about the child is sent anywhere. Resend is a processor sending to the parent, as
  for By Heart today; the device label is parent-chosen and goes in the email body only.
- **Privacy policy**: add "parent email (optional) for PIN recovery and notices; device name; kept until removed or
  a year without contact". App Privacy label: Contact Info → Email Address, linked to the user, App Functionality,
  not tracking. Play Data safety: the same, plus "can be deleted in the app".
- **Offline**: unlock, setup without email, change PIN without email, and reinstall-reset all work offline.

---

## 10. Changes this implies for the other docs (for the orchestrator; not edited here)

**01-concept.md**
1. §1 "It is not: A new account system": add "An optional parent email can be linked to a device for PIN recovery and
   change notices; it is not an account and nothing is signed in to (see 04-parent-auth.md)." The "no server of its
   own" sentence stays true (it uses By Heart's Worker) but should say so.
2. §3.1: setup gains an optional "Add a parent email" step; "Forgot PIN (v1)" becomes: emailed code if an email is
   linked and reset-by-email is on, otherwise reinstall. Wrong guesses: growing delay, no lockout, and an email after
   10 in a row when linked. "Email recovery arrives with accounts (later)" is removed.
3. §3.1 or §3.5: the parent area keeps an append-only change log (PIN events and setting changes).
4. §4.4: add one line: the family email link is a separate record from By Heart's account even for the same address;
   the native PIN still never unlocks By Heart's parent mode (reaffirmed).
5. §7 Kids category: the shell collects one optional parent email behind the gate; removal in-app deletes it; note the
   5.1.4(a) review risk and the per-platform switch.
6. §8 v1 list: add "optional parent email: PIN recovery by code and change notices". Later list: "family account"
   loses "PIN recovery by email" (now v1) and keeps sync/remote changes.
7. §8 open question 5 is answered by this doc; replace it with: "Reset-by-email on by default (recommended) or off by
   default?" and "Recovery cool-down: none (recommended) or N hours?".

**03-plan.md**
1. A server task in `apps/baalpeh`: migration `0009_family_link.sql`, `worker/routes/family.ts`, six `worker/email/family*.ts`
   templates, `originCheck` exemption for `/api/family/`, cron deletes, `FAMILY_EMAIL_FROM` var, `shared/api.ts` FAMILY
   types (owner sign-off), worker tests (§6.6). Deployed by the existing baalpeh workflow; no wrangler name/D1/route change.
2. App tasks, in order: (a) `ParentAuth` + `LocalParentAuth` with secure storage, PBKDF2, throttle, iOS
   fresh-install Keychain wipe, Android backup exclusion, with `OfflineFamilyApi`; (b) PIN pad, setup, unlock, change
   PIN, local log; (c) `HttpFamilyApi` and the link / forgot / remove-email screens, behind `emailFeaturesEnabled`.
   (a) and (b) do not wait for the server.
3. Dependencies: (c) needs the server task deployed; the server task needs the owner's sign-off on `shared/api.ts`.
4. Store tasks: privacy policy text, App Privacy / Data safety answers, review notes (demo PIN, how email linking works,
   that it is optional).
5. Test plan items: reinstall on iOS really clears the PIN; Android restore does not bring the PIN back; clock set back
   during a wrong-PIN wait stays locked; recovery with the app killed between confirm and new PIN.
