# Brief: finish the Play Console setup for "Torah Learning Tools"

You are helping the owner finish setting up an Android app in Google Play Console in their browser. Work only in
Play Console, only on this app. Fill in forms and save them. **Ask the owner before anything that publishes**:
rolling out a release, sending changes for review, or promoting to closed testing or production. Don't change
anything on any other app in the account, account settings, users, or payments. If a form asks something this brief
doesn't answer, stop and ask the owner. Don't guess.

- App: **Torah Learning Tools**, package `com.torahlearningtools.family`
- Console: https://play.google.com/console/u/0/developers/6985506555347129704/ → pick "Torah Learning Tools"
- Already done through the API (don't redo it): the release bundle (version code 1, 1.0.0) is a **draft on Internal
  testing**; the store listing text, the app icon, the feature graphic, 7 phone screenshots, and 2 each for 7" and 10"
  tablets; the contact email and website.

## What the app is (for answering forms)

A parental-control launcher for children's Torah-learning tools: By Heart (learn Mishnah by heart), Cheder
Flashcards, Kids' Stories, Bedtime Stories, and optional parent-enabled tools (Story Library, three Chassidus shiurim
audio archives). All tools are the developer's own websites under torahlearningtools.com, shown in the app. A parent
PIN protects a parent area with per-tool daily time limits. No ads, no analytics, no third-party SDKs, no purchases,
no account required. The only personal data the app itself handles is an optional parent email for PIN recovery.

## 1. Dashboard → "Set up your app" (App content)

Go through every task Play lists there. Answers:

| Task | Answer |
| --- | --- |
| **Privacy policy** | `https://torahlearningtools.com/privacy` |
| **App access** | "All or some functionality is restricted"? Choose **All functionality is available without special access**. If Play still offers an instructions field, paste the **App access instructions** below. |
| **Ads** | **No**, the app doesn't contain ads |
| **Content rating** | Email `admin@torahlearningtools.com`. Category: **Reference, News, or Educational** (or the closest educational category). Answer **No** to everything: violence, fear, sexuality, language, controlled substances, crude humor, gambling, user interaction or content sharing, sharing location, digital purchases, unrestricted internet (each tool stays on its own site, and links out need the parent PIN). Expect Everyone / PEGI 3. Submit the questionnaire. |
| **Target audience and content** | Ages **6–8** and **9–12**. Unintentional appeal: not applicable (it's for children). Store presence: yes, it's designed for children. This puts the app under the **Families policy**. Confirm it meets the policy: no ads, no SDKs, no advertising ID, no location, child-appropriate content. |
| **News app** | No |
| **COVID-19 / health apps** | Not a health app (No) |
| **Financial features** | None / No |
| **Government app** | No |
| **Data safety** | See section 2 |
| **Advertising ID** | The app does **not** use the advertising ID |
| **Foreground service permissions** | See section 3 |
| **Photo/video, other sensitive permissions** | Not requested. If asked, say none. |

### App access instructions (paste if asked)

> No login is needed. On first launch: answer the adult check (a multiplication question), choose a PIN (e.g. 7391;
> simple PINs like 1234 are refused) and enter it twice, tap Skip on "Add a parent email", choose tools and tap Done.
> The Parents button on Home opens the parent area with that PIN, where you can turn tools on or off and set daily
> time limits (minimum 10 minutes). By Heart works without an account ("Continue as guest"). Support:
> admin@torahlearningtools.com.

## 2. Data safety

- Does the app collect or share any required user data types? **Yes**
- Is all user data encrypted in transit? **Yes**
- Do you provide a way for users to request that their data is deleted? **Yes**. URL:
  `https://torahlearningtools.com/delete-account`. The parent email can also be removed in the app.
- Committed to the Play Families policy: **Yes**
- Shared with third parties: **No** for every type (the service providers, Cloudflare and Resend, don't count as
  sharing)

Collected data types (all **collected, not shared, optional, not processed ephemerally**):

| Category → type | Purposes |
| --- | --- |
| Personal info → **Email address** | App functionality; Account management |
| Personal info → **Name** | App functionality (a child's nickname a parent may type in By Heart) |
| App activity → **App interactions** | App functionality (By Heart learning progress when signed in) |
| Device or other IDs → **Device or other IDs** | App functionality; Fraud prevention, security, and compliance |

Everything else: **not collected** (location, financial, health, messages, photos, audio, files, calendar, contacts,
web browsing, search history, installed apps, crash logs, diagnostics, other).

Review the preview and **save** the form. Play may ask the owner to submit it later with a release, which is fine.

## 3. Foreground service declaration

The app declares `FOREGROUND_SERVICE_MEDIA_PLAYBACK`. Choose the **Media playback** type. Description:

> Plays recorded Torah classes (shiurim) in the Chassidus shiurim tools while the screen is off or the user switches
> apps. The user starts and stops playback, and media controls show in the notification.

Play requires a **video link** showing this (a short screen recording: open the shiurim archive, play a shiur,
turn the screen off, and the audio keeps playing). **Ask the owner for the link.** Don't make one up. If they don't
have one yet, save everything else and list this as open.

## 4. Store settings and listing

- **Store settings** (Grow users → Store presence → Store settings): App category **Education**. Tags: pick up to 5
  relevant ones (e.g. Education, Language learning, Kids). Contact: email `admin@torahlearningtools.com`, website
  `https://torahlearningtools.com` (should already be set; check it).
- **Main store listing**: should already have the title, descriptions, icon, feature graphic and screenshots. Just
  check that nothing is flagged as missing. Don't replace the text or images.

## 5. Internal testing (ask before rolling out)

Test and release → Testing → **Internal testing**:
1. **Testers** tab: create an email list (e.g. "Family") with the emails the owner gives you, and save. Copy the
   opt-in link for the owner.
2. **Releases**: there is a draft release **1.0.0 (version code 1)**. Play App Signing should be on (Google-managed
   key); accept it if asked. **Ask the owner**, then **Review release → Start rollout to Internal testing**.
   Report any errors or warnings from the review page word for word.

## 6. Don't do these

- Don't create closed, open or production releases, and don't send the app for review, unless the owner asks.
  (If the developer account is a personal one opened after Nov 2023, production needs a closed test with 12+
  testers for 14 days first. Tell the owner if the Console says so.)
- Don't upload builds. New builds come from GitHub Actions.
- Don't change the package name, app signing, pricing (the app is free), or users and permissions.

## Report back

A short list: each task above with done / blocked (and why), anything Play flagged, the internal-testing opt-in
link, and what's still open (e.g. the foreground-service video).
