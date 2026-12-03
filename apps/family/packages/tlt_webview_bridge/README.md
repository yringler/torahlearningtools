# tlt_webview_bridge

In-repo Flutter plugin for `apps/family`: adds a document-start script, an origin-checked main-frame message
channel and keep-screen-on to the WebViews that `webview_flutter` creates. The public Dart API in
`lib/tlt_webview_bridge.dart` is frozen (`docs/family-app/03-plan.md` §2.9). Not published.

How it finds the native view: `webViewIdentifier` of `AndroidWebViewController` / `WebKitWebViewController`, then
the packages' stable external APIs, `WebViewFlutterAndroidExternalApi.getWebView(binding, id)` (a `compileOnly`
Gradle dependency on `:webview_flutter_android`) and `FWFWebViewFlutterWKWebViewExternalAPI
webViewForIdentifier:withPluginRegistrar:` (looked up at runtime, no build dependency).

| | Android | iOS |
|---|---|---|
| Script | `WebViewCompat.addDocumentStartJavaScript` (needs `DOCUMENT_START_SCRIPT`, else `fallback`) | `WKUserScript(.atDocumentStart, forMainFrameOnly: true)` |
| Page → native | `window.tltFamilyNative.postMessage(string)` (`addWebMessageListener`, origin rules) | `window.webkit.messageHandlers.tltFamily.postMessage(string)` |
| Checks | `isMainFrame` and `sourceOrigin` in the allowed set | `frameInfo.isMainFrame` and `securityOrigin` in the allowed set |
| Keep awake | `FLAG_KEEP_SCREEN_ON` (ActivityAware) | `UIApplication.isIdleTimerDisabled` |

Method channel `tlt_webview_bridge` (see `lib/src/bridge_channel.dart`): `install {viewId, script,
allowedOrigins}` → `"documentStart"` | `"fallback"`, `uninstall {viewId}`, `setKeepScreenOn {on}`; native → Dart
`onMessage {viewId, origin, isMainFrame, data}`, checked again on the Dart side.

The Swift side has not been compiled in this repo's Linux container; the first compile is the family workflow's
`ios` job (03-plan §6 step 5).
