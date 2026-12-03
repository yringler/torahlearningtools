# Family app: implementation plan (v1)

For an agent team. Read `01-concept.md` (product), `02-technical.md` (decisions) and the root `CLAUDE.md` first.
Parent sign-in and recovery are open (`04-parent-auth.md`, owned by someone else; don't edit it). v1 builds only
the **local PIN** behind the `ParentAuth` interface (§2.4). Server or email auth is a later package (§7).

## 1. v1 scope, exactly

In:

1. A Flutter app `apps/family` for iOS and Android, id `com.torahlearningtools.family`, name "Torah Learning Tools".
2. A fixed catalog of By Heart, Cheder Flashcards, Kids' Stories, Bedtime Stories, and Story Library (off by
   default). Tools added later arrive off on devices that are already set up.
3. First-launch setup: an adult check (typed answer to a multiplication), PIN chosen twice (weak PINs refused), pick
   tools, done.
4. A native Home with big tiles, remaining time per tool, and no tile for a blocked tool. Exactly one enabled tool
   opens straight into it on a cold start. A small "Parents" button.
5. The tool screen: the WebView under a **slim native top bar** (Home button, plus time left when limited). The bar
   is the shell's chosen "getting out" control. System back goes back in the tool first, then to Home. Leaving
   pauses the clock and the audio.
6. A 2-minute warning in the bar. A time's-up overlay with Home and "Parent: add 15 minutes" (behind the PIN,
   today only). The "Ask a parent to turn this on" screen. The "Needs internet" screen with Try again and Home.
7. Host confinement. Links to another enabled tool switch tools. Every other link out goes through the PIN, then
   opens outside the app.
8. The parent area behind the PIN: Today and week minutes per tool; per-tool on/off, daily minutes and Tier-1
   settings; daily total; change PIN; an "About these limits" note (OS controls, and "Children and progress are
   managed in By Heart"); and the forgot-PIN explanation (reinstall). It locks when the parent leaves it or the
   app goes to the background. Wrong PINs get a growing delay.
9. Contract v1: By Heart (fixed child, guest allowed, library shown, sign-in behind `parentNeeded`, no pricing or
   Play text in the app) and Flashcards (lists open up to N, lock mix, activity for test scores and finished weeks,
   busy during a quiz). Story sites stay Tier 0.
10. CI workflow, README, device checklist, store and review notes. The existing Android apps stay untouched.

Out (later): schedules, "learning first", profiles, background audio, family account and PIN recovery by email,
stories Tier 1, Flashcards "test before moving on", progress backup through the bridge, landing-page changes.

## 2. Interfaces fixed in step 0

Step 0 writes these files and they are **frozen** for the parallel phase. A package that needs a change asks the
integrator and doesn't edit them itself. All paths are relative to `apps/family/`.

### 2.1 `lib/core/catalog.dart`

```dart
enum ToolId { byheart, flashcards, kidsstories, bedtimestories, storylibrary }

class ToolInfo {
  const ToolInfo({required this.id, required this.name, required this.hebrew, required this.tagline,
      required this.homeUrl, required this.defaultEnabled, required this.streams, required this.settingKeys});
  final ToolId id;
  final String name, hebrew, tagline;
  final Uri homeUrl;            // https://<host>/
  final bool defaultEnabled;    // storylibrary: false
  final bool streams;           // story tools: needs network every time
  final Set<String> settingKeys; // Tier-1 keys the parent area offers (byheart: deviceChild, guestAllowed, libraryShown; flashcards: listsOpenUpTo, lockMix)
  String get host => homeUrl.host;
  String get origin => 'https://$host';
}

const int catalogVersion = 1;
const List<ToolInfo> catalog = [/* 5 entries, hosts as in 02-technical.md §5.2 */];
ToolInfo toolInfo(ToolId id);
ToolId? toolForHost(String host);
/// https only. torahlearningtools.com /privacy(.html), /delete-account(.html).
bool isInAppPage(Uri uri);
const Set<String> allowedSubframeHosts = {'challenges.cloudflare.com'};
```

### 2.2 `lib/core/settings.dart`

```dart
class ByHeartPrefs { final String? fixedChildId; final bool guestAllowed; final bool libraryShown; /* defaults: null, true, true */ }
class FlashcardsPrefs { final int? listsOpenUpTo; final bool lockMix; /* defaults: null, false */ }

class ToolSettings { final bool enabled; final int? dailyMinutes; final Map<String, Object?> prefs; }
class ProfileSettings { final int? dailyTotalMinutes; final Map<ToolId, ToolSettings> tools; }
class FamilySettings {
  final int schema;            // 1
  final int catalogVersion;
  final bool setupDone;
  final ProfileSettings profile; // stored under profiles.default
  final List<ToolId> newToolsNotice;
  factory FamilySettings.initial();                 // catalog defaults, setupDone false
  FamilySettings withCatalogUpgrade();              // missing tools → enabled:false + notice when setupDone
  ByHeartPrefs get byHeart; FlashcardsPrefs get flashcards;
  Map<String, Object?> toJson(); factory FamilySettings.fromJson(Map<String, Object?> j);
  // copyWith helpers…
}

abstract interface class SettingsStore {
  FamilySettings get current;
  Stream<FamilySettings> get changes; // emits after save
  Future<void> load();
  Future<void> save(FamilySettings next);
}
```

### 2.3 `lib/core/time.dart`

```dart
abstract interface class TimeSource { DateTime wallNow(); Duration monotonic(); }

class TimeState { final int? secondsLeft; final bool warning; final bool exhausted; } // null = unlimited

sealed class TimeEvent { final ToolId tool; }
final class TimeWarning extends TimeEvent {}   // crossed 120 s left
final class TimeExpired extends TimeEvent {}   // reached 0

class DayUsage { final String day; final Map<ToolId, int> seconds; final int totalSeconds; }

abstract interface class TimeEngine {
  Future<void> load();
  void startCounting(ToolId tool); // tool visible AND app resumed
  void stopCounting();             // persists
  TimeState stateFor(ToolId tool);
  Stream<TimeEvent> get events;
  Stream<void> get ticks;          // UI refresh, once a second while counting
  Future<void> addBonus(ToolId tool, Duration extra); // to whichever limit is exhausted
  DayUsage today();
  List<DayUsage> lastDays(int n);  // for the week summary
  void applyServerTime(DateTime serverNow); // from ServerClock
}
```

### 2.4 `lib/core/parent_auth.dart` (pluggable, see `04-parent-auth.md`)

```dart
sealed class PinCheck {}
final class PinOk extends PinCheck {}
final class PinWrong extends PinCheck { final Duration wait; }   // wait before the next try (may be zero)
final class PinWaiting extends PinCheck { final Duration wait; } // tried during a delay

class ParentAuthCapabilities { final bool canRecoverByEmail; final bool sendsChangeNotices; } // local: false, false

abstract interface class ParentAuth {
  ParentAuthCapabilities get capabilities;
  Future<bool> isSetUp();
  Future<void> setUp(String pin);       // first launch only
  Future<PinCheck> check(String pin);
  Future<Duration> waitRemaining();
  Future<void> changePin(String newPin); // caller has just unlocked
  Future<void> wipe();                   // tests and first-run cleanup
}

/// Shows the PIN pad over the current screen; true when unlocked. Used by the shell for links out, add time, parentNeeded.
abstract interface class ParentGate { Future<bool> unlock(BuildContext context, {required String reason}); }

bool isWeakPin(String pin); // all same digit, 1234, 4321, 0000… (same rule as By Heart's weakPin)
```

### 2.5 `lib/core/reports.dart` (what tools told the shell: display only)

```dart
class ActivityEntry { final ToolId tool; final String kind; final String text; final DateTime at; }
class ReportedChild { final String id; final String name; }

abstract interface class ToolReports {
  Future<void> load();
  void recordReady(ToolId tool, int contract, Set<String> supports);
  Set<String>? supportedKeys(ToolId tool); // null = never said ready
  void recordActivity(ActivityEntry e);    // keeps today's + 7 days
  List<ActivityEntry> recent(ToolId tool);
  void recordByHeartChildren(List<ReportedChild> children);
  List<ReportedChild> get byHeartChildren;
}
```

### 2.6 `lib/core/contract.dart` (the Dart mirror of `contract/tlt-family.ts`)

```dart
const int contractVersion = 1;
/// JSON for the injected global's static part: {contract, shell:{platform,version}, tool, settings}.
Map<String, Object?> initPayload(ToolId tool, FamilySettings s, {required String platform, required String version});
Map<String, Object?> settingsPayload(ToolId tool, FamilySettings s); // exactly the TS ToolSettingsMap[tool]
sealed class ToShell { static ToShell? parse(String json); } // Ready, Activity, Busy, ParentNeeded, Children, ShellMedia; null if invalid
Map<String, Object?> fromShellTime(TimeState t); Map<String, Object?> fromShellStopping();
Map<String, Object?> fromShellParentResult(bool ok); Map<String, Object?> fromShellAttached();
```

`ShellMedia` is the internal `{__shell:"media", playing}` message.

### 2.7 `lib/services.dart` (composition root for services)

```dart
class Services {
  Services({required this.settings, required this.time, required this.auth, required this.gate,
      required this.reports, required this.timeSource});
  final SettingsStore settings; final TimeEngine time; final ParentAuth auth; final ParentGate gate;
  final ToolReports reports; final TimeSource timeSource;
  static Future<Services> production(); // builds package B's implementations, loads them
}
```

### 2.8 Plugin API: `packages/tlt_webview_bridge/lib/tlt_webview_bridge.dart`

```dart
class BridgeMessage { final String origin; final bool isMainFrame; final String data; }
enum BridgeMode { documentStart, fallback } // fallback: caller must runJavaScript(script) on each onPageStarted

abstract final class TltWebViewBridge {
  /// Call after creating the controller and BEFORE loadRequest. `script` runs at document start in main frames of
  /// `allowedOrigins` (e.g. {'https://chederflashcards.torahlearningtools.com'}). Page JS posts via the global
  /// `tltFamilyNative.postMessage(string)` (Android) / `webkit.messageHandlers.tltFamily.postMessage(string)` (iOS);
  /// messages from other origins or subframes are dropped natively.
  static Future<BridgeMode> install(WebViewController controller,
      {required String script, required Set<String> allowedOrigins, required void Function(BridgeMessage) onMessage});
  static Future<void> uninstall(WebViewController controller);
  static Future<void> setKeepScreenOn(bool on);
}
```

### 2.9 Shell widgets used across packages

- `lib/parent/setup_flow.dart`: `SetupFlow({required Services services, required VoidCallback onDone})` (package B)
- `lib/parent/parent_area.dart`: `ParentArea({required Services services, required VoidCallback onExit, required void Function(ToolId) onOpenTool})` (package B)
- `lib/shell/app.dart`: `FamilyApp({required Services services})` (package A). `lib/main.dart` calls
  `runApp(FamilyApp(services: await Services.production()))`.

## 3. Step 0: scaffold (one agent, before anything else; about half a day)

1. `flutter create --org com.torahlearningtools --project-name tlt_family --platforms android,ios apps/family`
   (SDK `/opt/flutter-sdk/flutter/bin/flutter`, 3.50.1). Set the Android `namespace`/`applicationId` and the iOS
   `PRODUCT_BUNDLE_IDENTIFIER` (Runner and RunnerTests) to `com.torahlearningtools.family`. Add the debug
   `applicationIdSuffix = ".debug"`. Add the upload-key `signingConfigs` read from `ANDROID_KEYSTORE_PATH`,
   `ANDROID_KEYSTORE_PASSWORD` and `ANDROID_KEY_ALIAS` (copy the pattern in `apps/android/app/build.gradle.kts`).
   Set `minSdk 24` and `targetSdk 36`. Set the iOS deployment target to 15.0.
2. `flutter create --template=plugin --platforms android,ios -a kotlin -i swift --org com.torahlearningtools
   --project-name tlt_webview_bridge apps/family/packages/tlt_webview_bridge`. Replace its Dart API with §2.8,
   with stub bodies that throw `UnimplementedError`. Delete the example app.
3. `pubspec.yaml` dependencies: `webview_flutter: ^4.14.1`, `webview_flutter_android: ^4.14.1`,
   `webview_flutter_wkwebview: ^3.27.2`, `shared_preferences: ^2.5.6`, `flutter_secure_storage: ^11.2.0`,
   `url_launcher: ^6.3.3`, `crypto: ^3.0.8`, `tlt_webview_bridge: {path: packages/tlt_webview_bridge}`. Dev:
   `fake_async`, `flutter_lints`. Keep the template's `material_ui`.
4. Write every file in §2, plus stub implementation files with fixed class names and constructors that throw
   `UnimplementedError`: `lib/settings/prefs_settings_store.dart` (`PrefsSettingsStore`),
   `lib/time/time_engine_impl.dart` (`TimeEngineImpl(TimeSource, SharedPreferencesAsync)`),
   `lib/time/system_time_source.dart` (`SystemTimeSource`), `lib/time/server_clock.dart`
   (`ServerClock.check(): Future<DateTime?>`), `lib/auth/local_pin_parent_auth.dart`
   (`LocalPinParentAuth(FlutterSecureStorage, SharedPreferencesAsync)`), `lib/auth/pin_pad_gate.dart`
   (`PinPadGate(ParentAuth)`), `lib/reports/prefs_tool_reports.dart` (`PrefsToolReports`), and the §2.9 widgets
   as placeholders. Implement `catalog.dart`, `settings.dart` (models and JSON) and `contract.dart` fully. They are
   small and everyone depends on them.
5. Write `contract/tlt-family.ts` exactly as in `02-technical.md` §3.2, and golden fixtures in
   `contract/fixtures/` (`init-byheart.json`, `init-flashcards.json`, `to-shell-*.json`, `from-shell-*.json`).
6. Tests: `test/core/contract_test.dart` (fixtures round-trip, invalid messages give null) and
   `test/core/settings_test.dart` (initial, JSON round-trip, catalog upgrade adds tools off).
7. Done when `flutter analyze` is clean, `flutter test` passes and `flutter build apk --debug` succeeds in
   `apps/family`. Commit on a branch `family/step0`. Every package branches from that commit.

## 4. Work packages (parallel, disjoint files)

Each package owns only the files listed. Files from step 0 that a package "owns" may be rewritten by it. §2's
interface files may not be. Use `flutter` from `/opt/flutter-sdk/flutter/bin` and set
`ANDROID_HOME=/opt/android-sdk`. If Maven Central answers 429, retry the build.

### A. Shell core: WebView host, launcher, tool screen, native bridge

**Owns:** `lib/shell/**`, `lib/main.dart`, `packages/tlt_webview_bridge/**`, `android/**`, and `ios/**` except
`ios/ExportOptions.plist`, plus `test/shell/**`.

Build:

- **Plugin (Kotlin).** Get the `android.webkit.WebView` through
  `WebViewFlutterAndroidExternalApi.getWebView(binding, id)`, with the id from
  `(controller.platform as AndroidWebViewController).webViewIdentifier`. Then call
  `WebViewCompat.addDocumentStartJavaScript(view, script, allowedOrigins)` and
  `addWebMessageListener(view, "tltFamilyNative", allowedOrigins, listener)`, forwarding only main-frame messages
  over a `MethodChannel`. Gate on `WebViewFeature.isFeatureSupported`, and return `fallback` when unsupported.
  Add `implementation("androidx.webkit:webkit:1.15.0")`. The plugin's pubspec depends on `webview_flutter_android`,
  and Flutter wires plugin-to-plugin Gradle dependencies. If that doesn't compile, look up
  `io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi` by reflection instead.
  `setKeepScreenOn` uses `ActivityAware` and `FLAG_KEEP_SCREEN_ON`.
- **Plugin (Swift).** Get the `WKWebView` through `NSClassFromString("FWFWebViewFlutterWKWebViewExternalAPI")` and
  `webViewForIdentifier:withPluginRegistrar:` (a runtime lookup, so there is no build dependency on the other pod
  or SPM package). Add a `WKUserScript(.atDocumentStart, forMainFrameOnly: true)` and a `WKScriptMessageHandler`
  named `tltFamily` that checks `frameInfo.isMainFrame` and `securityOrigin`. Never call `removeAllUserScripts`.
  `setKeepScreenOn` uses `UIApplication.shared.isIdleTimerDisabled`.
- **`lib/shell/injected_script.dart`:** builds the document-start JS from `initPayload`. It defines the frozen
  `window.TLTFamily` (with `post`, which picks the Android or iOS channel), `__tltFamilyPush`,
  `__tltFamilyPausePlayback`, and the capture-phase media observer. It checks `location.origin` before defining
  anything, and dispatches `{type:"attached"}` when it runs late (fallback mode).
- **`lib/shell/nav_policy.dart`:** a pure function `NavDecision decide(Uri url, {required bool isMainFrame, required
  ToolId current, required Set<ToolId> enabled})`. The results are `allow`, `switchTo(tool)`, `blocked(tool)` and
  `external(url)`, following `02-technical.md` §3.4.
- **`lib/shell/tool_view.dart`:** creates the controller with the iOS creation params (inline media, no user-action
  media types, `limitsNavigationsToAppBoundDomains: true`), Android `setMediaPlaybackRequiresUserGesture(false)`,
  debugging only in debug builds, and the UA suffix. It installs the bridge **before** `loadRequest`. It also
  handles messages (`ready`/`activity`/`children` → `ToolReports`, `busy` → grace, `parentNeeded` → `ParentGate`
  → `parentResult`, media → keep-awake), pushes time on page finish, URL change and every 60 s, keeps
  `everLoaded`, and runs the offline screen and the back handling (`PopScope`, `canGoBack`).
- **`lib/shell/app.dart`:** routing. Setup when `!setupDone`, then Home, tool, parent area. Lifecycle (time engine
  start and stop, pause playback on background). Only the last opened tool keeps a live WebView. The tool's
  WebView is disposed when that tool's settings change (listen to `SettingsStore.changes`).
- **`lib/shell/home.dart`:** tiles, remaining time, Parents button, and the one-tool cold-start auto-open.
- **Overlays:** time's up (with add 15 min through `ParentGate` and `TimeEngine.addBonus`), blocked, and offline.
  Links out go through `ParentGate`, then `url_launcher` in `externalApplication` mode.
- **Platform config:** `android:allowBackup="false"`, the INTERNET permission in the **main** manifest, label "Torah
  Learning Tools", icons (from the landing page artwork). iOS `Info.plist`: `WKAppBoundDomains` (5 tool hosts,
  `torahlearningtools.com`, `challenges.cloudflare.com`), display name, portrait plus landscape on iPad.
  `ios/Runner/PrivacyInfo.xcprivacy`.

**Acceptance:** `flutter analyze` is clean. `flutter test test/shell` passes. `flutter build apk --debug` passes,
which compiles the Kotlin plugin. With fakes for the services, the app shows setup, then Home, then a tool. The
Swift code is reviewed but compiled only on CI (§6).

**Tests:**

- `nav_policy_test.dart`: a URL table covering own host, other enabled tool, other disabled tool, legal page,
  external, `mailto:`, a Turnstile subframe, and other subframes.
- `injected_script_test.dart`: the script embeds valid JSON, contains the origin check, and has no `${`
  interpolation of untrusted strings. All values go through `jsonEncode`.
- Widget tests with a fake `ToolHost` (the WebView behind an interface inside `lib/shell/`): home tiles and hidden
  tools, single-tool auto-open, the bar's time label and warning, the time's-up overlay on a `TimeExpired`, add
  time calling the gate and then `addBonus`, back to Home, and the blocked screen on `switchTo` of a disabled tool.
- Plugin Dart unit test with a mocked `MethodChannel`.

### B. Parent area, PIN, settings store, time engine, reports

**Owns:** `lib/parent/**`, `lib/auth/**`, `lib/settings/**`, `lib/time/**`, `lib/reports/**`, `lib/services.dart`
(body only), `test/parent/**`, `test/auth/**`, `test/settings/**`, `test/time/**`, `test/reports/**`.

Build:

- **`LocalPinParentAuth`:** PBKDF2-HMAC-SHA256 with 60 000 iterations, a 16-byte `Random.secure()` salt and a
  constant-time compare, in `flutter_secure_storage`. Wrong tries get a delay of 0, 0, 0, then 30 s, 1 min, 2 min,
  5 min, and 15 min after that. The deadline is stored with the never-backwards rule. **First-run wipe:** if the
  `shared_preferences` flag `family.v1.installed` is missing, call `wipe()` on the secure storage, then set the
  flag.
- **`PinPadGate`:** a modal PIN pad that shows the wait countdown and the forgot-PIN text ("Reinstalling the app
  clears the PIN, the settings and the progress on this device"). Big digits, and no system keyboard.
- **`PrefsSettingsStore`** (`family.v1.settings`), with `withCatalogUpgrade()` on load.
- **`TimeEngineImpl`:** follows `02-technical.md` §4 exactly. 1 s ticks, deltas capped at 2 s, the day is the date of
  wall − 4 h, never backwards (`maxWallSeen`), server offset, bonus, per-tool and total limits, persistence every
  10 ticks and on stop, 14 days kept. `SystemTimeSource` uses `Stopwatch` for monotonic time.
  `ServerClock.check()` sends a HEAD to `https://torahlearningtools.com/` and parses `Date`, with a 5 s timeout and
  null on failure. It runs on launch and on resume.
- **`PrefsToolReports`.**
- **`SetupFlow`:** adult check, PIN twice with `isWeakPin` refused, tool switches with the catalog defaults, done.
- **`ParentArea`:**
  - Today: minutes per tool today and this week, and recent activity.
  - Tools: switch, minutes (none/10/15/20/30/45/60/90), and a per-tool settings page. By Heart's fixed child picks
    from `ToolReports.byHeartChildren`, or shows "Open By Heart and sign in first". Flashcards gets "Lists open:
    all / up to 1…8" and the lock-mix switch. A key missing from `supportedKeys` shows "this tool does not support
    that setting yet".
  - Daily total, Change PIN, About, and the new-tools notice.
  - It locks on `onExit` and when lifecycle leaves `resumed`.

**Acceptance:** analyze is clean. All B tests pass. The setup and parent area run with a fake `TimeEngine`/reports
where needed.

**Tests:**

- `time_engine_test.dart` (`fake_async` plus a fake `TimeSource`):
  - counting only between start and stop;
  - a 30 s gap counted as 2 s;
  - a session across 04:00 split between two days;
  - the clock set back 1 day giving the same day;
  - the clock set forward then back;
  - the server offset correcting the day;
  - per-tool versus total limits and `secondsLeft = min`;
  - warning at 120 s and expiry at 0 emitted exactly once;
  - add bonus to the exhausted limit(s);
  - persistence round-trip and pruning.
- `local_pin_parent_auth_test.dart` (in-memory fake of the storage interfaces): hash plus salt stored and the PIN
  never stored, a correct check, the backoff schedule, waiting during a delay, the first-run wipe, `changePin`.
- `settings_store_test.dart`.
- Widget tests: the setup flow happy path and weak PIN; the PIN pad wrong-then-wait; the parent area toggling a
  tool and setting minutes (saved through the store); "not supported yet" shown for an unsupported key; locking
  on a lifecycle pause.

### C. Web side: contract in By Heart and Flashcards

**Owns:** `apps/cheder-flashcards/src/family/**`, `apps/cheder-flashcards/tests/family.test.ts`, edits to
`apps/cheder-flashcards/src/main.ts`, `apps/baalpeh/src/family/**`, `apps/baalpeh/tests/family.test.ts`, and edits
to `apps/baalpeh/src/{App.tsx,LearningApp.tsx,GuestApp.tsx,guest.ts,auth/Login.tsx,screens/Profiles.tsx,components/Licenses.tsx,parent/ParentSettings.tsx}`.
Read `apps/cheder-flashcards/CLAUDE.md` first.

Build:

- **Contract copies.** Copy `apps/family/contract/tlt-family.ts` byte-for-byte to `src/family/contract.ts` in both
  apps. `src/family/family.ts` holds the app's reader: settings with defaults, `post` helpers, and event
  subscriptions. It is a no-op outside the shell.
- **Flashcards:**
  - Weeks and list tests with `list > listsOpenUpTo` render as locked ("🔒 Not open yet", with no Learn, Test or
    All buttons).
  - `lockMix` hides "🔀 New mix".
  - `ready` with `supports: ["listsOpenUpTo","lockMix"]` at boot.
  - `activity` after `recordScore` (kind "test", "List 3 ב test, 11/12") and after `markLearned` (kind "lesson").
  - `busy` true while `runQuiz` is active, false on leaving it.
- **By Heart:**
  - `ready` with `supports: ["deviceChild","guestAllowed","libraryShown"]`. Post `children` (id and name) after
    each sync that changes the profile list.
  - `guestAllowed: false` hides every guest entry (`GuestOption`, the Profiles guest tiles, the locked-sheet guest
    and Home), and makes `bootRoute` ignore a stored guest flag.
  - `libraryShown: false` provides a `null` `OpenLibraryContext`, since every entry is already conditional on it.
    `/library` paths open the normal shell.
  - `deviceChild fixed` skips `Profiles` and opens that child's Home, with no way back to the picker. If the child
    isn't in the synced account, a screen says "This device is set up for a child who isn't in this account. Ask a
    parent." and keeps the "Parent? Sign in as parent" link.
  - In the shell, **every sign-in form** (learner and parent) first posts `parentNeeded{reason:"signIn"}` and shows
    "Ask a grown-up to sign in". The form, and with it Turnstile, renders only after `parentResult{ok:true}`.
  - `PricingNote` and `AndroidAppSection` are hidden in the shell. `inAndroidApp` stays as it is.
- Outside the shell both apps behave exactly as today.

**Acceptance:** `npm ci && npm test && npm run build` pass in both apps. By Heart's `npm run typecheck` passes.
Flashcards' Playwright e2e passes (`npx playwright test` after the build). The contract copies are byte-identical
to the canonical file.

**Tests:**

- Vitest with a fake `window.TLTFamily`. Flashcards needs a DOM environment such as `happy-dom` or `jsdom` (a new dev
  dependency). Alternatively, keep the decisions in pure functions like `isListOpen(list, prefs)` and
  `visibleEntries(prefs)` and test those. The pure-function route is preferred and keeps the dependencies unchanged.
- Cover: missing global gives defaults; wrong tool or contract gives null; `onTLTFamily` with a late `attached`
  event; the lock and mix rules; By Heart's guest, library and fixed-child decisions (`bootRoute` with guest
  disallowed); and sign-in gating state.

### D. CI, docs, store notes

**Owns:** `.github/workflows/family.yml`, `apps/family/README.md`, `apps/family/docs/**`
(`device-checklist.md`, `release-setup.md`), `apps/family/metadata/**` (Play listing text, App Store text,
review notes), `apps/family/tool/check_contract_copies.sh`, `apps/family/ios/ExportOptions.plist`, edits to the
root `CLAUDE.md` (one `apps/family` line plus the contract-copy rule), and a family-app paragraph in
`apps/home/public/privacy.html`.

Build:

- **The workflow, per `02-technical.md` §7.**
  - `test` job on PR and push. Path filter: `apps/family/**`, the workflow file and both contract copies. Steps:
    format, analyze, test (app and plugin), the copy check, and an APK debug build.
  - `android` publish job: `workflow_dispatch` only, `environment: production`, main-only upload, inputs as in
    `android.yml`, the existing upload-key secrets, versionCode = run number.
  - `ios` job: `workflow_dispatch` only, `macos-26`, a temporary keychain, `flutter build ipa`, and a TestFlight
    upload with the API key. The upload step is skipped unless on main.
- **`release-setup.md`:** the owner's one-time steps.
  - Play: create the app, first upload as draft, target audience 6–8 and 9–12, Data safety as in `02` §6.
  - Apple: create the App ID, App Store Connect record, distribution certificate, profile and API key. List each
    secret name. Kids Category 6–8. Privacy label answers. Age rating.
- **`device-checklist.md`:** each item from `02` §7 "needs a device", written as a step and its expected result.
- **Metadata:** listing text and review notes (a demo PIN and a By Heart test account placeholder, plus the 4.2
  argument from `01` §7).

**Acceptance:**

- `actionlint` passes on the workflow, if it's available: `go run github.com/rhysd/actionlint/cmd/actionlint@latest`.
- The copy check script exits 0 on identical files and 1 on a difference. Test it in a temporary directory.
- The workflow's `test` job commands run green locally in `apps/family` once A and B have merged. Until then,
  against step 0.

## 5. Ownership map (no file in two packages)

| Path | Owner |
|---|---|
| `lib/core/**`, `contract/**`, `test/core/**`, `pubspec.yaml` | step 0 (frozen; the integrator changes them) |
| `lib/shell/**`, `lib/main.dart`, `packages/**`, `android/**`, `ios/**` (except ExportOptions), `test/shell/**` | A |
| `lib/parent/**`, `lib/auth/**`, `lib/settings/**`, `lib/time/**`, `lib/reports/**`, `lib/services.dart`, their tests | B |
| `apps/cheder-flashcards/**`, `apps/baalpeh/**` (the listed files) | C |
| workflow, README, `apps/family/docs/**`, metadata, `tool/**`, `ios/ExportOptions.plist`, root `CLAUDE.md`, privacy page | D |

A needs a dependency that isn't in step 0's pubspec? Ask the integrator rather than editing `pubspec.yaml`. Expect
none: the plugin's own pubspec belongs to A.

## 6. Integration and verification (one agent, after A–D merge)

1. Merge the branches. Wire `Services.production()` and `FamilyApp`. Fix interface drift, and remove the stubs that
   are still present.
2. In `apps/family`: `dart format --set-exit-if-changed .`, `flutter analyze`, `flutter test`, the plugin's
   `flutter test`, `tool/check_contract_copies.sh`, and `flutter build apk --debug`. Then `flutter build appbundle`
   unsigned, to check R8 and minify with the plugin.
3. In each web app: `npm ci && npm test && npm run build`, plus By Heart's `npm run typecheck`, plus Flashcards' e2e.
4. Contract end to end without a device: a Dart test feeds `injected_script.dart`'s output and the fixture
   messages into a Node script. It evaluates the script against a stub `window`/`location` and checks that
   `getTLTFamily("flashcards")` from the TS copy returns the expected settings. Run it with `node` from Flutter's
   test via `Process.run`, or as a CI step.
5. Trigger the `ios` job on a branch with upload unticked (or a `--no-codesign` build) on `macos-26` to compile the
   Swift plugin. This is the first time iOS code compiles.
6. Owner or device pass: run `apps/family/docs/device-checklist.md` on one iPhone or iPad and one Android device.
   Most important: offline By Heart and Flashcards on iOS (App-Bound Domains), document-start settings applied
   before first paint, Bedtime Stories auto-advance and keep-awake, Turnstile only after the PIN, and the keychain
   wipe after reinstall.
7. **Early App Review probe:** a TestFlight external-testing build plus a Kids Category submission as soon as steps
   5–6 pass. It can go before the web-side changes are deployed, to surface 4.2 or 1.3 objections early
   (`01-concept.md` §7).
8. Deploy the web changes through their existing workflows. They are inert outside the shell, so they are safe to
   ship before the app.

## 7. Later packages (not v1; interfaces already allow them)

- **`AccountParentAuth`** implementing `ParentAuth` with email recovery and "PIN changed" notices, per
  `04-parent-auth.md`. It adds `capabilities.canRecoverByEmail`. The UI reads the capabilities to show
  "Forgot PIN? Email me".
- Background audio for Bedtime Stories, profiles (`profiles` map plus per-profile WebView data stores), stories Tier
  1, a progress backup message, and "learning first" rules on top of `TimeEngine.lastDays`.
