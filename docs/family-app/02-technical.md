# Family app: technical decisions

Status: decided by the technical lead, 2026-12-03. Builds on `01-concept.md`, which is authoritative on product
scope. Parent sign-in and recovery are being decided separately in `04-parent-auth.md`. This document fixes only the
interface that decision plugs into (§5.4).

## 0. Decisions at a glance

| Topic | Decision |
|---|---|
| Framework | **Flutter** (3.50.1 stable, Dart 3.14), one codebase for iOS and Android, in `apps/family`. |
| Native code | One small in-repo plugin, `apps/family/packages/tlt_webview_bridge` (Kotlin and Swift, roughly 150 lines each). It adds a document-start script, an origin-checked message channel and a keep-screen-on flag to the WebView that `webview_flutter` creates. Everything else is Dart. |
| WebView | **`webview_flutter` 4.14.x** (first-party). Not `flutter_inappwebview`: its last stable release (6.1.5) is two years old, and the App Store fix for Flutter 3.35+ exists only in a beta. |
| Contract transport | **A frozen `window.TLTFamily` global, injected at document start** by the native plugin. The page sends messages with `TLTFamily.post()`, and the shell sends `tltfamily` DOM events. A UA suffix is only a hint. No query parameters, cookies or headers. |
| Settings lifetime | Each tool WebView gets a snapshot of its settings when it is created. Changing settings in the parent area disposes the tool's WebView, so the next open gets fresh settings. |
| Time | Count foreground seconds of the visible tool using a monotonic clock, in 1 s ticks capped at 2 s each. The day is the local date of (wall time − 4 h). The day never moves backwards. When online, the shell checks the device clock against our own server's `Date` header. Usage is stored in `shared_preferences`. |
| Parent auth | As decided in `04-parent-auth.md`: **a local 4-digit PIN plus an optional parent email linked to the device**. Emailed 6-digit codes recover the PIN and send change notices. They are served by the baalpeh Worker under `/api/family/v1` (migration 0009). The app codes against the `ParentAuth`/`FamilyApi` interfaces in 04 §7.4. |
| PIN | PBKDF2-HMAC-SHA256 through `package:cryptography`, 50 000 iterations (§4), a 16-byte salt, the input `"family-pin:"+installId+":"+pin`. Stored in `flutter_secure_storage`, which is wiped on a fresh install (the iOS Keychain survives uninstall). Excluded from Android backup and device transfer. Wrong tries: no delay for 1–4, then 30 s, 1 min, 5 min, 15 min, then 1 h. |
| iOS offline | **App-Bound Domains** (`WKAppBoundDomains` plus `limitsNavigationsToAppBoundDomains: true`). Without them, service workers, and with them the offline tools, do not work in WKWebView. Two entries, the registrable domains `torahlearningtools.com` and `shaarhayichudresources.com`, which cover every subdomain (WebKit keeps only registrable domains). Confirm on a device (§8, gotcha 1). |
| Stores | Kids Category (ages 6–8) on iOS and the Families policy on Play. Submit an early TestFlight build to test guideline 4.2. **No third-party script in the app**: By Heart's sign-in in the shell skips Turnstile and uses a rate-limited tokenless lane (§6). |
| IDs | `com.torahlearningtools.family` on both platforms. The debug Android build uses the suffix `.debug`. |

## 1. Framework

**Flutter.** The owner knows it, and the native surface we need is small: a launcher, a parent area, timers and
storage, plus one WebView. Research found no blocker.

- `webview_flutter` 4.14.1 resolves against the local SDK (Flutter 3.50.1, Dart 3.14). I checked this with
  `flutter pub add` in a scratch project, together with `flutter_secure_storage` 11.2.0, `shared_preferences`
  2.5.6, `cryptography` 2.9.0 and `http` 1.6.0. It supports Android SDK 24+ and iOS 13+
  ([pub.dev](https://pub.dev/packages/webview_flutter)).
- The one gap is a document-start user script, which neither the app-facing API nor the platform controllers expose
  ([AndroidWebViewController](https://pub.dev/documentation/webview_flutter_android/latest/webview_flutter_android/AndroidWebViewController-class.html),
  [WebKitWebViewController](https://pub.dev/documentation/webview_flutter_wkwebview/latest/webview_flutter_wkwebview/WebKitWebViewController-class.html)).
  Both platform packages publish a stable **external native API** that returns the underlying view:
  `WebViewFlutterAndroidExternalApi.getWebView(binding, id)` and
  `FWFWebViewFlutterWKWebViewExternalAPI.webView(forIdentifier:withPluginRegistrar:)`. Both follow the
  package's semver for breaking changes (from the 4.14.1 / 3.27.2 sources in the pub cache). Our plugin uses those to
  call the native APIs directly:
  - Android: `WebViewCompat.addDocumentStartJavaScript(webView, script, allowedOriginRules)` and
    `WebViewCompat.addWebMessageListener(...)`. Both are in `androidx.webkit`, which `webview_flutter_android`
    already depends on (1.15.0). They are gated by `WebViewFeature.DOCUMENT_START_SCRIPT` / `WEB_MESSAGE_LISTENER`.
    The script "will be executed in any frame whose origin matches `allowedOriginRules` when the document begins to
    load", and the listener reports `sourceOrigin` and `isMainFrame`
    ([WebViewCompat](https://developer.android.com/reference/androidx/webkit/WebViewCompat)).
  - iOS: `WKUserScript(source:, injectionTime: .atDocumentStart, forMainFrameOnly: true)` and a
    `WKScriptMessageHandler`, whose `WKScriptMessage.frameInfo` gives `isMainFrame` and `securityOrigin`.
- **Rejected: two native apps.** That means twice the UI, the time engine and the tests for the same five screens,
  and the owner doesn't write Swift.
- **Rejected: a thin native shell with a web-built launcher and parent area.** The parent area and time-limit
  screens must be native for the 4.2 case (`01-concept.md` §7) and to stay trustworthy offline.

## 2. WebView package

| | `webview_flutter` 4.14.1 | `flutter_inappwebview` |
|---|---|---|
| Maintainer and cadence | Flutter team. 4.14.1 was 4 months ago, 4.14.0 5 months ago ([versions](https://pub.dev/packages/webview_flutter/versions)). | One maintainer. The latest stable, 6.1.5, is about 2 years old. 6.2.0-beta.3 (10 months ago) is the only build with Dart ≥3.8 ([versions](https://pub.dev/packages/flutter_inappwebview/versions)). |
| Works with Flutter 3.50 | Yes (resolved here). | Resolves, but the iOS **"Guideline 2.5.1" App Store rejection with Flutter 3.35+** (#2754) is fixed only in 6.2.0-beta.3, and so is AGP 9 support ([changelog](https://pub.dev/packages/flutter_inappwebview/versions/6.2.0-beta.3/changelog)). |
| JS → native | `addJavaScriptChannel`. On Android it is `addJavascriptInterface`, which **every frame and origin** sees. On iOS it is a user script with `isForMainFrameOnly: false`. No source origin is reported. **We use our plugin's origin-checked listener instead.** | `addJavaScriptHandler`, with origin allowlists from 6.2.0-beta.1. |
| Native → JS | `runJavaScript` | `evaluateJavascript` |
| Document-start script | **No.** Our plugin adds it (§1). | `UserScript(AT_DOCUMENT_START)`. On Android it is only guaranteed when `DOCUMENT_START_SCRIPT` is supported ([docs](https://inappwebview.dev/docs/webview/javascript/user-scripts)), which is the same native API. |
| Cookies | `WebViewCookieManager.setCookie` (must be called before `loadRequest`) | `CookieManager` |
| Navigation interception | `NavigationDelegate.onNavigationRequest(url, isMainFrame)` → `prevent`, plus `onUrlChange` for SPA pushState. | `shouldOverrideUrlLoading` |
| iOS media | `WebKitWebViewControllerCreationParams(allowsInlineMediaPlayback, mediaTypesRequiringUserAction, limitsNavigationsToAppBoundDomains)` | the same settings |
| Android media | `setMediaPlaybackRequiresUserGesture(false)` | the same |
| Back | `canGoBack/goBack`. iOS swipe: `setAllowsBackForwardNavigationGestures`. | the same |
| Storage | The default persistent data store on both. | the same |

**Decision: `webview_flutter` plus our plugin.** A kids' app is reviewed again on every update (`01-concept.md`
§7), so it should not depend on a beta whose stable line fails review. The plugin is about 300 lines in total, but it
is also better than what either package offers: an origin allowlist and a main-frame-only check on both directions.

Settings we apply to every tool WebView:

- JavaScript unrestricted, DOM storage on (the default in `webview_flutter`), and `setAllowFileAccess(false)` /
  `setAllowContentAccess(false)` on Android.
- **Debugging off in release**: `setInspectable(kDebugMode)` on iOS and `enableDebugging(kDebugMode)` on Android.
  The child must not have devtools.
- iOS: `allowsInlineMediaPlayback: true`, `mediaTypesRequiringUserAction: {}`. Bedtime Stories plays track after
  track by itself, so the next `play()` must not need a fresh tap. Also `limitsNavigationsToAppBoundDomains: true`
  (§8 gotcha 1) and `setAllowsBackForwardNavigationGestures(true)`.
- Android: `setMediaPlaybackRequiresUserGesture(false)`.
- User agent: the platform default plus ` TorahLearningToolsFamily/<version>`. This is a hint only (§3.4).
- **Audio policy (v1):** audio plays only while the tool is on screen. Leaving the tool or backgrounding the app
  pauses every `<audio>`/`<video>` (through the shell's internal script, §3.5), and iOS already suspends a WKWebView
  in the background without the audio background mode. While media plays in a visible story tool, the shell keeps
  the screen awake through the plugin's `setKeepScreenOn` (`FLAG_KEEP_SCREEN_ON` /
  `UIApplication.isIdleTimerDisabled`), so Bedtime Stories doesn't stop when the screen would auto-lock.
  **Background audio with the screen off** is native audio (§3.6) for the story tools and the shiurim tools, behind the parent's `backgroundAudio` switch. The story and shiurim pages' own WebView media is paused whenever the tool is hidden. It needs `UIBackgroundModes: audio`, an `AVAudioSession`
  `.playback` category and an Android foreground media service, and it changes how time is counted.

## 3. Shell ↔ web contract

### 3.1 Transport: why an injected global

| Mechanism | First paint | SPA routing | Caching / SW | Verdict |
|---|---|---|---|---|
| **Document-start global** | Present before any page script, so a synchronous read works. The story sites already apply settings "before first paint" from localStorage in an inline script. | Survives pushState. A full navigation re-injects it. | No effect: the service worker-served HTML is unchanged. | **Primary** |
| Query parameter | Available, but only on the first URL. | Lost on the first internal navigation unless every link carries it. | Changes cache keys and Workbox precache matching. Leaks into history and shared links. | No |
| Cookie | `WKHTTPCookieStore.setCookie` is async, and a cookie set right before the first load is a known race. | OK | Sent to the server on every request. 4 KB. A cookie on `.torahlearningtools.com` would leak one tool's settings to every tool. | No |
| Request header | Only on requests the shell starts. JS can't read it. A page served by the service worker never sees it. | No | No | No |
| User-agent suffix | Synchronous, also seen by the server | OK | OK | **Hint only**: "maybe inside the shell" |

The plugin installs one script per WebView, restricted to the tool's origin (Android `allowedOriginRules`; on iOS
the script checks `location.origin` itself) and to the main frame. It defines:

- `window.TLTFamily`, a frozen object (the type is below) holding the tool's settings snapshot. The getters
  `time`/`busyAllowed` read shell-pushed state.
- `TLTFamily.post(msg)`, which serializes and calls the platform channel (Android: the `WebMessageListener` object
  `tltFamilyNative`; iOS: `webkit.messageHandlers.tltFamily`).
- The shell's internal media observer (§3.5).

**Fallback.** On an Android WebView without `DOCUMENT_START_SCRIPT` (Chromium ~90+ supports it; Play-updated
WebViews have it), the shell runs the same script from `onPageStarted` through `runJavaScript`. The script then
dispatches `tltfamily` with `{type:"attached"}`. Web code must therefore read the global **and** listen for the
event. The helper `onTLTFamily(cb)` below does both. Measure how often this path is hit on real devices and
remove it if never.

**Live updates** go the other way through `runJavaScript("window.__tltFamilyPush(<json>)")`. That internal function
updates the time state and dispatches `new CustomEvent("tltfamily", {detail})` on `window`. The shell pushes the
current time state after every `onPageFinished` and `onUrlChange`, and every 60 s while visible.

**Settings never change under a running page.** The snapshot is fixed when the WebView is created. Settings can only
change in the PIN-gated parent area, and the shell disposes that tool's WebView when they do. This avoids removing
and re-adding scripts on iOS: `removeAllUserScripts` would also remove `webview_flutter`'s own scripts.

### 3.2 Contract types

Canonical file: `apps/family/contract/tlt-family.ts`. Each web app keeps a byte-identical copy at
`src/family/contract.ts`, and CI checks that the copies match (`apps/family/tool/check_contract_copies.sh`). We use
copies because the repo has no npm workspaces, so nothing can be imported across apps. The Dart mirror is
`apps/family/lib/contract/contract.dart`. Version 1:

```ts
// tlt-family.ts — the family-app contract, version 1. Keep byte-identical copies in each web app.
// Strict TS; no runtime dependencies. Everything here is ADVISORY to the shell (see 02-technical.md §3.3).

export const TLT_FAMILY_CONTRACT = 1 as const;

export type ToolId =
  | "byheart"
  | "flashcards"
  | "kidsstories"
  | "bedtimestories"
  | "storylibrary"
  | "shiurim"
  | "shiurimexplore"
  | "shiurimcollections";

export interface ByHeartSettings {
  /** "ask": normal child picker. "fixed": skip the picker; only this child (By Heart child id) can learn here.
   *  The fixed child's Home keeps a discreet "Parent? Sign in as parent" (By Heart's own parent sign-in, which in
   *  the app asks for the native PIN through parentNeeded first; the native PIN alone never opens parent mode). */
  readonly deviceChild: { readonly kind: "ask" } | { readonly kind: "fixed"; readonly childId: string };
  readonly guestAllowed: boolean;
  readonly libraryShown: boolean;
}

export interface FlashcardsSettings {
  /** Highest Word List number that is open; null = all open. */
  readonly listsOpenUpTo: number | null;
  /** Hide "New mix" on list tests. */
  readonly lockMix: boolean;
}

/** Settings per tool. Tools with no Tier-1 support get an empty object. */
export interface ToolSettingsMap {
  readonly byheart: ByHeartSettings;
  readonly flashcards: FlashcardsSettings;
  readonly kidsstories: ShiurimSettings;
  readonly bedtimestories: ShiurimSettings;
  readonly storylibrary: ShiurimSettings;
  readonly shiurim: Readonly<Record<string, never>>;
  readonly shiurimexplore: Readonly<Record<string, never>>;
  readonly shiurimcollections: Readonly<Record<string, never>>;
}

export interface TimeState {
  /** null = no limit applies (neither the tool's nor the daily total). */
  readonly secondsLeft: number | null;
  /** True within the last 2 minutes. */
  readonly warning: boolean;
}

export interface TLTFamilyGlobal<T extends ToolId = ToolId> {
  readonly contract: typeof TLT_FAMILY_CONTRACT;
  readonly shell: { readonly platform: "ios" | "android"; readonly version: string };
  readonly tool: T;
  readonly settings: ToolSettingsMap[T];
  /** Latest pushed time state; null until the first push. */
  readonly time: TimeState | null;
  post(msg: ToShell): void;
}

/** Page → shell. Unknown types are ignored by the shell. */
export type ToShell =
  | { readonly type: "ready"; readonly contract: number; readonly supports: readonly string[] } // setting keys honored
  | { readonly type: "activity"; readonly text: string; readonly kind: "lesson" | "test" | "waiting" }
  | { readonly type: "busy"; readonly busy: boolean } // "not a good moment" (mid-test)
  | { readonly type: "parentNeeded"; readonly reason: "signIn" | "other" }
  | { readonly type: "children"; readonly children: readonly { readonly id: string; readonly name: string }[] }; // By Heart only

/** Shell → page, as `window` CustomEvent "tltfamily" with this as `detail`. */
export type FromShell =
  | { readonly type: "attached" } // late injection fallback (§3.1)
  | { readonly type: "time"; readonly time: TimeState }
  | { readonly type: "stopping" } // time's up screen goes up now; save
  | { readonly type: "parentResult"; readonly ok: boolean }; // answer to parentNeeded

declare global {
  interface Window {
    TLTFamily?: TLTFamilyGlobal;
  }
  interface WindowEventMap {
    tltfamily: CustomEvent<FromShell>;
  }
}

/** The global for `tool`, or null outside the app / for a different tool / an incompatible contract. */
export function getTLTFamily<T extends ToolId>(tool: T, w: Window = window): TLTFamilyGlobal<T> | null {
  const g = w.TLTFamily;
  if (!g || g.tool !== tool || g.contract !== TLT_FAMILY_CONTRACT) return null;
  return g as TLTFamilyGlobal<T>;
}

/** Calls `cb` once with the global, now (usual) or when the shell attaches late. Never outside the app. */
export function onTLTFamily<T extends ToolId>(tool: T, cb: (g: TLTFamilyGlobal<T>) => void, w: Window = window): void {
  const now = getTLTFamily(tool, w);
  if (now) return void cb(now);
  const onEvent = (e: CustomEvent<FromShell>): void => {
    if (e.detail.type !== "attached") return;
    const g = getTLTFamily(tool, w);
    if (g) { w.removeEventListener("tltfamily", onEvent); cb(g); }
  };
  w.addEventListener("tltfamily", onEvent);
}
```

**Versioning.** `contract` is an integer that changes only for breaking changes. Adding a setting key or a message
type is not breaking. A tool declares what it honors in `ready.supports`, for example
`["guestAllowed","libraryShown","deviceChild"]`. The parent area shows "this tool does not support that setting
yet" for any key the tool's last `ready` didn't list (`01-concept.md` §4.3). A tool that sees an unknown `contract`
behaves as Tier 0, the same as outside the app.

**Detection.** `getTLTFamily(tool) !== null` means "inside the shell". The UA suffix may be used to hide an
install-the-app banner, never to change behavior that matters.

**Tier 0.** A site that knows nothing ignores the global. The shell still enforces visibility, time, host confinement
and the link gate natively (§3.5), and the media observer works on any page.

### 3.3 What is trusted

- **Trusted by the web app, inside the app:** the global's settings. Only our signed shell can inject them, the
  WebView has no URL bar or devtools in release, and the child can't edit app storage. That is the concept's whole
  premise (`01-concept.md` §1).
- **Never trusted by a server:** the global and the UA suffix. Outside the app, anyone can define
  `window.TLTFamily` in a browser console or forge the UA. **No server may grant anything because a request "comes
  from the family app"**: no relaxed verification, and no Turnstile skip based on the UA or the global. The tokenless
  sign-in lane in §6 is open to anyone and limited for everyone. Settings only ever narrow what a page
  shows, and they are trustworthy only because the page that reads them runs inside the shell.
- **Never trusted by the shell:** anything a page posts. Any script in the page can call `post`, including a
  compromised dependency. The shell accepts messages only from the tool's own origin and the main frame (the plugin
  checks `sourceOrigin`/`isMainFrame` or `frameInfo`). Even then they are display-only (`activity`, `children`) or
  can only make things stricter or briefly delay (`busy`: at most 60 s of grace once per time's-up). No message
  unlocks time or tools. `parentNeeded` only shows the PIN pad, and the page learns nothing but `ok`.
- **Fail-soft:** an old cached SPA or a Tier-0 site ignores settings. Anything that matters to the parent is enforced
  natively (`01-concept.md` §4.3).

### 3.4 Host confinement and links

One list decides what may load: `lib/core/allowed_hosts.dart` (`AllowedHosts`), built at compile time. Nothing else
in `lib/` names a host. It has four parts: the owner's registrable domains (`torahlearningtools.com` and
`shaarhayichudresources.com`, with every host under them, the catalog tools included), the audio hosts and the two CDN
hosts their redirects reach (§3.6), the subresource hosts (`stats.torahlearningtools.com`), and the page policy
generated from them (below). Each catalog entry has `homeUrl` and its hosts (`ToolInfo.hosts`: the host of `homeUrl`
plus any `extraHosts`; a host belongs to one tool only). The in-app legal pages (`torahlearningtools.com/privacy` and
`/delete-account`) are a path check inside the owner domain. In `onNavigationRequest` (`decide()`, `nav_policy.dart`):

1. **Main frame on the tool's own host, or an in-app legal page** → navigate.
2. **Main frame on another catalog tool's host** → `prevent`. If that tool is enabled, switch to it. Otherwise show
   the "Ask a parent to turn this on" screen.
3. **Main frame on any other owner host** (`rabbigoldsteinstories.`, `kids.`, `missions.`,
   `shaarhayichudresources.com`) → navigate, in the current tool's view. Time keeps counting for the current tool.
4. **Anything else** (other sites, http, `mailto:`, `tel:`, `intent:`, a look-alike host) → `prevent`, and show the copy
   sheet (`NavCopyLink`, `copy_link_sheet.dart`): "This link opens outside the app", the address, and a **Copy link**
   button. Nothing is opened: no browser, no mail app, no `url_launcher`. No PIN and no adult check, in either mode,
   because nothing leaves the app (`06-allowlist.md` §3.2).
5. **Subframe** off the tool's host → `prevent`. There are no exceptions: Turnstile doesn't load in the app (§6).

Also: SPA route changes don't call `onNavigationRequest`. They arrive in `onUrlChange`, and since they stay on the
host there is nothing to check. `target=_blank` and `window.open` load in the same view on both platforms, so they
come through the same delegate. Downloads aren't used.

**Subresources and media** are confined by a page policy that the document-start script adds to each tool page (a CSP
meta in `<head>`: `AllowedHosts.pageCsp()`, `injected_script.dart`). It sets `default-src 'self' blob: data:`, script
and style `'unsafe-inline'` for the tools' own code, `img-src` and `font-src` self plus `data:`, `media-src` and
`connect-src` limited to the audio hosts (hls.js in the story tools reads `storiesmedia` by XHR and plays `blob:`),
`worker-src 'self' blob:` (hls.js), `frame-src 'self'` and `object-src 'none'`. It applies only to the catalog tools'
origins: an owner page outside the catalog gets no shell policy. The policy is enforced, not report-only (a meta CSP
cannot be report-only). The hosts were derived from the inventory in `06-allowlist.md` §1, but no tool has been run
under it on a device yet (`06-allowlist.md` §5).

### 3.5 The shell's internal script (every tool, Tier 0 included)

It is part of the same document-start script, not part of the public contract:

- Capture-phase `play`/`pause`/`ended` listeners on `document`, which post `{__shell:"media", playing}`. The shell
  uses this for the keep-awake lock and to tell when audio is playing.
- `window.__tltFamilyPausePlayback()`, which pauses every media element. It runs on Home, on the time's-up screen
  and when the app goes to the background.

### 3.6 Native audio and downloads (the shiurim and story tools)

Added 2026-12-16 for offline listening. The tools with `ToolInfo.nativeAudio` (`shiurim`, `shiurimexplore`,
`shiurimcollections`, and the story tools `kidsstories`, `bedtimestories`, `storylibrary`) don't play audio in the
WebView. The app does: one native player (`just_audio`, with
`audio_service` for the lock screen, notification and media buttons, and `audio_session`'s `.playback` category on
iOS), and one download folder. Why native: a WKWebView can't play a file from app storage without a localhost server,
which an https page may not load (WebKit bug 272461), and Android would need its own `WebViewClient`; and shiurim are
long, so they need to keep playing with the screen off.

- **Detection.** `TLTFamily.audio = {version: 1}` is present only on those tools, and only when the player started.
  Their settings snapshot carries `downloads` and `backgroundAudio` (parent switches, both on by default). An install
  from before the story tools had native audio gets both defaults on, with no catalog version bump: the missing
  keys read as their defaults (`AudioPrefs`), and a tool's enabled state is unchanged.
- **Story pages not yet on the adapter.** Until a story site ships the adapter, its page plays in its own WebView as
  before. The shell's rule is the same for every tool: on hide (leaving the tool, Home, the app going to the
  background) it always pauses the page's media (`pausePlayback`). Only the native player keeps going, and only when
  the parent allows `backgroundAudio`. A WebView recording therefore stops when the tool is hidden, and its time counts
  only while the tool is on screen, as for any other page media. Time's up pauses both.
- **Playing.** The sites' shared player core (`chassidus-archive` `sites/packages/ui/src/player`) swaps its
  `<audio>` element for an adapter that posts `audio.load` (on the first play, not on page load), `audio.control`,
  and listens for `audio.player`. `session` is the page player's own id: a load from another session replaces the
  current one, which is told `idle`. A page that loads while its tool owns the player gets the state, and a player
  showing the same recording adopts that session, so audio carries on across page navigations.
- **What the app fetches.** Only `https:` URLs on the audio hosts (`AllowedHosts.audioHosts`, from the archive's
  `audioHosts` and the story host); anything else answers `error`, and the page falls back to its next source. A
  downloaded recording plays from its file, whatever URL the page named. **Redirects are followed by hand**
  (`lib/audio/audio_redirects.dart`): each hop must be an audio host or one of the two CDN hosts the live probes found
  (`dcs-cached.megaphone.fm` for megaphone, a `cloudfront.net` name for anchor.fm), over https, at most 5 hops. The
  player resolves the stream URL before handing it to just_audio, and the downloader checks every hop. A refused hop
  is an error, not a fetch.
- **Downloads.** `audio.download` (only with `settings.downloads`) queues a recording in
  `<support>/downloads/` (excluded from backup through the plugin's `excludeFromBackup`), one at a time, plain HTTP
  with Range resume, `audio/*` or octet-stream only, at most 1 GB a file, within a parent storage limit (5 GB by
  default; checked again once a file's size is known, and as it arrives when the size is unknown). A request
  times out after 30 s, a stalled body after 60 s; a 416 on resume starts the file over. The app pushes `audio.downloads` (every download's status) on attach, on page load, on change and on
  `audio.query`. Downloads run while the app runs; one cut off resumes on the next launch.
- **Time.** Native playback of a tool counts as that tool's time while the tool is on screen, and, with
  `backgroundAudio`, also on Home and in the background. Without it, leaving the tool pauses the player as v1 did.
  Time's up pauses it; opening another tool, switching the tool off or changing its settings stops it. It counts
  whenever it plays, under the offline screen too. The lock-screen and notification controls reach the player
  directly, so the tool screen pauses any playback that starts where it isn't allowed (time used up, the time's-up
  screen, or away from the tool without `backgroundAudio`).
- **Offline.** The tool bar has a Downloads button, and the "needs internet" screen of a tool with downloads opens
  them instead. The Downloads screen is native (grouped by speaker; play, delete, try again, open the page) and
  counts as the tool's time.
- **Store notes.** iOS: `UIBackgroundModes: audio`. Android: `FOREGROUND_SERVICE_MEDIA_PLAYBACK` (declare the
  media playback foreground service type in Play Console), `MainActivity` extends `AudioServiceActivity`.
  `audio_session` applies the Kotlin Gradle Plugin (gotcha 15): a build warning for now.
- **Later.** The next part doesn't start by itself while the WebView is suspended in the background (iOS), because
  the page picks it. A Wi-Fi-only switch needs a connectivity plugin.

## 4. Time tracking

**What counts.** A tool counts while its WebView is the visible route **and** the app lifecycle is `resumed`.
`AppLifecycleListener` reports `inactive`/`hidden`/`paused` for screen off, app switcher, a call or backgrounding.
Home, the parent area and the time's-up and offline screens don't count. Audio stops whenever counting stops (§2), so
"time while audio plays" equals on-screen time in v1.

**How it counts.** `TimeEngine` runs a 1 s periodic timer while counting. Each tick adds
`min(monotonicNow − lastTick, 2 s)` to `usage[day][tool]` and `usage[day].total`. The monotonic source is Dart's
`Stopwatch`, which uses a monotonic clock that is unaffected by wall-clock changes. The 2 s cap means a suspended
isolate or a missed tick can never add a big jump. Persist every 10 ticks and on every lifecycle change, so a kill
loses at most about 10 s.

**Which day.** `dayKey = localDate(wall − 4h)`, computed on every tick, so a session that crosses 04:00 splits
correctly. Two guards:

- **Never backwards:** store `maxWallSeen`. If `wall < maxWallSeen − 5 min`, the clock was set back, so use the day
  of `maxWallSeen`. Setting the clock back never gives a fresh day (`01-concept.md` §1: fail closed). Setting it
  forward does give a new day, but it moves `maxWallSeen` forward, so setting the clock back afterwards spends that
  future day.
- **Server time when online:** on launch and on each resume, the shell sends a HEAD request to
  `https://torahlearningtools.com/` (a site we already load) and reads `Date`. If the offset is more than 10 min, it
  uses `wall + offset` for the day calculation and reset `maxWallSeen` from it. This also repairs a parent's genuine
  mistake. Offline, the last known offset is reused. No third party is contacted.
- **Time zones:** `localDate` uses the current zone. Travelling makes one day a bit longer or shorter, and the
  never-backwards rule prevents a repeat day.

**Limits.** `secondsLeft = min(toolLimit + toolBonus − toolUsed, totalLimit + totalBonus − totalUsed)`, ignoring the
limits that are null. At 120 s left, `warning` turns on. At 0 the shell sends `stopping`. If the page's last `busy`
was true, it waits up to 60 s once, then pauses playback, raises the time's-up overlay and stops counting. "+15
minutes" adds 900 s of bonus to whichever limit is exhausted (both, if both are), today only.

**Persistence.** `shared_preferences` key `family.v1.usage`, a JSON
`{maxWallSeen, serverOffsetMs, days: {"2026-12-03": {tools: {id: secs}, total: secs, bonus: {...}}}}`, pruned
to 14 days for the week summary. It isn't secret, and the child can't reach app storage.

**PIN storage** follows `04-parent-auth.md` §7.1–7.2. The keys `pin.v1`, `pin.throttle`, `family.link`,
`family.pendingUnlink` and `family.recoveryGrant` live in `flutter_secure_storage`, with the iOS accessibility
`first_unlock_this_device`. The PIN is hashed with pure-Dart PBKDF2 from `package:cryptography`, run in
`Isolate.run`, and the iteration count is stored per hash. **`cryptography_flutter` is not used**, although 04 §7.2
suggested native acceleration: it applies the Kotlin Gradle Plugin, and Flutter 3.50 warns that future versions will
refuse to build such plugins (seen in a scratch build here). **50 000 iterations:** 120 000 measured 480 ms on one
desktop x86 core (AOT), which projects past the 500 ms budget on a mid-range phone; 50 000 measured about 200 ms
there (≈400–500 ms projected on a phone; confirm on a device). A changed count rehashes on the next right PIN. A 4-digit PIN can be brute-forced offline whatever the hash, so the real protections are that the child
can't read app storage and the growing delay. **Clock set back during a wait:** if `now < lastWrongAt`, the shell sets
`lastWrongAt = now`, so the wait starts again (fail closed). v1 uses no boot-uptime API, so there is no
privacy-manifest reason to declare. Fresh-install wipe: when the `shared_preferences` flag `family.v1.installed`
is missing, every secure-storage key is deleted before anything else reads them, and a new `installId` is
generated. **Android:** `android:allowBackup="false"` **and** `android:dataExtractionRules` excluding everything
for both `cloud-backup` and `device-transfer`. On Android 12+, `allowBackup=false` alone still allows
device-to-device transfer
([Android docs](https://developer.android.com/identity/data/autobackup): "specifying `android:allowBackup=\"false\"` disables cloud-based backup and restore … but doesn't disable device-to-device transfers"). Otherwise an
old PIN hash or link token comes back on a new device, or Keystore-encrypted values fail to decrypt.

## 5. Settings model and parent auth

### 5.1 Model (`family.v1.settings`, `shared_preferences`)

```json
{ "schema": 1, "catalogVersion": 1, "setupDone": true,
  "profiles": { "default": {
    "dailyTotalMinutes": null,
    "tools": { "flashcards": { "enabled": true, "dailyMinutes": 20, "prefs": { "listsOpenUpTo": 3, "lockMix": true } } } } },
  "newToolsNotice": [] }
```

It is written as "the default profile" so that profiles can be added later without a migration
(`01-concept.md` §5). A tool missing from `tools` after an app update is added with `enabled: false` and listed in
`newToolsNotice` when `setupDone` is true. On a first install it gets the catalog default.

### 5.2 Catalog (Dart constant, ships with the app)

| id | homeUrl | default |
|---|---|---|
| `byheart` | `https://byheart.torahlearningtools.com/` | on |
| `flashcards` | `https://chederflashcards.torahlearningtools.com/` | on |
| `kidsstories` | `https://kidsstories.torahlearningtools.com/` | on |
| `bedtimestories` | `https://bedtimestories.torahlearningtools.com/` | on |
| `storylibrary` | `https://storylibrary.torahlearningtools.com/` | off |
| `shiurim` | `https://shiurim.torahlearningtools.com/` (also owns `archive.shiurim.torahlearningtools.com`) | off |
| `shiurimexplore` | `https://explore.shiurim.torahlearningtools.com/` | off |
| `shiurimcollections` | `https://collections.shiurim.torahlearningtools.com/` | off |

The story tools also have native audio, with the same two parent switches (§3.6). The three `shiurim*` tools (catalog version 2) are the Chassidus Shiurim Archive's sites (yringler/chassidus-archive,
`sites/config/site.json`): the landing page and the static archive, the explorer, and the mini-site collection. They
are adult tools, so they ship off. Their sites link to each other constantly; such a link switches tools (§3.4), which
is why the landing page shares the archive's tool instead of being a fourth tile. Their audio is hotlinked from
third-party hosts (`sites/config/audio-policy.json`); that is a subresource, not a navigation, and the page policy
lets it through (§3.4). A `download` link to an audio host is a main-frame navigation off the tool: the audio host is
not an owner host, so it is shown in the copy sheet, never loaded in the view. Two WKAppBoundDomains entries (the
registrable domains) now cover every page host; `test/core/app_bound_domains_test.dart` checks the list against the
catalog and the owner pages.

The home pages of the three story sites load assets only from their own host or our subdomains (checked with
`curl` on 2026-12-03). Where their **audio** is served from is still unknown (concept open question 3). A
cross-origin subresource is fine for navigation and for App-Bound Domains, but it must be checked before Kids review.

### 5.3 Offline

A tool opens only if its WebView reached `onPageFinished` successfully at least once (`everLoaded[tool]`, persisted).
When `onWebResourceError` has `isForMainFrame`, the shell's "needs internet" screen goes up. Story tools stream, so
their tiles always show the offline screen while connectivity is known to be down. Use `onWebResourceError` instead
of adding `connectivity_plus`.

### 5.4 `ParentAuth` and `FamilyApi`

The interfaces are exactly those of `04-parent-auth.md` §7.4, frozen in step 0 of `03-plan.md`. v1 ships:
- `LocalParentAuth`: the PIN, the throttle, the change log events, and the link, recovery and notice logic. It sits
  on a `FamilyApi`.
- `HttpFamilyApi`: `https://byheart.torahlearningtools.com/api/family/v1`, bearer token, JSON, a 10 s timeout. Errors
  map to `ParentAuthError` (502 `email_failed` → `EmailNotSent`, 429 → `RateLimited`, 401 → `NotLinked`, network →
  `Unavailable`).
- `OfflineFamilyApi`, which always throws `Unavailable`. It is used when `emailFeaturesEnabled` is false.

`emailFeaturesEnabled` is a compile-time constant per platform: `--dart-define=FAMILY_EMAIL_IOS=true|false` and
`FAMILY_EMAIL_ANDROID`, both true by default. If review objects to the email under 5.1.4(a), iOS can ship without it.
`ParentSession` (unlocked state, re-lock on background or after 5 min idle) is separate. `ParentAuth` holds no
unlocked state.

## 6. App Store and Play policy

- **4.2 Minimum functionality.** "Your app should include features, content, and UI that elevate it beyond a
  repackaged website." 4.2.2 adds that apps shouldn't primarily be "web clippings, content aggregators, or a
  collection of links" ([guidelines](https://developer.apple.com/app-store/review/guidelines/)). Our argument is in
  `01-concept.md` §7. **Recommendation:** make the native parts visible in the first screenshots and the review
  notes (the parent area, limits, the time's-up screen and the offline Home). **Send one TestFlight/App Review
  submission as soon as the shell works with Tier 0**, before web-side work is polished. Add a demo PIN and a By
  Heart test account to the review notes.
- **1.3 Kids Category.** Apps "must not include links out of the app, purchasing opportunities, or other distractions
  to kids unless reserved for a designated area behind a parental gate", "may not send personally identifiable
  information or device information to third parties", and "should not include third-party analytics or third-party
  advertising" (same source; 5.1.4 repeats this). Apple describes a parental gate as an "adult-level task"
  ([parental gates](https://developer.apple.com/app-store/parental-gates/)). A parent-chosen PIN is stronger than a
  maths question, and the first-launch adult check guards the PIN setup. The once-in-Kids-always-Kids rule applies.
  **Recommendation: list in Kids, ages 6–8** (owner's open question 1).
- **Play Families policy.** Don't transmit AAID or device identifiers. No location. Only Families-certified SDKs. The
  content in the app, including web content, must suit children
  ([Families policy](https://support.google.com/googleplay/android-developer/answer/9893335)). The shell adds no SDKs,
  so we comply. Target audience is 6–8 (plus 9–12). New apps must target API 36
  ([target API](https://support.google.com/googleplay/android-developer/answer/11926878)). The developer account
  predates Nov 2023, so the 12-tester closed test is not required (`docs/android-play-setup.md`).
- **Turnstile: decided in line with 04 ("no third-party script in the Kids app").** Turnstile is a Cloudflare bot
  check that collects device signals, which is strictly "device information to third parties". Inside the shell:
  - By Heart never loads it.
  - Every sign-in form first sends `parentNeeded{reason:"signIn"}` and renders only after `parentResult{ok:true}`.
    Sign-in is therefore a parent step behind the gate.
  - The form then omits `turnstileToken`.

  On the server, `POST /api/auth/request` accepts a missing token on a **tokenless lane** with the same tight limits
  04 §6.4 uses for `/link/start`: per IP 10/h; per email 3/h and 6/24 h (new buckets `auth-notoken-ip`,
  `auth-notoken-email`, `auth-notoken-email-day`), on top of the existing limits. A present but invalid token
  still fails. This doesn't trust the client (§3.3): anyone may use the lane, but nobody gets more than those
  limits from it, which is the abuse level 04 already accepts for the family routes. It needs the owner's sign-off,
  because `AuthRequest.turnstileToken` becomes optional in `shared/api.ts`.
- **Privacy nutrition label / Data safety.**
  - The shell's network calls: a HEAD to our own site, and the optional family link (04 §9). The link collects a
    parent email and a device label, linked to the user, for App Functionality, not tracking, and deletable in the
    app.
  - The web content counts as the app's, so also declare what By Heart already declares on Play: Email address and
    Name (child nickname, optional), both linked and used for App Functionality. Product interaction (learning
    progress), linked, App Functionality. Device ID / other diagnostics for fraud prevention (the session UA and
    hashed IP), which Apple counts under App Functionality. No tracking.
  - Privacy policy `https://torahlearningtools.com/privacy` needs a family-app paragraph: settings and usage stay on
    the device; the parent email (optional) is used for PIN recovery and notices; the device name; kept until removed
    or after 400 days without contact.
- **Apple 4.8** doesn't apply (our own emailed code, not third-party login), and in-app removal of the email covers
  5.1.1(v) (04 §9).
- **Purchases.** None. By Heart's `PricingNote` ("may have a small yearly charge…") must be hidden inside the shell
  (`01-concept.md` §7). The same goes for `AndroidAppSection` (a Play link, which is an outbound store badge).
- **SDK floor.** App Store uploads must be built with Xcode 26 / the iOS 26 SDK since 2026-04-28
  ([Apple](https://developer.apple.com/news/upcoming-requirements/)). The GitHub `macos-26` runner has Xcode 26
  ([GitHub changelog](https://github.blog/changelog/2026-02-26-macos-26-is-now-generally-available-for-github-hosted-runners/)).
- **Privacy manifest.** Add `ios/Runner/PrivacyInfo.xcprivacy` declaring UserDefaults (`CA92.1`). Plugins ship
  their own manifests. Our Swift plugin must not call boot-time APIs, or it has to declare them.

## 7. Repo, tooling, CI and tests

- **Location:** `apps/family` (Flutter app, package name `tlt_family`) and
  `apps/family/packages/tlt_webview_bridge` (federated-style plugin with a single package, referenced by path).
- **IDs:** Android `applicationId` and iOS bundle id `com.torahlearningtools.family`. This doesn't collide with
  `com.torahlearningtools.byheart`, `com.torahlearningtools.chederflashcards` or their `.debug` variants. The debug
  build type adds `.debug`. It is permanent once on Play (CLAUDE.md rule).
- **Template:** `flutter create` on 3.50.1 generates `material_ui` instead of the SDK's material import, an iOS
  `SceneDelegate` with `FlutterImplicitEngineDelegate`, and Kotlin DSL Gradle with Java 17 (observed in a scratch
  project). Keep all of these.
- **Workflow `.github/workflows/family.yml`.** Triggers: `pull_request` and `push` to `main` on `apps/family/**`,
  the workflow file, and the contract copies (`apps/cheder-flashcards/src/family/contract.ts`,
  `apps/baalpeh/src/family/contract.ts`), plus `workflow_dispatch`.
  - `test` (ubuntu, PRs and pushes): `subosito/flutter-action` pinned to 3.50.1, then `flutter pub get`,
    `dart format --set-exit-if-changed`, `flutter analyze`, `flutter test` (app and plugin),
    `tool/check_contract_copies.sh`, and `flutter build apk --debug`.
  - `android` (dispatch only, `environment: production`, fails unless on `main` when uploading). Same inputs as
    `android.yml` (track, status, upload). `flutter build appbundle --build-number=$RUN_NUMBER`, signed with the
    **existing** `ANDROID_UPLOAD_KEYSTORE_*` secrets (one upload key per developer account is fine, and Play App
    Signing holds the app key), then uploaded with `r0adkll/upload-google-play` to
    `com.torahlearningtools.family`. The first release must be `draft`.
  - `ios` (dispatch only, `runs-on: macos-26`, `environment: production`). Imports the distribution certificate
    into a temporary keychain and installs the App Store provisioning profile, then runs
    `flutter build ipa --export-options-plist=ios/ExportOptions.plist --build-number=$RUN_NUMBER` and uploads to
    TestFlight with `xcrun altool --upload-app` using the App Store Connect API key. **Secrets for the owner to
    create:** `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64` (App Store Connect → Users and
    Access → Integrations → Team key with App Manager), `IOS_DIST_CERT_P12_BASE64`, `IOS_DIST_CERT_PASSWORD`
    (Apple Distribution certificate) and `IOS_PROFILE_BASE64` (App Store profile for
    `com.torahlearningtools.family`, default entitlements only: App-Bound Domains is an Info.plist key, not an
    entitlement). Also create the app
    record in App Store Connect by hand.
- **Testing strategy.**
  - Unit tests (pure Dart, `fake_async`, injected `TimeSource`): the time engine (ticks, the cap, the 04:00
    rollover mid-session, clock set back and forward, server offset, bonus, total versus per-tool, persistence
    round-trip), the settings model (defaults, new-tool-arrives-off, migration from absent), the PIN (hash and
    verify, the backoff schedule, the first-run keychain wipe through a fake store), the navigation policy (a
    table of URL → decision) and the contract codec (golden JSON fixtures in `apps/family/contract/fixtures/`).
  - Widget tests: setup flow, launcher (the one-tool auto-open, remaining-time labels, hidden tiles), PIN pad and
    backoff, parent area, time's-up and offline screens. The WebView is behind a `ToolHost` interface, so widget
    tests use a fake.
  - Web side: Vitest tests in each app for the settings reading and the hidden or locked UI. Each app's existing
    `npm test`/`npm run build` must still pass.
  - **Needs a device (manual checklist in `apps/family/docs/device-checklist.md`):** document-start injection
    really runs before page scripts, service worker and offline on iOS with App-Bound Domains, ITP storage
    survival, audio autoplay between tracks, keep-awake, back gesture, no Turnstile request in the app, the copy sheet
    for links out, keychain
    wipe after reinstall, and lifecycle on screen lock.
  - **Verifiable in this container:** Flutter 3.50.1, Java 21 and an Android SDK (platform 36, build-tools 36) are
    present at `/opt/android-sdk`. So `flutter analyze`, `flutter test` and `flutter build apk --debug` (which
    compiles the Kotlin side of the plugin) all run here. A scratch app with `webview_flutter`,
    `flutter_secure_storage`, `url_launcher` and `shared_preferences` built a debug APK here on 2026-12-03, using
    the template's AGP 9.3.1 and Kotlin 2.4.20. Maven Central sometimes answers 429, so retry once. There is no
    emulator and no Xcode, so nothing iOS-specific
    (the Swift plugin, Info.plist, signing) can be compiled or run here. That has to be checked on the `macos-26`
    CI job or the owner's Mac.

## 8. Key technical gotchas

1. **iOS service workers need App-Bound Domains.** WKWebView in a third-party app only registers service workers for
   domains listed in `WKAppBoundDomains` (at most 10), with `limitsNavigationsToAppBoundDomains: true`. Once the key
   is present, user scripts, `evaluateJavaScript`, message handlers and cookie APIs only work on those domains
   ([WebKit](https://webkit.org/blog/10882/app-bound-domains/),
   [forum](https://developer.apple.com/forums/thread/770366), [Median](https://docs.median.co/docs/service-workers)).
   Our list is the two registrable domains `torahlearningtools.com` and `shaarhayichudresources.com`: WebKit keeps
   only registrable domains, so each entry covers every subdomain (the catalog tools and the owner's other sites). Confirm
   on a device that every tool still registers its service worker and loads offline. A WebKit report says a
   view can run at most 3 service workers ([bug 227531](https://bugs.webkit.org/show_bug.cgi?id=227531)). We have 2
   today, and the story sites may add more, so verify this on a device.
2. **`webview_flutter` JS channels leak to every frame** on Android (`addJavascriptInterface`) and report no origin.
   Use the plugin's `addWebMessageListener` / `WKScriptMessageHandler` and check origin and main frame.
3. **The iOS Keychain survives uninstall**
   ([Apple forum](https://developer.apple.com/forums/thread/36442)). Without a first-run wipe (keyed on a
   `shared_preferences` flag, which does get deleted), "reinstall resets the PIN" is false.
4. **The document-start script must be installed before the first `loadRequest`.** Android: "The script will only
   run in frames which begin loading after the call returns". On iOS, user scripts apply to the next navigation. So:
   create the controller, `await` the bridge install, then load.
5. **ITP's 7-day cap on script-writable storage** (localStorage, IndexedDB, service worker registrations) applies to
   WKWebView apps. Flashcards keeps its progress in localStorage. Normal use resets the counter, but a tool left
   unopened for several days of app use could lose data
   ([WebKit bug](https://bugs.webkit.org/show_bug.cgi?id=211775), [Apple forum](https://developer.apple.com/forums/thread/651138)).
   Test on a device. If it bites, the later fix is a contract message that backs up tool progress into native
   storage.
6. **Android backup and device transfer:** set `allowBackup="false"` **and** `dataExtractionRules` that exclude
   everything, because Android 12+ device transfer ignores `allowBackup`. Otherwise an old PIN hash or link token, or
   settings, appear on a device the parent never set up, or Keystore-encrypted values fail to decrypt.
7. **SPA navigations don't hit `onNavigationRequest`.** Use `onUrlChange` for state (back button, time pushes).
   Host checks still hold, because pushState can't change the origin.
8. **Predictive back (targetSdk 36) never calls `onBackPressed`.** Use `PopScope(canPop: false)`, then `canGoBack()`
   → `goBack()`, else go to Home. On iOS, allow WK swipe gestures inside the tool, and Home is the shell's button.
9. **iOS autoplay:** the default `mediaTypesRequiringUserAction` blocks Bedtime Stories' next track. Set it to `{}`
   and `allowsInlineMediaPlayback: true`.
10. **No Turnstile in the app**, so there is no subframe to allow. The navigation policy blocks every subframe off
    the tool's host. If By Heart in the shell ever renders the Turnstile widget (an old cached SPA), it fails closed:
    sign-in shows the bot-check error. The fix is to update the SPA, not to open the subframe.
11. **Never trust the global server-side** (§3.3). The UA suffix and `window.TLTFamily` are trivially forged
    outside the app.
12. **Settings snapshots are per WebView.** Dispose the tool's WebView when its settings change. Don't try to swap
    user scripts on iOS: `removeAllUserScripts` also removes the plugin's own and `webview_flutter`'s scripts.
13. **Cap every time delta** (2 s per tick) and never derive elapsed time from the wall clock. Pausing or resuming
    the isolate and changing the clock would otherwise grant or eat time.
14. **The template now uses `material_ui` and `FlutterImplicitEngineDelegate`.** Register the in-app plugin through
    `pubspec.yaml` (a path dependency), not by editing `AppDelegate`.
15. **Plugins that apply the Kotlin Gradle Plugin** (for example `cryptography_flutter`) build with a deprecation
    warning on Flutter 3.50, and future versions will fail to build them. Our own plugin must use Built-in Kotlin,
    which the 3.50 plugin template does. Check `flutter build apk` output for the warning whenever a dependency is
    added.
16. **Android never asks about http(s) subframes.** `shouldOverrideUrlLoading` (so `onNavigationRequest`) is called
    for main-frame navigations and for subframes only with non-http(s) schemes, so the "block every subframe off the
    tool's host" rule of §3.4 is enforced by the navigation delegate on iOS only. A `shouldInterceptRequest` in the
    plugin can't tell a frame document from a subresource and would have to replace `webview_flutter`'s
    `WebViewClient`. Instead, the injected script adds a CSP meta to the tool page's `<head>` before any page script
    runs: the page policy of `AllowedHosts.pageCsp()` (§3.4, `06-allowlist.md`), whose frame rule is
    `frame-src 'self'; object-src 'none'`. It applies to frames
    created or navigated later too, only narrows the page's own policy, and can't be lifted by removing the element.
    It is on both platforms (iOS keeps the delegate check as well). Limits: frames in a document that never gets
    the script (another origin, which the main-frame policy already keeps out) and, on an Android WebView too old
    for `DOCUMENT_START_SCRIPT` (the fallback path, injected at `onPageStarted`), frames the page creates before
    that. `apps/family/tool/contract_e2e.sh` checks the policy in Chromium against both built tools.
