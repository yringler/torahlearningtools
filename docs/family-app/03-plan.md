# Family app: implementation plan (v1)

For an agent team working **in parallel, each package in its own git worktree and branch**, merged by the
integrator. Read these first:
- `01-concept.md` (product);
- `02-technical.md` (decisions);
- `04-parent-auth.md` (parent PIN and email, authoritative on that topic);
- the root `CLAUDE.md`.

The rule that makes parallel work merge cleanly: **every file has exactly one owner** (§5). Anything that more than
one package needs (pubspec, Android manifest, Info.plist, `services.dart` wiring, `shared/api.ts`, the contract
copies) is written in step 0 and then frozen.

## 1. v1 scope, exactly

In:

1. **The app.** Flutter app `apps/family` for iOS and Android, id `com.torahlearningtools.family`, name "Torah
   Learning Tools".
2. **The catalog.** By Heart, Cheder Flashcards, Kids' Stories, Bedtime Stories, Story Library (off by default).
   Tools added in later updates arrive off on devices that are already set up.
3. **First-launch setup.**
   - An adult check (typed answer to a multiplication).
   - A PIN, entered twice; weak PINs are refused.
   - **"Add a parent email (recommended)"**, which can be skipped (04 §5.1).
   - Choose tools. Done.
4. **Home.** Native, with big tiles, remaining time per tool, and no tile for a blocked tool. Exactly one enabled
   tool opens straight into it on a cold start. A small "Parents" button.
5. **The tool screen.** The WebView under a slim native top bar holding Home and, when limited, the time left.
   System back goes back in the tool first, then to Home. Leaving the tool pauses the clock and the audio.
6. **Limit and status screens.**
   - A 2-minute warning.
   - The time's-up overlay, with Home and "Parent: add 15 minutes" (behind the PIN, today only).
   - "Ask a parent to turn this on."
   - "Needs internet", with Try again and Home.
7. **Links.** Each tool stays on its own host. A link to another enabled tool switches tools. The owner's other
   sites (any `*.torahlearningtools.com`, `shaarhayichudresources.com`) load in the current tool's view. Any other
   link is never opened: it shows a sheet with the address to copy, with no PIN and no adult check in either mode
   (02 §3.4, `06-allowlist.md`).
8. **The parent area**, behind the PIN:
   - Today and this week's minutes;
   - per tool: on/off, daily minutes and Tier-1 settings;
   - a daily total;
   - change PIN;
   - parent email: link, remove, and the "Allow PIN reset by email" switch;
   - **the change log** (04 §7.3; a "PIN reset by email" entry stays on the front page for 30 days);
   - About (OS controls; "Children and progress are managed in By Heart").

   It re-locks when the parent leaves it, when the app goes to the background, and after 5 minutes idle.
9. **PIN.** Kept on the device: PBKDF2, a fresh-install wipe, and backup/transfer excluded. Wrong-PIN delays are
   none for tries 1–4, then 30 s, 1 min, 5 min, 15 min, then 1 h. At 10 wrong in a row a notice email goes out if an
   email is linked.
   - **Forgot PIN:** an emailed code when an email is linked and reset-by-email is on; otherwise, reinstall.
   - **Changing the PIN** with an email linked emails the notice first.
   - The email features sit behind per-platform build flags.
10. **Server.** In the baalpeh Worker: `/api/family/v1/*`, migration `0009_family_link.sql`, six emails,
    `FAMILY_EMAIL_FROM`, the origin-check exemption, cron cleanup and rate limits (04 §6). Plus a tokenless,
    tightly rate-limited lane on `/api/auth/request`, so By Heart can sign in inside the app without Turnstile
    (02 §6).
11. **Contract v1.**
    - By Heart: fixed child, guest allowed, library shown; sign-in behind `parentNeeded`; no Turnstile, pricing or
      Play text inside the app.
    - Flashcards: lists open up to N, lock mix, activity, busy.
    - Story sites stay Tier 0.
12. **Release.** CI workflow, README, device checklist, store tasks (privacy policy, App Privacy, Data safety,
    review notes). The existing Android apps stay untouched.

Out (later): schedules, "learning first", profiles, background audio, the family account and settings sync, App
Attest / Play Integrity, a web page for managing linked devices, a recovery cool-down, stories Tier 1, Flashcards
"test before moving on", progress backup through the bridge, landing-page changes.

## 2. Interfaces fixed in step 0 (frozen during the parallel phase)

Paths are relative to `apps/family/` unless they say otherwise. To change one of these, ask the integrator. Don't
edit it in a package branch.

### 2.1 `lib/core/catalog.dart`

```dart
enum ToolId { byheart, flashcards, kidsstories, bedtimestories, storylibrary }

class ToolInfo {
  const ToolInfo({required this.id, required this.name, required this.hebrew, required this.tagline,
      required this.homeUrl, required this.defaultEnabled, required this.streams, required this.settingKeys});
  final ToolId id;
  final String name, hebrew, tagline;
  final Uri homeUrl;             // https://<host>/
  final bool defaultEnabled;     // storylibrary: false
  final bool streams;            // story tools: need network every time
  final Set<String> settingKeys; // byheart: deviceChild, guestAllowed, libraryShown; flashcards: listsOpenUpTo, lockMix
  String get host => homeUrl.host;
  String get origin => 'https://$host';
}

const int catalogVersion = 1;
const List<ToolInfo> catalog = [/* 5 entries, hosts as in 02-technical.md §5.2 */];
ToolInfo toolInfo(ToolId id);
ToolId? toolForHost(String host);
bool isInAppPage(Uri uri); // https://torahlearningtools.com/privacy(.html), /delete-account(.html)
```

### 2.2 `lib/core/settings.dart`

```dart
class ByHeartPrefs { final String? fixedChildId; final bool guestAllowed; final bool libraryShown; } // null, true, true
class FlashcardsPrefs { final int? listsOpenUpTo; final bool lockMix; }                            // null, false
class ToolSettings { final bool enabled; final int? dailyMinutes; final Map<String, Object?> prefs; }
class ProfileSettings { final int? dailyTotalMinutes; final Map<ToolId, ToolSettings> tools; }
class FamilySettings {
  final int schema; final int catalogVersion; final bool setupDone;
  final ProfileSettings profile;      // stored under profiles.default
  final List<ToolId> newToolsNotice;
  factory FamilySettings.initial();
  FamilySettings withCatalogUpgrade(); // missing tools → enabled:false (+ notice when setupDone)
  ByHeartPrefs get byHeart; FlashcardsPrefs get flashcards;
  Map<String, Object?> toJson(); factory FamilySettings.fromJson(Map<String, Object?> j);
}
abstract interface class SettingsStore {
  FamilySettings get current;
  Stream<FamilySettings> get changes;
  Future<void> load();
  Future<void> save(FamilySettings next); // also appends a settings-change entry to the ChangeLog
}
```

### 2.3 `lib/core/time.dart`

```dart
abstract interface class TimeSource { DateTime wallNow(); Duration monotonic(); }
class TimeState { final int? secondsLeft; final bool warning; final bool exhausted; } // null = unlimited
sealed class TimeEvent { final ToolId tool; }
final class TimeWarning extends TimeEvent {}
final class TimeExpired extends TimeEvent {}
class DayUsage { final String day; final Map<ToolId, int> seconds; final int totalSeconds; }
abstract interface class TimeEngine {
  Future<void> load();
  void startCounting(ToolId tool);  // tool visible AND app resumed
  void stopCounting();              // persists
  TimeState stateFor(ToolId tool);
  Stream<TimeEvent> get events;
  Stream<void> get ticks;
  Future<void> addBonus(ToolId tool, Duration extra);
  DayUsage today();
  List<DayUsage> lastDays(int n);
  void applyServerTime(DateTime serverNow);
}
```

### 2.4 `lib/core/parent_auth.dart`: exactly 04 §7.4

`PinCheck` (`PinOk`, `PinWrong`, `PinThrottled`), `ParentAuthError` (`Unavailable`, `EmailNotSent`, `InvalidCode`,
`CodeExpired`, `RateLimited`, `NotLinked`, `RecoveryNotAllowed`), `LinkedEmail`, `CodeSent`, `RecoveryGrant`,
`abstract class ParentAuth` and `abstract class FamilyApi`. Copy the signatures from 04 §7.4 verbatim, plus:

```dart
/// Events for the change log (04 §7.3). Emitted by ParentAuth.events.
sealed class ParentAuthEvent { final DateTime at; }
final class PinSet extends ParentAuthEvent {}
final class PinChanged extends ParentAuthEvent {}
final class PinResetByEmail extends ParentAuthEvent {}
final class EmailLinked extends ParentAuthEvent { final String masked; }
final class EmailRemoved extends ParentAuthEvent { final bool pendingServerDelete; }
final class RecoverySwitched extends ParentAuthEvent { final bool allowed; }
final class WrongPinStreak extends ParentAuthEvent { final int wrongInARow; }

/// Unlocked state of the parent area (04 §7.4 last paragraph). Re-locks on leave, background, 5 min idle.
abstract interface class ParentSession {
  bool get unlocked;
  Stream<bool> get changes;
  void unlockedNow();     // after PinOk
  void lock();
  void touch();           // user input; resets the idle timer
}

/// Shows the PIN pad (with Forgot PIN) over the current screen; true when PinOk. Used by the shell for
/// "add 15 minutes" and parentNeeded (links out have no gate, 06-allowlist.md). Does NOT open the parent area.
abstract interface class ParentGate { Future<bool> unlock(BuildContext context, {required String reason}); }
```

### 2.5 `lib/core/change_log.dart`

```dart
class LogEntry { final DateTime at; final String kind; final String text; final bool pinned30Days; }
abstract interface class ChangeLog {
  Future<void> load();
  Future<void> append(LogEntry e); // append-only, keeps the newest 200
  List<LogEntry> get entries;      // newest first
  List<LogEntry> get pinned;       // "PIN reset by email" within 30 days
}
```

### 2.6 `lib/core/reports.dart` and `lib/core/contract.dart`

```dart
// reports.dart: what tools told the shell; display only.
class ActivityEntry { final ToolId tool; final String kind; final String text; final DateTime at; }
class ReportedChild { final String id; final String name; }
abstract interface class ToolReports {
  Future<void> load();
  void recordReady(ToolId tool, int contract, Set<String> supports);
  Set<String>? supportedKeys(ToolId tool);  // null = never said ready
  void recordActivity(ActivityEntry e);     // keeps 7 days
  List<ActivityEntry> recent(ToolId tool);
  void recordByHeartChildren(List<ReportedChild> children);
  List<ReportedChild> get byHeartChildren;
}

// contract.dart: the Dart mirror of contract/tlt-family.ts. Implemented fully in step 0.
const int contractVersion = 1;
Map<String, Object?> initPayload(ToolId tool, FamilySettings s, {required String platform, required String version});
Map<String, Object?> settingsPayload(ToolId tool, FamilySettings s);
sealed class ToShell { static ToShell? parse(String json); } // Ready, Activity, Busy, ParentNeeded, Children, ShellMedia
Map<String, Object?> fromShellTime(TimeState t);
Map<String, Object?> fromShellStopping();
Map<String, Object?> fromShellParentResult(bool ok);
Map<String, Object?> fromShellAttached();
```

### 2.7 `lib/config.dart`

```dart
const familyApiBase = 'https://byheart.torahlearningtools.com/api/family/v1';
const bool emailFeaturesIos = bool.fromEnvironment('FAMILY_EMAIL_IOS', defaultValue: true);
const bool emailFeaturesAndroid = bool.fromEnvironment('FAMILY_EMAIL_ANDROID', defaultValue: true);
bool get emailFeaturesEnabled; // by Platform
```

### 2.8 `lib/services.dart`: complete wiring, written in step 0

```dart
class Services {
  final SettingsStore settings; final TimeEngine time; final ParentAuth auth; final ParentSession session;
  final ParentGate gate; final ChangeLog log; final ToolReports reports; final TimeSource timeSource;
  static Future<Services> production() async {
    // Order matters: fresh-install wipe happens inside LocalParentAuth.open() before anything reads secure storage.
    final prefs = SharedPreferencesAsync();
    final secure = const FlutterSecureStorage(/* iOS: first_unlock_this_device */);
    final log = PrefsChangeLog(prefs);
    final api = emailFeaturesEnabled ? HttpFamilyApi(http.Client(), Uri.parse(familyApiBase)) : const OfflineFamilyApi();
    final auth = await LocalParentAuth.open(secure: secure, prefs: prefs, api: api,
        emailFeaturesEnabled: emailFeaturesEnabled, clock: SystemTimeSource());
    ...
  }
}
```

Step 0 fixes these class names and constructor signatures (package B implements them): `PrefsSettingsStore(prefs,
log)`, `TimeEngineImpl(TimeSource, prefs)`, `SystemTimeSource()`, `ServerClock(http.Client)`,
`LocalParentAuth.open(...)`, `HttpFamilyApi(http.Client, Uri)`, `OfflineFamilyApi()`, `ParentSessionImpl()`,
`PinPadGate(ParentAuth, ParentSession)`, `PrefsChangeLog(prefs)`, `PrefsToolReports(prefs)`. Step 0 leaves them as
stubs that throw `UnimplementedError`. No package edits `services.dart`. If the wiring has to change, the
integrator changes it.

### 2.9 Plugin API: `packages/tlt_webview_bridge/lib/tlt_webview_bridge.dart`

```dart
class BridgeMessage { final String origin; final bool isMainFrame; final String data; }
enum BridgeMode { documentStart, fallback }
abstract final class TltWebViewBridge {
  static Future<BridgeMode> install(WebViewController controller,
      {required String script, required Set<String> allowedOrigins, required void Function(BridgeMessage) onMessage});
  static Future<void> uninstall(WebViewController controller);
  static Future<void> setKeepScreenOn(bool on);
}
```

### 2.10 Cross-package widgets (placeholders in step 0, owners below)

- `lib/parent/setup_flow.dart`: `SetupFlow({required Services services, required VoidCallback onDone})` (B)
- `lib/parent/parent_area.dart`: `ParentArea({required Services services, required VoidCallback onExit, required void Function(ToolId) onOpenTool})` (B)
- `lib/shell/app.dart`: `FamilyApp({required Services services})` (A)
- `lib/main.dart` (step 0, frozen): `runApp(FamilyApp(services: await Services.production()))`.

### 2.11 Server contract: `apps/baalpeh/shared/api.ts` (step 0, **owner sign-off before merge**)

- A new `FAMILY` section with the request/response types for the seven routes in 04 §6.2, and error codes
  `email_failed`, `rate_limited`, `unauthorized`, `invalid_code`, `code_expired`.
- `AuthRequest.turnstileToken` becomes **optional**, for the tokenless lane (02 §6).

Both changes are additive. The Dart `HttpFamilyApi` mirrors them by hand.

## 3. Step 0: scaffold and shared files (one agent, before anything else)

1. **App scaffold.**
   `flutter create --org com.torahlearningtools --project-name tlt_family --platforms android,ios apps/family`
   using `/opt/flutter-sdk/flutter/bin/flutter` (3.50.1); set `ANDROID_HOME=/opt/android-sdk`. Then:
   - Set the Android `namespace`/`applicationId` and the iOS `PRODUCT_BUNDLE_IDENTIFIER` (Runner, RunnerTests) to
     `com.torahlearningtools.family`.
   - Debug `applicationIdSuffix ".debug"`. `minSdk 24`, `targetSdk 36`. iOS deployment target 15.0.
   - Upload-key `signingConfigs` from `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD` and `ANDROID_KEY_ALIAS`,
     copied from `apps/android/app/build.gradle.kts`.
2. **Shared platform files** (frozen afterwards).
   - `android/app/src/main/AndroidManifest.xml`:
     - the `INTERNET` permission in **main** (the template only has it in debug and profile);
     - label "Torah Learning Tools";
     - `android:allowBackup="false"`, `android:fullBackupContent="false"`;
     - `android:dataExtractionRules="@xml/data_extraction_rules"`;
     - `res/xml/data_extraction_rules.xml` excluding domains `root`, `file`, `database`, `sharedpref`, `external`,
       `device_root`, `device_file`, `device_database` and `device_sharedpref` in both `<cloud-backup>` and
       `<device-transfer>`.
   - `ios/Runner/Info.plist`:
     - `CFBundleDisplayName`;
     - `WKAppBoundDomains` (the registrable domains `torahlearningtools.com` and `shaarhayichudresources.com`; no
       Turnstile host);
     - orientations (portrait and landscape on iPad).
   - `ios/Runner/PrivacyInfo.xcprivacy`: UserDefaults `CA92.1`, no tracking. It must be added to the Runner target in
     `project.pbxproj`.
3. **Plugin.** `flutter create --template=plugin --platforms android,ios -a kotlin -i swift --org
   com.torahlearningtools --project-name tlt_webview_bridge apps/family/packages/tlt_webview_bridge`, using the
   template's Built-in Kotlin setup. Write the §2.9 API with stub bodies. Delete the example app.
4. **`pubspec.yaml`** (frozen):
   - `webview_flutter: ^4.14.1`, `webview_flutter_android: ^4.14.1`, `webview_flutter_wkwebview: ^3.27.2`;
   - `shared_preferences: ^2.5.6`, `flutter_secure_storage: ^11.2.0`;
   - `cryptography: ^2.9.0`, `http: ^1.6.0` (no launcher: the app never opens a link outside itself);
   - `tlt_webview_bridge: {path: packages/tlt_webview_bridge}`;
   - dev: `fake_async`, `flutter_lints`;
   - keep the template's `material_ui`.

   **Not `cryptography_flutter`:** it applies the Kotlin Gradle Plugin, and Flutter 3.50 warns that future versions
   will fail to build with it (observed in a scratch build). PBKDF2 therefore runs in pure Dart inside `Isolate.run`.
5. **Dart files.** Write every file in §2, fully for `catalog`, `settings`, `contract`, `config` and
   `services.dart`. Interface-only for the rest. Add the stub classes of §2.8 and the §2.10 placeholders, plus
   `lib/main.dart`.
6. **Contract.**
   - `contract/tlt-family.ts`, exactly as in `02-technical.md` §3.2, with golden fixtures in `contract/fixtures/`.
   - **Byte-identical copies** at `apps/cheder-flashcards/src/family/contract.ts` and
     `apps/baalpeh/src/family/contract.ts` (they compile in each app as unused modules).
7. **`apps/baalpeh/shared/api.ts`** additions (§2.11). Make sure `npm run typecheck` and `npm test` still pass in
   `apps/baalpeh`. The worker still requires the token at runtime until package E changes it.
8. **Tests:** `test/core/contract_test.dart` and `test/core/settings_test.dart`.
9. **Done when:**
   - in `apps/family`: `flutter analyze` is clean, `flutter test` passes and `flutter build apk --debug` succeeds;
   - in `apps/baalpeh`: `npm ci && npm run typecheck && npm test` pass;
   - in `apps/cheder-flashcards`: `npm ci && npm test && npm run build` pass.

   Commit on `family/step0`. Every package branches from that commit.

## 4. Work packages (parallel)

General rules:
- Use `flutter` from `/opt/flutter-sdk/flutter/bin` with `ANDROID_HOME=/opt/android-sdk`.
- If Maven Central answers 429, retry the build. It is transient here.
- Each package runs the full test suite of every app it touches before handing in.

### A. Shell core: WebView host, launcher, tool screen, native bridge

**Owns:**
- `lib/shell/**` and `test/shell/**`;
- `packages/tlt_webview_bridge/**`;
- `android/**` and `ios/**`, **except** the step-0 files (`AndroidManifest.xml`, `res/xml/data_extraction_rules.xml`,
  `build.gradle.kts`, `Info.plist`, `PrivacyInfo.xcprivacy`, `project.pbxproj`) and `ios/ExportOptions.plist`
  (owned by D). In practice that leaves A with the icons, the launch screen and Kotlin/Swift app sources.

Build:

- **Plugin, Kotlin.**
  - Find the WebView with `WebViewFlutterAndroidExternalApi.getWebView(binding, id)`, where `id` is
    `(controller.platform as AndroidWebViewController).webViewIdentifier`.
  - Call `WebViewCompat.addDocumentStartJavaScript` and `addWebMessageListener("tltFamilyNative", allowedOrigins)`.
    Forward main-frame messages only, and gate on `WebViewFeature` (return `fallback` when unsupported).
  - Add `androidx.webkit:webkit:1.15.0`. If the plugin-to-plugin Gradle dependency fails, look the external-API
    class up by reflection instead.
  - `setKeepScreenOn`: `ActivityAware` with `FLAG_KEEP_SCREEN_ON`.
- **Plugin, Swift.**
  - Find the web view with `NSClassFromString("FWFWebViewFlutterWKWebViewExternalAPI")` and
    `webViewForIdentifier:withPluginRegistrar:`. This is a runtime lookup, so there's no build dependency.
  - Add a `WKUserScript(.atDocumentStart, forMainFrameOnly: true)` and a `WKScriptMessageHandler` named
    `tltFamily`, which checks `frameInfo.isMainFrame` and `securityOrigin`. Never call `removeAllUserScripts`.
  - `setKeepScreenOn`: `isIdleTimerDisabled`.
- **`injected_script.dart`.** Defines the frozen `window.TLTFamily`, `__tltFamilyPush`, `__tltFamilyPausePlayback`
  and the media observer. It checks the origin first, and sends the `attached` event when it is injected late.
- **`nav_policy.dart`.** A pure function `decide(url, isMainFrame, current, enabled)` returning `allow`,
  `switchTo`, `blocked`, `allow` or `copyLink`, per 02 §3.4. **Block every subframe off the tool's host**: no
  Turnstile, per 02 §6. The host list is `lib/core/allowed_hosts.dart`; the page policy (CSP) is generated from it.
- **`tool_view.dart`.**
  - Create the controller with the iOS creation params (inline media, no user-action media types,
    `limitsNavigationsToAppBoundDomains: true`) and Android `setMediaPlaybackRequiresUserGesture(false)`.
    Debugging only in debug builds. Add the UA suffix.
  - Install the bridge **before** `loadRequest`.
  - Message handling:
    - `ready`, `activity`, `children` → `ToolReports`;
    - `busy` → the 60 s grace;
    - `parentNeeded` → `ParentGate` → `parentResult`;
    - media → keep-awake.
  - Time pushes, `everLoaded`, the offline screen, and back via `PopScope` and `canGoBack`.
- **`app.dart`.**
  - Routing: `SetupFlow` when `!setupDone` (and also when `auth.isPinSet()` is false); Home; tool; `ParentArea`
    after `ParentGate` succeeds plus `session.unlockedNow()`.
  - Lifecycle: start and stop the time engine, pause playback in the background, and call
    `ServerClock` → `time.applyServerTime` on launch and resume.
  - Only the last opened tool keeps its WebView. Dispose it when that tool's settings change.
- **`home.dart`** and the overlays (time's up, blocked, offline). A link the app does not open shows the copy sheet
  (`copy_link_sheet.dart`); no gate, no launcher.

**Acceptance:** analyze is clean, `flutter test test/shell` and the plugin's tests pass, and `flutter build apk
--debug` succeeds (this compiles the Kotlin). The Swift is reviewed and first compiles in integration step 5.

**Tests:**
- `nav_policy_test.dart`: own host, another enabled tool, a disabled tool, a legal page, an owner page (allowed),
  an off-list link, `mailto:` (copy sheet), and a Turnstile subframe (blocked).
- `injected_script_test.dart`: valid JSON, the origin check, `jsonEncode` only.
- Widget tests with a fake `ToolHost`: tiles, single-tool auto-open, the bar label and warning, the time's-up
  overlay, add-time → gate → `addBonus`, back to Home, the blocked screen.
- A plugin `MethodChannel` mock test.

### B. Parent side: auth, PIN UI, email screens, settings, time engine, change log, reports

**Owns:**
- `lib/auth/**`, `lib/parent/**`, `lib/settings/**`, `lib/time/**`, `lib/log/**`, `lib/reports/**`;
- `test/auth/**`, `test/parent/**`, `test/settings/**`, `test/time/**`, `test/log/**`, `test/reports/**`.

Work in this order (04 §10): (a) and (b) need no server; (c) is coded against §2.11 and tested with a fake.

**(a) `LocalParentAuth`**, per 04 §5 and §7:
- **Secure storage:** the keys `pin.v1`, `pin.throttle`, `family.link`, `family.pendingUnlink` and
  `family.recoveryGrant`, with `installId`.
- **Fresh-install wipe** inside `open()`: if the prefs flag `family.v1.installed` is missing, delete every
  secure-storage key, make a new `installId`, then set the flag.
- **PBKDF2-SHA256** with 120 000 iterations (lowered to 50 000 after measuring; 02 §4, 04 §7.2) stored per hash and the input `"family-pin:"+installId+":"+pin`. Run it
  in `Isolate.run` and measure; if a mid-range phone takes over 500 ms, lower the count. Rehash on the next right PIN.
- **Throttle:** no wait for tries 1–4, then 30 s, 1 min, 5 min, 15 min, then 1 h. If `now < lastWrongAt`, reset
  `lastWrongAt = now` (fail closed). At 10 in a row: `notice(pin_guessing)`, best effort, at most once a day, and
  skipped offline.
- **Change PIN:** re-check `currentPin`. If an email is linked: `notice(pin_changed)` first, then commit.
  `EmailNotSent` or `Unavailable` keeps the old PIN.
- **Link, refresh, unlink:** unlink works offline as a pending delete, retried on the next launch.
  `setRecoveryAllowed` (default on).
- **Recovery:** start; confirm; a grant held for 15 min that survives an app kill; `setPinWithGrant`. A `PinOk`
  cancels a pending recovery.
- **`events`** feed the `ChangeLog`.
- **`OfflineFamilyApi`** always throws `Unavailable`.

**(b) UI:**
- `ParentSessionImpl`: re-locks on background, on leaving, and after 5 min idle.
- `PinPadGate`: big digits; shows the throttle countdown. **Forgot PIN** offers the code flow when
  `canRecoverByEmail()`, otherwise the reinstall text.
- `SetupFlow`: adult check → PIN ×2 (weak refused) → optional email (04 §5.5; skipped automatically when
  `!emailFeaturesEnabled` or offline) → tools → done.
- `ParentArea`:
  - Today: minutes, recent activity, and the pinned log entries.
  - Tools, with per-tool pages: By Heart's fixed-child picker from `ToolReports.byHeartChildren`; Flashcards' lists
    and mix. "Not supported yet" for any key a tool didn't declare.
  - Daily total.
  - Change PIN.
  - Parent email (link, change, remove; the reset-by-email switch, which needs the PIN).
  - Change log.
  - About.
- `PrefsChangeLog`, `PrefsSettingsStore` (which logs settings changes), `PrefsToolReports`.
- `TimeEngineImpl`, `SystemTimeSource` and `ServerClock`, exactly as in 02 §4.

**(c) `HttpFamilyApi(http.Client, Uri base)`:** JSON, a bearer header, a 10 s timeout. Error mapping per 02 §5.4.
Never send cookies.

**Acceptance:** analyze is clean, and all B tests pass. Setup, the PIN pad and the parent area run in a widget test
harness with fakes for `TimeEngine` and `FamilyApi`.

**Tests:**
- `local_parent_auth_test.dart`, with in-memory secure storage and prefs fakes and a fake `FamilyApi`:
  - the hash is stored and the PIN never is;
  - the full throttle schedule;
  - **clock set back during a wait stays locked**;
  - the fresh-install wipe, which simulates a reinstall on iOS: secure storage keeps its keys, prefs are empty →
    the PIN is gone;
  - `changePin` keeps the old PIN on `EmailNotSent` and `Unavailable`;
  - recovery: start → confirm → **kill (a new instance on the same storage) → `pendingRecoveryGrant` resumes** →
    `setPinWithGrant`; the grant expires after 15 min;
  - `PinOk` cancels a pending recovery;
  - unlink offline leaves a pending delete that is sent next time;
  - a `pin_guessing` notice at 10, at most once a day;
  - the event stream.
- `http_family_api_test.dart` with `package:http/testing` `MockClient`: every route's request shape against the
  §2.11 types; 401/429/502/network error mapping; no cookie header.
- `time_engine_test.dart`, using `fake_async` and a fake `TimeSource`:
  - counting only between start and stop;
  - a 30 s gap counted as 2 s;
  - a session across 04:00 split between two days;
  - clock back gives the same day; forward then back;
  - the server offset;
  - `secondsLeft` is the minimum of the per-tool and total limits;
  - warning at 120 s and expiry at 0, each emitted once;
  - bonus;
  - persistence and pruning.
- `settings_store_test.dart` and `change_log_test.dart` (append-only, 200 cap, 30-day pin).
- Widget tests:
  - setup with and without email;
  - the PIN pad wrong-then-wait;
  - Forgot PIN, both variants;
  - change PIN with an email when the API fails → old PIN kept, with a message;
  - the parent area toggling a tool;
  - the log shown;
  - lock on lifecycle pause and after 5 min idle (`fake_async`).

### C. Web clients: contract in Flashcards and By Heart (client code only)

Read `apps/cheder-flashcards/CLAUDE.md`.

**Owns:**
- Flashcards: `apps/cheder-flashcards/src/family/family.ts`, `apps/cheder-flashcards/tests/family.test.ts`, edits to
  `apps/cheder-flashcards/src/main.ts`.
- By Heart: `apps/baalpeh/src/family/family.ts` (and other new files under `src/family/` except `contract.ts`),
  `apps/baalpeh/tests/family.test.ts`, and edits to these files in `apps/baalpeh/src/`:
  - `App.tsx`, `LearningApp.tsx`, `GuestApp.tsx`, `guest.ts`;
  - `auth/Login.tsx`, `auth/Turnstile.tsx`;
  - `screens/Profiles.tsx`, `components/Licenses.tsx`, `parent/ParentSettings.tsx`.

**Not** `src/family/contract.ts` (step 0), and **nothing** in `apps/baalpeh/worker/`, `migrations/`, `shared/` or
`wrangler.jsonc` (E and step 0).

Build:

- **Flashcards:**
  - Locked weeks and tests above `listsOpenUpTo`.
  - `lockMix` hides "New mix".
  - `ready`.
  - `activity` after `recordScore` and `markLearned`.
  - `busy` during `runQuiz`.
- **By Heart:**
  - `ready`. `children` after syncs that change the list.
  - `guestAllowed:false` hides every guest entry, and `bootRoute` ignores the stored flag.
  - `libraryShown:false` gives a `null` `OpenLibraryContext`, and `/library` falls back to the normal shell.
  - Fixed child: skip `Profiles`. If the child is missing from the account, show the "Ask a parent" screen.
  - Hide `PricingNote` and `AndroidAppSection` in the shell.
  - **Sign-in in the shell:** every sign-in form (learner and parent) first posts `parentNeeded{reason:"signIn"}`
    and shows "Ask a grown-up to sign in". After `parentResult{ok:true}` it renders the form **without loading
    Turnstile** and sends `/api/auth/request` with no `turnstileToken`. Outside the shell nothing changes.
- Both apps behave exactly as today outside the shell.

**Acceptance:**
- Both apps: `npm ci && npm test && npm run build`.
- By Heart: `npm run typecheck`.
- Flashcards: the Playwright e2e.
- `git diff family/step0 -- apps/*/src/family/contract.ts` is empty.

**Tests:** prefer pure decision functions over adding a DOM test dependency:
- defaults without the global; wrong tool or contract → null; late `attached`;
- the lock and mix rules;
- guest, library and fixed-child decisions;
- `bootRoute` with guest disallowed;
- the sign-in gate state machine (`waiting` → `ok` → form without Turnstile; `ok:false` → stays waiting);
- the request body built without `turnstileToken` in the shell.

### D. CI, docs, store tasks

**Owns:**
- `.github/workflows/family.yml`;
- `apps/family/README.md`, `apps/family/docs/**`, `apps/family/metadata/**`, `apps/family/tool/**`,
  `apps/family/ios/ExportOptions.plist`;
- the root `CLAUDE.md` (an `apps/family` line plus the contract-copy rule);
- `apps/home/public/privacy.html`.

Build:

- **`family.yml`**, per 02 §7.
  - Path filter: `apps/family/**`, the workflow file, and both contract copies.
  - `test` job: format, analyze, test (app and plugin), the copy check, and a debug APK build.
  - `android`: dispatch only; `production` environment; uploads only from main; the existing upload-key secrets;
    first release as a draft.
  - `ios`: dispatch only, `macos-26`, a TestFlight upload, uploads only from main.
  - Build flags: `--dart-define=FAMILY_EMAIL_IOS` and `FAMILY_EMAIL_ANDROID` as workflow inputs (default true).
- **`tool/check_contract_copies.sh`**: exits 1 on any difference.
- **`docs/release-setup.md`**: the owner's one-time steps for Play and Apple, and each secret name (02 §7).
- **Store tasks (04 §9, 02 §6):**
  - `privacy.html`, a family-app paragraph covering:
    - settings and usage stay on the device;
    - the optional parent email and device name, used only for PIN recovery and notices;
    - removable in the app;
    - deleted after 400 days without contact;
    - sent by Resend as a processor.
  - App Privacy label answers: Contact Info → Email Address, linked, App Functionality, no tracking; plus By Heart's
    existing categories.
  - Play Data safety: the same, plus "can be deleted in the app".
  - Kids category ages 6–8, Families target audience, age rating.
  - **Review notes:** a demo PIN; that the email is optional, behind the PIN, and used only for the parent's own PIN
    recovery and notices; a By Heart test account; the 4.2 argument (01 §7).
- **`docs/device-checklist.md`.** All 02 §7 device items, plus 04's:
  - reinstall on iOS really clears the PIN;
  - Android restore and device transfer do not bring the PIN back;
  - clock set back during a wrong-PIN wait stays locked;
  - recovery with the app killed between confirm and the new PIN;
  - plus a check that By Heart sign-in in the app loads no `challenges.cloudflare.com` request (use Safari or
    Chrome remote inspection on a debug build).

**Acceptance:**
- `actionlint` passes (`go run github.com/rhysd/actionlint/cmd/actionlint@latest`) if Go is available.
- The copy check is tested in a temp directory.
- The `test` job's commands run green against step 0.

### E. Server: family routes in the baalpeh Worker

**Owns:**
- `apps/baalpeh/worker/**`: new `routes/family.ts`, `email/family*.ts`, `test/family.test.ts`; edits to
  `index.ts`, `env.ts`, `cron.ts`, `lib/origin.ts`, `lib/validate.ts`, `routes/auth.ts`, `test/auth.test.ts`,
  `test/cron.test.ts`, `test/validate.test.ts`;
- `apps/baalpeh/migrations/0009_family_link.sql`;
- `apps/baalpeh/wrangler.jsonc`, **`vars` only**: add
  `FAMILY_EMAIL_FROM = "Torah Learning Tools <noreply@mail.torahlearningtools.com>"`.

**Never change** the Worker `name`, the D1 name or id, or the routes (CLAUDE.md).

Build, per 04 §6:
- **Migration 0009**, verbatim from 04 §6.1.
- **`family.ts`**, mounted at `/api/family/v1`: the seven routes. Bearer auth by `sha256(token)`; `last_seen_at` at
  most once a day; JSON only; **no cookie read or set**.
- **Six email templates** on the existing layout and sender, using `FAMILY_EMAIL_FROM`, with `tz` handling.
- **`originCheck`** skips the Origin / `Sec-Fetch-Site` test only for paths starting `/api/family/`. The size and
  JSON checks stay.
- **Cron:** the two deletes.
- **Rate limits** per 04 §6.4. `RECOVERY_DELAY_SEC = 0` as a constant (the owner's cool-down choice).
- **Tokenless lane** (02 §6): in `validate.ts`, `turnstileToken` becomes optional; in `routes/auth.ts`, a missing
  token skips `verifyTurnstile` but must pass the new buckets `auth-notoken-ip` (10/h), `auth-notoken-email`
  (3/h) and `auth-notoken-email-day` (6/24 h). A present but invalid token still gives `turnstile_failed`.

**Acceptance:** in `apps/baalpeh`, `npm ci && npm run typecheck && npm test && npm run build` pass, and
`npx wrangler d1 migrations apply baalpeh --local` applies 0009 cleanly. Deploys go through the existing baalpeh
workflow after merge.

**Tests** (04 §6.6, in `worker/test/`):
- the link happy path;
- 5 wrong codes consume the code;
- supersede;
- a code is bound to its `installId`;
- recover/confirm refuses and keeps the code when the notice can't be sent;
- `pin_changed` returns 502 when the send fails;
- `pin_guessing` at most once a day;
- the bearer token is required, and a deleted device gives 401;
- `DELETE /device` removes the row and its codes;
- `originCheck` exempts only `/api/family/` (and still refuses cross-origin `/api/auth/*`);
- family routes never set a cookie;
- cron deletes;
- each rate limit;
- the tokenless lane: its limits apply, an invalid token is still refused, and a request with a token behaves as
  before.

## 5. Ownership map (no file has two owners)

| Path | Owner |
|---|---|
| `apps/family/pubspec.yaml`, `lib/core/**`, `lib/config.dart`, `lib/services.dart`, `lib/main.dart`, `contract/**`, `test/core/**`; `android/app/build.gradle.kts`, `AndroidManifest.xml`, `res/xml/data_extraction_rules.xml`; `ios/Runner/Info.plist`, `PrivacyInfo.xcprivacy`, `ios/Runner.xcodeproj/project.pbxproj`; `apps/*/src/family/contract.ts`; `apps/baalpeh/shared/api.ts` | step 0, then frozen; the integrator changes them |
| `lib/shell/**`, `test/shell/**`, `packages/**`, the rest of `android/**` and `ios/**` (icons, launch screen, app sources) | A |
| `lib/auth/**`, `lib/parent/**`, `lib/settings/**`, `lib/time/**`, `lib/log/**`, `lib/reports/**`, their tests | B |
| `apps/cheder-flashcards/src/{main.ts,family/family.ts}`, `tests/family.test.ts`; `apps/baalpeh/src/**` (the files listed in C), `apps/baalpeh/tests/family.test.ts` | C |
| `.github/workflows/family.yml`, `apps/family/{README.md,docs/**,metadata/**,tool/**,ios/ExportOptions.plist}`, root `CLAUDE.md`, `apps/home/public/privacy.html` | D |
| `apps/baalpeh/worker/**`, `apps/baalpeh/migrations/0009_family_link.sql`, `apps/baalpeh/wrangler.jsonc` (vars) | E |

`package-lock.json` files don't change: C and E add no npm dependencies. If one turns out to be needed, ask the
integrator.

## 6. Integration and verification (one agent, after A–E merge)

1. **Merge in this order:** step 0 → E → C → B → A → D. Order doesn't matter for conflicts, since every file has
   one owner, but this order keeps each intermediate build green. Remove leftover stubs and fix interface drift.
   Get the owner's sign-off on `shared/api.ts`.
2. **`apps/family`:**
   - `dart format --set-exit-if-changed .`, `flutter analyze`, `flutter test`;
   - the plugin's tests;
   - `tool/check_contract_copies.sh`;
   - `flutter build apk --debug`, then an unsigned `flutter build appbundle` (checks R8 and minify with the plugin).
3. **Web apps:**
   - `apps/baalpeh`: `npm ci && npm run typecheck && npm test && npm run build` (worker and client tests).
   - `apps/cheder-flashcards`: `npm ci && npm test && npm run build && npx playwright test`.
4. **End to end, without a device:**
   - **(a) Contract.** A Node script evaluates `injected_script.dart`'s output against a stub `window`/`location`
     and checks that the TS copy's `getTLTFamily` returns the expected settings.
   - **(b) Family API.** In `apps/baalpeh`, run `npm run dev:api` with no `RESEND_API_KEY`, so the log sender prints
     the emails. Then run `HttpFamilyApi` from a Dart test with the base URL `http://localhost:8787/api/family/v1`,
     reading the codes from the wrangler log: link → confirm → `GET /device` → recover start/confirm → notice →
     delete → 401.
5. **iOS compile.** Run the `ios` job on a branch with upload unticked on `macos-26`. This is the first compile of
   the Swift plugin.
6. **Device pass.** Work through `apps/family/docs/device-checklist.md` on one iOS and one Android device (02 §7 and
   04's items).
7. **Deploy.** Merge to main so the baalpeh workflow applies 0009 and deploys the routes. The web changes are inert
   outside the shell.
8. **Early App Review probe.** A TestFlight build plus a Kids Category submission as soon as steps 5–6 pass. If
   5.1.4(a) is raised, rebuild iOS with `FAMILY_EMAIL_IOS=false` (01 §7).

## 7. Later packages

- **The family account** on By Heart's `users` (04 §8): settings sync, remote changes, and revisiting PIN
  separation.
- App Attest / Play Integrity on `/link/start`.
- A web page for managing linked devices.
- An optional recovery cool-down (`RECOVERY_DELAY_SEC`).
- Background audio, profiles, stories Tier 1, a progress backup message, and "learning first" rules.

## Step 0 notes (decisions where this plan was open or had to bend)

Recorded by the step-0 agent. They are part of the frozen interface; the integrator changes them.

- **Branch.** Step 0 was committed on the session branch `ccr-a9217061-atjp53`, not `family/step0`. Package branches
  start from that commit.
- **Catalog (§2.1).** `catalog` is `final` (an unmodifiable list), not `const`: `Uri` has no const constructor.
  Added `SettingKey` (the five setting-key strings), `toolKey(id)` and `toolIdFromKey(key)`. `isInAppPage` accepts
  only `https://torahlearningtools.com` (no `www`, default port, no user info) with path `/privacy`, `/privacy.html`,
  `/delete-account` or `/delete-account.html`; a query or fragment is fine. `toolForHost` is an exact,
  case-insensitive host match.
- **Settings (§2.2).** By Heart's `deviceChild` is stored in `prefs` as the fixed child's id (a string), or null /
  absent for "ask"; `settingsPayload` builds the contract's `{kind:...}` object. `prefs` keeps only the tool's
  `settingKeys`; a missing key means the default. `fromJson` is lenient (wrong types → defaults, unknown tools
  dropped) and does not add missing tools; the store calls `withCatalogUpgrade()` after loading. A missing
  `catalogVersion` reads as 0. `withCatalogUpgrade()` follows 02 §5.1: once `setupDone`, a missing tool arrives
  **off** and is added to `newToolsNotice`; before setup it gets its catalog default (setup lets the parent choose).
  It returns the same instance when nothing changes. Added `copyWith`/`withTool`/`tool()`/`isEnabled`/
  `enabledTools`, `ByHeartPrefs`/`FlashcardsPrefs` `fromPrefs`/`toPrefs`/`copyWith` (nullable fields take a
  `() => value` getter), value equality, and `ToolSettings.catalogDefault`. Keys: `family.v1.settings`,
  `family.v1.usage`, `family.v1.log`, `family.v1.reports` (constants in `lib/core`).
- **Time (§2.3).** `TimeState.warning` is `0 < secondsLeft <= 120`, so it is false once exhausted; added
  `TimeState.unlimited`, `warningSeconds`, `addTimeBonus` (15 min) and `dayStartOffset` (4 h). `lastDays(n)` is newest
  first, today included.
- **`TimeEngineImpl` takes the settings:** `TimeEngineImpl(TimeSource, SharedPreferencesAsync, SettingsStore)`. §2.8
  listed only `(TimeSource, prefs)`, but `stateFor` needs the limits; it reads `settings.current`.
- **`ServerClock`:** `ServerClock(http.Client)` with `Future<DateTime?> serverNow()` (HEAD `serverClockUrl`, parse
  `Date`; null on any failure, never throws). `Services` gained a `serverClock` field for the shell.
- **`Services` (§2.8).** A public `const` constructor with all nine fields (widget tests build it from fakes), and
  `Services.secureStorage` (iOS `first_unlock_this_device`, Android plugin defaults). `production()` order: prefs,
  secure storage, one `http.Client`, `SystemTimeSource`, the API, `LocalParentAuth.open`, then the log (loaded, and
  subscribed to `auth.events` through `LogEntry.fromAuthEvent`), settings, time and reports (each loaded), then
  `ParentSessionImpl` and `PinPadGate`. No network call is awaited at launch: `LocalParentAuth.open` may start the
  pending-unlink retry without awaiting it.
- **Stub locations (B owns them; `services.dart` imports these paths):** `lib/settings/prefs_settings_store.dart`,
  `lib/time/time_engine_impl.dart`, `lib/time/system_time_source.dart`, `lib/time/server_clock.dart`,
  `lib/auth/local_parent_auth.dart`, `lib/auth/http_family_api.dart`, `lib/auth/offline_family_api.dart`,
  `lib/parent/parent_session_impl.dart`, `lib/parent/pin_pad_gate.dart`, `lib/log/prefs_change_log.dart`,
  `lib/reports/prefs_tool_reports.dart`. Constructors work and methods throw `UnimplementedError`, except
  `SystemTimeSource` and `OfflineFamilyApi` (always throws `Unavailable`), which are trivial and implemented.
  `LocalParentAuth.open` returns an instance without the wipe yet. The app therefore builds, but fails at launch until
  B lands.
- **Parent auth (§2.4).** 04 §7.4's types got `const` constructors with named fields (`PinWrong(wrongInARow:,
  waitBeforeNext:)`, `InvalidCode(attemptsLeft:)`, ...); the events take `at` positionally
  (`EmailLinked(at, masked: ...)`). `ParentGate.unlock`'s `reason` is a short sentence the pad shows.
- **Change log (§2.5).** `LogKind` constants; `LogEntry.fromAuthEvent` (the texts; only "PIN reset by email" is
  `pinned30Days`); `LogEntry.timeAdded`, which **the shell (A) appends** after the gate and `addBonus`;
  `isPinnedAt(now)`; JSON with `at` in epoch ms. `PrefsSettingsStore.save` writes kind `settings` entries.
- **Contract (§2.6).** The Dart mirror is `lib/core/contract.dart` as this plan says (02 §3.2 mentions
  `lib/contract/contract.dart`). `ToShell` subclasses are `Ready`, `Activity`, `Busy`, `ParentNeeded`, `Children`,
  `ShellMedia`, each with `toJson()` and value equality. `parse` drops anything malformed or over 64 KiB; trims and
  cuts display text (activity 200, child names 60), keeps at most 50 children (dropping ones with an empty or
  over-100-character id) and 32 non-empty `supports` keys (deduplicated); an unknown `parentNeeded` reason reads
  as `"other"`; extra fields are ignored. Added `timePayload`. Fixtures in `contract/fixtures/`: `init.json`
  (settings JSON → global data per tool), `to_shell.json` (valid messages with their normalized form, and invalid
  raw strings) and `from_shell.json`.
- **Config (§2.7).** `emailFeaturesEnabled` is false on hosts other than iOS/Android (tests inject the flag). Added
  `serverClockUrl`, `shellPlatform`, `appVersion` (kept equal to pubspec's `version` by hand; no `package_info`
  dependency) and `userAgentSuffix`.
- **Plugin (§2.9).** The template's Pigeon scaffolding is kept for A to reuse or replace. The public API stubs throw
  `UnimplementedError`. The plugin's pubspec depends on `webview_flutter`, `webview_flutter_android` and
  `webview_flutter_wkwebview` (same ranges as the app) and is `publish_to: none`.
- **Platform files.** iPhone is portrait only; iPad has all four orientations. `PrivacyInfo.xcprivacy` is a Runner
  resource in `project.pbxproj`. Without `ANDROID_KEYSTORE_PATH` the release build is unsigned (the template signed
  it with the debug key); R8/minify stay at Flutter's defaults. The template's `MainActivity` moved to the
  `com.torahlearningtools.family` package.
- **Tooling.** `analysis_options.yaml` sets `formatter: page_width: 120` in the app and the plugin; the app's
  analysis excludes `packages/**` (the plugin is analyzed in its own folder). The whole of `apps/family`, generated
  Pigeon files included, passes `dart format --set-exit-if-changed .`.
- **`shared/api.ts` (§2.11).** The `FAMILY` section has the constants, `FamilyErrorCode`, and the bodies and responses
  of the seven routes (`linkedAt` in epoch ms). Codes: wrong code → 400 `invalid_code` with `attemptsLeft` (0 on
  the try that consumes the code); no live code (expired, superseded, used, too many tries) → 400 `code_expired`,
  which is new in `ErrorCode`. `turnstileToken` is optional in the type; the worker's validator still returns
  `Required<AuthRequestBody>` and refuses a missing token until package E changes it.

## Integration notes (§6, after A–E merged)

- **A/B seam.** The shell calls `session.unlockedNow()` after the Parents gate; `parentNeeded`, add time and links
  out use the gate only and never unlock the area. The shell no longer wraps `ParentArea` in its own `PopScope`:
  both handlers fired on every system back, so back from a parent sub-page closed the whole area. `ParentArea` owns
  back and idle input. The parent email page's confirm dialog lives in the area's own navigator, so a lock removes
  it. `test/integration/shell_parent_test.dart` runs the real shell with B's real setup, area, gate, session and
  auth.
- **Time engine.** A's rule (only the screen that started the count stops it) matches `TimeEngineImpl`:
  `startCounting` switches tools without a stop, `stopCounting` stops whatever counts. Covered with the real engine
  across a tool switch.
- **By Heart.** `GuestOffer` renders nothing without `onGuest`; `LockedSheet` and `PerekTestApi.onGuest` are
  optional, and `LearningApp` passes none when guest mode is hidden (no CSS). A fixed child's Home has "Parent? Sign
  in as parent".
- **Android subframes:** a CSP from the injected script (02 §8 gotcha 16).
- **Checks without a device:** `tool/contract_e2e.sh` (built tools in Chromium) and
  `test/e2e/http_family_api_local_test.dart` (the real client against `wrangler dev`); see `apps/family/README.md`.
