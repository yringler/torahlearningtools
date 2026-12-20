# Family app: store forms and what to answer

Answers for App Store Connect and Play Console, matching what the app and the web tools actually do
(docs/family-app/02-technical.md §6, 04-parent-auth.md §9). If the app or a tool starts collecting something new,
update `apps/home/public/privacy.html`, this file, and both stores' forms together.

Text to paste lives in `apps/family/metadata/`: store listing text (`android/en-US/`, `ios/en-US/`) and the review
notes (`ios/review_notes.txt`, also used for Play's App access instructions).

Two owner decisions recorded here: **Turnstile is not used in the app** (approved), and the app is listed **in the
Kids category, ages 6–8** on iOS and under the **Families policy** on Play (the plan's recommendation, 01 §8 Q1).

The app opens in **open mode** by default (no PIN, no time limits, all tools on). **Parental controls** are an optional
mode the parent turns on (PIN, tool choice, time limits). Links out are never opened, in either mode: a link to another
site is shown with its address to copy, with no gate, because the app never leaves. See `docs/family-app/05-open-mode.md`
and `docs/family-app/06-allowlist.md`.

## What the app sends anywhere

| Data | Who sends it | Where | Why |
| --- | --- | --- | --- |
| Parent email, device name, platform, a random install id, link time and last contact | the app, only if the parent links an email | our server (byheart.torahlearningtools.com, Cloudflare); emails go through Resend | PIN reset codes and PIN notices |
| A HEAD request for the time | the app | torahlearningtools.com | check the device clock; no data about the user |
| Parent email, child nicknames, learning progress, session user agent, hashed IP | By Heart (web content), only when a parent signs in | our server | By Heart accounts, as on the web and the existing Android app |
| Nothing | Flashcards, story sites | | progress stays in the WebView's local storage |

Not sent: the PIN (a hash stays on the device), settings, time limits, usage minutes, the change log, anything about
the child from the shell. No ads, analytics, tracking, third-party SDKs or third-party scripts. **No Cloudflare
Turnstile in the app** (By Heart's sign-in in the app is behind the PIN instead).

## Apple: App Store Connect

### App Privacy ("nutrition label")

Data used to track you: **No** for every type. Third-party advertising, developer's advertising, analytics: none.

| Data type | Collected | Linked to user | Tracking | Purposes | Source |
| --- | --- | --- | --- | --- | --- |
| Contact Info → **Email Address** | Yes | Yes | No | App Functionality | the optional parent email (app); By Heart accounts (web content) |
| Contact Info → **Name** | Yes | Yes | No | App Functionality | By Heart: the child's name or nickname a parent types (optional) |
| Usage Data → **Product Interaction** | Yes | Yes | No | App Functionality | By Heart: learning progress when signed in |
| Identifiers → **Device ID** | Yes | Yes | No | App Functionality | the app's random install id (with the parent email); By Heart's session user agent and hashed IP for abuse prevention, which Apple counts under App Functionality |
| Everything else (location, health, financial, contacts, photos, audio, browsing/search history, purchases, diagnostics, other) | No | | | | |

The device name a parent types for the email link goes only into the PIN emails sent to that parent; it is covered
by the Email Address row's purpose. If App Review asks, declare it as **Other Data → Other Data Types**, linked, App
Functionality.

### Kids, age rating, category

- Primary category **Education**. Under App Information, choose **Made for Kids → Ages 6–8** (this lists the
  app in the Kids category). The Kids choice cannot be undone in practice; every update is reviewed under
  guidelines 1.3 and 5.1.4.
- Age rating questionnaire: **None** for every content item (violence, horror, mature themes, profanity, gambling,
  contests, medical, alcohol/tobacco/drugs, sexual content, nudity). User-generated content: **No**. Messaging or
  chat: **No**. Advertising: **No**. Unrestricted web access: **No** (each tool stays on its own host, with the owner's
  own sites; any other link is shown to copy and is never opened, so no parental gate is needed). Parental controls: **Yes**. Age assurance: **No**. Expected rating: **4+**.
- Content rights: all content is ours (no third-party content).
- Export compliance: uses only standard HTTPS (exempt). `ios/Runner/Info.plist` sets
  `ITSAppUsesNonExemptEncryption = NO`, so TestFlight doesn't ask per build.
- Sign-in required: **No**. Provide the review notes from `apps/family/metadata/ios/review_notes.txt`.
- Privacy policy URL: `https://torahlearningtools.com/privacy`.
- Account deletion (5.1.1(v)): the parent email is removed in the app (Parent email → Remove, which deletes the
  server record); By Heart accounts are deleted in By Heart's parent area, and at
  `https://torahlearningtools.com/delete-account`.
- Guideline 4.8 (Login Services) does not apply: no third-party or social login.

### Screenshots

Lead with the native parts (guideline 4.2): the Home screen, the parent area with per-tool limits, the time bar and
the time's-up screen (parental-controls mode), then the tools. Show the open-mode Home too, since that is the default.
iPhone 6.9" and iPad 13" sizes are required.

## Google Play: Play Console

### App content

| Form | Answer |
| --- | --- |
| Privacy policy | `https://torahlearningtools.com/privacy` |
| Ads | No |
| App access | All functionality is available without special access. Add the review notes text as instructions anyway (the first-launch choice, PIN setup for parental-controls mode, the optional email, By Heart guest mode). |
| Target audience and content | Ages **6–8** (and 9–12 if you like; 02 §6). This puts the app under the **Families policy**, which it meets: no ads, no SDKs, no AAID or device identifiers sent, no location, content suitable for children. |
| Teacher Approved | Optional; can be requested once the app is live. |
| Content rating (IARC) | Category "Reference, News, or Educational". No to violence, sexuality, language, controlled substances, gambling, user interaction/sharing, location sharing, purchases. Expected: Everyone / PEGI 3. |
| News app, government, financial, health | No |
| Category | Education; contact email `admin@torahlearningtools.com`; website `https://torahlearningtools.com` |
| Foreground service permissions | **Media playback** (`FOREGROUND_SERVICE_MEDIA_PLAYBACK`, from audio_service): "Plays recorded audio while the screen is off or the user switches apps: stories (Kids' Stories, Bedtime Stories, Story Library) and shiurim (Chassidus Shiurim Archive, Explore the Shiurim, Shiurim Collections). The user starts and stops playback, with media controls in the notification." Play asks for a short video (a YouTube or Drive link) showing playback continuing with the screen off, in a story and in a shiur. |

### Data safety

- Collects or shares user data: **Yes**. Shared with third parties: **No** (Cloudflare and Resend are service
  providers, which Play doesn't count as sharing). Encrypted in transit: **Yes**. Users can request deletion:
  **Yes**. Committed to the Families policy: **Yes**.

| Data type | Collected | Optional? | Purposes | Notes |
| --- | --- | --- | --- | --- |
| Personal info → **Email address** | Yes | Optional | App functionality, Account management | parent email for PIN recovery and notices (**can be deleted in the app**: Parent email → Remove); By Heart accounts |
| Personal info → **Name** | Yes | Optional | App functionality | By Heart child nickname |
| App activity → **App interactions** | Yes | Optional | App functionality | By Heart learning progress when signed in |
| Device or other IDs | Yes | Optional | App functionality; Fraud prevention, security, and compliance | the random install id sent with the parent email; By Heart's session user agent and hashed IP |
| Everything else | No | | | settings, limits, usage minutes and the PIN hash stay on the device |

Data deletion: in-app for the parent email; `https://torahlearningtools.com/delete-account` for By Heart accounts.
Not "processed ephemerally". Ephemeral items (the hashed IP for rate limits) are deleted within about a day.

## Before each submission

- The device checklist (`device-checklist.md`) passed on the build being submitted.
- The story sites' audio and assets load only from our hosts (02 §5.2); otherwise update this file and the privacy
  policy.
- If App Review objects to the parent email under 5.1.4(a): rebuild iOS with `email_ios` unticked (the workflow
  input) and reply that email linking is removed from the iOS build. Keep "Email Address" in the iOS App Privacy
  answers, since By Heart's account sign-in still collects one; drop the app's install id from the Device ID row's
  note.
