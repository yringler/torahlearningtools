/// Native additions to the WebViews that `webview_flutter` creates: a document-start script, an origin-checked
/// main-frame message channel, and keep-screen-on (docs/family-app/02-technical.md §1, §3.1).
///
/// FROZEN public API (docs/family-app/03-plan.md §2.9).
library;

import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'src/bridge_channel.dart';

export 'src/bridge_channel.dart' show BridgeChannel;

/// One message posted by a page through `TLTFamily.post` (or the shell's internal media observer).
class BridgeMessage {
  const BridgeMessage({required this.origin, required this.isMainFrame, required this.data});

  /// The sender's origin as the platform reported it, e.g. `https://byheart.torahlearningtools.com`.
  final String origin;

  /// Whether the sender is the main frame. The shell drops anything else.
  final bool isMainFrame;

  /// The raw JSON string the page posted.
  final String data;

  @override
  String toString() => 'BridgeMessage(origin: $origin, isMainFrame: $isMainFrame, data: $data)';
}

/// How the script was installed.
enum BridgeMode {
  /// Injected natively at document start (Android `DOCUMENT_START_SCRIPT`, iOS `WKUserScript`).
  documentStart,

  /// The platform can't inject at document start: the shell must run the same script itself from
  /// `onPageStarted` via `runJavaScript`, and the script then dispatches `{type:"attached"}`.
  fallback,
}

abstract final class TltWebViewBridge {
  static BridgeChannel? _channel;
  static BridgeChannel get _bridge => _channel ??= BridgeChannel();

  /// Installs [script] (main frame only, restricted to [allowedOrigins]) and the message channel on the native
  /// view behind [controller]. Must be awaited before the first `loadRequest`. Messages from other origins or
  /// subframes are never delivered to [onMessage].
  static Future<BridgeMode> install(
    WebViewController controller, {
    required String script,
    required Set<String> allowedOrigins,
    required void Function(BridgeMessage) onMessage,
  }) => _bridge.install(viewIdOf(controller), script: script, allowedOrigins: allowedOrigins, onMessage: onMessage);

  /// Removes the message channel for [controller]'s view (call before disposing it).
  static Future<void> uninstall(WebViewController controller) => _bridge.uninstall(viewIdOf(controller));

  /// Keeps the screen on while media plays in a visible tool (Android `FLAG_KEEP_SCREEN_ON`, iOS
  /// `isIdleTimerDisabled`).
  static Future<void> setKeepScreenOn(bool on) => _bridge.setKeepScreenOn(on);

  /// Keeps a file or folder out of device backups (iOS); a no-op on Android, where the app disables backup.
  static Future<void> excludeFromBackup(String path) => _bridge.excludeFromBackup(path);

  /// The identifier the native external APIs (`WebViewFlutterAndroidExternalApi.getWebView`,
  /// `FWFWebViewFlutterWKWebViewExternalAPI`) look the view up by.
  static int viewIdOf(WebViewController controller) => switch (controller.platform) {
    final AndroidWebViewController c => c.webViewIdentifier,
    final WebKitWebViewController c => c.webViewIdentifier,
    final other => throw UnsupportedError('TltWebViewBridge: unsupported WebView platform ${other.runtimeType}'),
  };
}
