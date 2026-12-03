# Family app: one-time release setup (Google Play and Apple)

The family app (`com.torahlearningtools.family`, shown as "Torah Learning Tools") is released by
`.github/workflows/family.yml`. Pull requests and pushes only test. Store builds are **manual only**: GitHub →
**Actions → "family: test, and build for Google Play and TestFlight" → Run workflow**, on `main`.

The package name and bundle id are **permanent** once the app is in a store. Never change them.

## What the owner has to create

| Where | What | Status |
| --- | --- | --- |
| Play Console | A new app, "Torah Learning Tools", package `com.torahlearningtools.family` | to do |
| Play Console | Give the existing service account access to the new app | to do |
| Apple Developer Program | Membership (organization or individual) for the publisher name you want in the store | to do if not already a member |
| Apple Developer → Identifiers | App ID `com.torahlearningtools.family`, no extra capabilities | to do |
| Apple Developer → Certificates | An **Apple Distribution** certificate, exported as `.p12` | to do |
| Apple Developer → Profiles | An **App Store** provisioning profile for that App ID and certificate | to do |
| App Store Connect | The app record, and a **Team** API key with the App Manager role | to do |
| GitHub → Environments → `production` | The secrets below | to do |

### GitHub secrets (environment `production`)

Android reuses the secrets of the two existing Android apps (`docs/android-play-setup.md` §3). There is one upload
key per developer account, and Play App Signing holds each app's signing key, so nothing new is needed.

| Secret | Used by | Value |
| --- | --- | --- |
| `ANDROID_UPLOAD_KEYSTORE_BASE64` | android | already set (`upload.jks`, base64, one line) |
| `ANDROID_UPLOAD_KEYSTORE_PASSWORD` | android | already set |
| `PLAY_SERVICE_ACCOUNT_JSON` | android | already set; give it access to the new app (step A2) |
| `APPLE_TEAM_ID` | ios | The 10-character Team ID (developer.apple.com → Account → Membership details) |
| `IOS_DIST_CERT_P12_BASE64` | ios | The Apple Distribution certificate and its private key, exported as `.p12`, base64 on one line |
| `IOS_DIST_CERT_PASSWORD` | ios | The password you chose when exporting the `.p12` |
| `IOS_PROFILE_BASE64` | ios | The App Store `.mobileprovision` for `com.torahlearningtools.family`, base64 on one line |
| `ASC_KEY_ID` | ios (upload) | The API key's Key ID |
| `ASC_ISSUER_ID` | ios (upload) | The Issuer ID shown above the keys list |
| `ASC_KEY_P8_BASE64` | ios (upload) | The downloaded `AuthKey_<KEY_ID>.p8`, base64 on one line |

On macOS, base64 a file onto one line with `base64 -i file -o file.b64`; on Linux, `base64 -w0 file > file.b64`.

The workflow checks for missing secrets before it builds and names any that are missing.

## A. Google Play

1. **Create the app.** Play Console → **Create app**: name "Torah Learning Tools", app, free. Package names are set
   by the first upload, which must be `com.torahlearningtools.family`.
2. **Service account access.** Play Console → **Users and permissions** → the existing
   `…@….iam.gserviceaccount.com` user → **App permissions** → add the new app with **Release apps to testing
   tracks** (and **Release to production…** for public releases).
3. **First build.** Run the workflow with platform `android`, track `internal`, status **`draft`** (the default),
   upload ticked. Until the app's first release is published in the console, Play accepts only drafts. Then in
   Play Console → **Test and release → Testing → Internal testing**, accept **Play App Signing** if asked and
   **Roll out** the draft. From then on use status `completed`.
   - If the API refuses the very first upload, untick **upload**, download the `.aab` artifact, and upload it by hand
     in Internal testing (`docs/android-play-setup.md` §4).
4. **App content forms**: the answers are in `store-answers.md` (target audience 6–8 with the Families policy, Data
   safety, content rating, app access).
5. **Store listing**: text in `apps/family/metadata/android/en-US/`. Push it with `gplay` as in
   `docs/android-play-setup.md` ("Updating the store listing"), with `--dir apps/family/metadata/android --package
   com.torahlearningtools.family`. Screenshots should show the native parts first (Home, the parent area, a time
   limit, the time's-up screen); see `store-answers.md`.

versionCode is the workflow run number; versionName is `version` in `pubspec.yaml`. Bump `version` (and
`appVersion` in `lib/config.dart`, which mirrors it) before a release that users should see as new.

## B. Apple

1. **App ID.** developer.apple.com → Certificates, Identifiers & Profiles → **Identifiers → +** → App IDs → App:
   description "Torah Learning Tools", explicit bundle ID `com.torahlearningtools.family`. Tick no capabilities.
   App-Bound Domains is an Info.plist key, not an entitlement.
2. **Distribution certificate.** On a Mac: Keychain Access → Certificate Assistant → **Request a Certificate From a
   Certificate Authority** (saved to disk). Then **Certificates → +** → **Apple Distribution**, upload the request,
   download the `.cer` and double-click it. In Keychain Access → My Certificates, right-click "Apple Distribution:
   …" → **Export** as `.p12` with a password. That file and password are `IOS_DIST_CERT_P12_BASE64` and
   `IOS_DIST_CERT_PASSWORD`. Keep the `.p12` in a password manager. The certificate lasts a year; renew it, the
   profile and both secrets before it expires.
3. **Provisioning profile.** **Profiles → +** → Distribution → **App Store Connect** → the App ID → the certificate
   → name it, e.g. "TLT Family App Store" → download. That file is `IOS_PROFILE_BASE64`. The workflow reads the
   profile's name from the file, and checks it is for `<TEAM_ID>.com.torahlearningtools.family`.
4. **App Store Connect app record.** appstoreconnect.apple.com → **Apps → + → New App**: iOS, name "Torah Learning
   Tools" (it must be unique in the store; if taken, add a subtitle-like suffix), primary language English (U.S.),
   bundle ID `com.torahlearningtools.family`, SKU e.g. `tlt-family`, full access.
5. **API key.** App Store Connect → **Users and Access → Integrations → App Store Connect API → Team Keys → +**,
   role **App Manager**. Note the Key ID and Issuer ID and download the `.p8` (only once). These are `ASC_KEY_ID`,
   `ASC_ISSUER_ID` and `ASC_KEY_P8_BASE64`.
6. **First build.** Run the workflow with platform `ios`, upload ticked. It builds on the `macos-26` runner (Xcode
   26, required for uploads since 2026-04-28) and sends the `.ipa` to TestFlight. Processing takes 10–30 minutes;
   then answer the export-compliance question (the app uses only standard HTTPS: "None of the algorithms
   mentioned above", or set it once in App Store Connect).
   - **Compile check without an Apple account:** run with platform `ios` and **upload unticked** from any branch.
     Without the signing secrets the job builds an unsigned app (`flutter build ios --no-codesign`), which compiles
     the Swift plugin. With the secrets it builds a signed `.ipa` and keeps it as an artifact.
7. **App information and review.** Category **Education**, then the **Kids** category, age band **6–8**. App
   Privacy answers, age rating and the review notes are in `store-answers.md` and
   `apps/family/metadata/ios/review_notes.txt`. Listing text is in `apps/family/metadata/ios/en-US/`. Privacy policy
   URL `https://torahlearningtools.com/privacy`.
8. **Early App Review probe (03-plan §6.8).** As soon as the device checklist passes, submit a TestFlight build to
   external testing or App Review to test guideline 4.2 and the Kids rules. If review objects to the parent email
   under 5.1.4(a), rerun the workflow with **`email_ios` unticked**: the iOS build then hides email linking and
   recovery (Forgot PIN says to reinstall), and Android is unaffected.

### How the iOS job signs

The committed Xcode project keeps automatic signing for local development. On the runner the job:
1. imports the `.p12` into a temporary keychain and installs the profile;
2. runs `tool/ios_manual_signing.py`, which switches **only the Runner target's Release configuration** to manual
   signing with your team and profile (the Swift package targets must not get a profile);
3. fills `teamID` and the profile name into `ios/ExportOptions.plist`;
4. runs `flutter build ipa --export-options-plist=ios/ExportOptions.plist --build-number=<run number>`;
5. uploads with `xcrun altool --upload-app` and the API key, then deletes the keychain and the key.

None of these edits are committed. To build and upload from your own Mac instead, open `ios/Runner.xcworkspace`,
pick your team under Signing & Capabilities, and use Product → Archive → Distribute App.

CFBundleVersion is the workflow run number; CFBundleShortVersionString is `version` in `pubspec.yaml`.

## Workflow inputs

| Input | Meaning |
| --- | --- |
| platform | `both`, `android` or `ios` |
| track | Play track: `internal`, `alpha`, `beta`, `production` (iOS always goes to TestFlight) |
| status | Play release status: `draft` until the first release is published, then `completed` |
| upload | Upload to the stores (main only). Unticked: build only, with the `.aab`/`.ipa` as artifacts |
| email_android | `--dart-define=FAMILY_EMAIL_ANDROID`, default on |
| email_ios | `--dart-define=FAMILY_EMAIL_IOS`, default on; untick if App Review objects |

## Server side

The app's email features call `https://byheart.torahlearningtools.com/api/family/v1`, which the baalpeh workflow
deploys (migration 0009 and the family routes). Make sure that deploy is live, and that the Resend domain sends from
`noreply@mail.torahlearningtools.com` (`FAMILY_EMAIL_FROM`), before shipping a build with email features on.
