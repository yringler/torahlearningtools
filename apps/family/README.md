# Torah Learning Tools: the family app

Flutter app (iOS and Android, `com.torahlearningtools.family`, shown as "Torah Learning Tools") that wraps the Torah
Learning Tools web apps in a native launcher. Design and plan: `docs/family-app/` at the repo root (start with
`03-plan.md`; the open-mode design is `05-open-mode.md`). The in-repo plugin is `packages/tlt_webview_bridge`.

Two modes, stored as `FamilySettings.mode`:
- **Open** (the default after the first-launch choice "Not now"): every tool is on, with no PIN and no time limits.
  Links out are never opened: a link to another site is shown to copy, with no question. A card on Home offers parental
  controls once.
- **Child** (parental controls): a parent PIN, a parent area, per-tool choices and daily time limits. Links out are
  never opened, so they need no PIN. Turning it off in the parent area keeps the PIN, the email and the tool choices saved.

The package name and bundle id are permanent once the app is in a store. Never change them.

## Develop

Flutter **3.50.1** (the version CI pins). Run everything from this folder.

```sh
export PATH=/opt/flutter-sdk/flutter/bin:$PATH   # or wherever your Flutter 3.50.1 is
flutter pub get
dart format --set-exit-if-changed .              # page width 120 (analysis_options.yaml)
flutter analyze
flutter test
(cd packages/tlt_webview_bridge && flutter pub get && flutter analyze && flutter test)
tool/check_contract_copies.sh
flutter build apk --debug                        # installs as com.torahlearningtools.family.debug
```

Email features (PIN recovery and notices) are on by default. Build without them with
`--dart-define=FAMILY_EMAIL_IOS=false` or `--dart-define=FAMILY_EMAIL_ANDROID=false`.

## The web contract

`contract/tlt-family.ts` is the source of truth for the shell ↔ web contract. Byte-identical copies live in
`apps/cheder-flashcards/src/family/contract.ts` and `apps/baalpeh/src/family/contract.ts`. Edit the source, copy it
over both, and run `tool/check_contract_copies.sh` (CI fails on any difference). The Dart mirror is
`lib/core/contract.dart`, checked against the fixtures in `contract/fixtures/`.

Before a release, or after changing the contract or a tool's family code, run the end-to-end contract check
(needs `npm ci && npm run build` in `apps/baalpeh` and `apps/cheder-flashcards`, and Playwright's Chromium):
`tool/contract_e2e.sh`. It exports the real injected scripts from Dart, loads both built tools at their real origins
in Chromium, and checks `ready`, the settings, late attach and the subframe CSP. It is not part of CI.

The real `HttpFamilyApi` can be run against a local Worker: in `apps/baalpeh`, `npm run dev:api` (no
`RESEND_API_KEY`, so the codes are only logged), then `TLT_FAMILY_API=http://localhost:8787/api/family/v1
TLT_FAMILY_LOG=<the wrangler log file> flutter test test/e2e/http_family_api_local_test.dart`.

## CI and releases

`.github/workflows/family.yml`:
- **test** (pull requests and pushes to main touching this folder or the contract copies): format, analyze, tests
  of the app and the plugin, the contract-copy check, and a debug APK.
- **android** and **ios**: manual only (Actions → Run workflow, on `main` to upload). Android uploads a signed
  bundle to Google Play; iOS builds on `macos-26` and uploads to TestFlight.

One-time store setup and the secrets: `docs/release-setup.md`. Store form answers: `docs/store-answers.md`.
Listing text and review notes: `metadata/`. Manual device tests before a submission: `docs/device-checklist.md`.
