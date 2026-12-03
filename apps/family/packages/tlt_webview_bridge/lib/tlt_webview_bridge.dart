/// Native additions to the WebViews that `webview_flutter` creates: a document-start script, an origin-checked
/// main-frame message channel, and keep-screen-on (docs/family-app/02-technical.md §1, §3.1).
///
/// FROZEN public API (docs/family-app/03-plan.md §2.9). The bodies are step-0 stubs; package A implements them.
library;

import 'package:webview_flutter/webview_flutter.dart';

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
  /// Installs [script] (main frame only, restricted to [allowedOrigins]) and the message channel on the native
  /// view behind [controller]. Must be awaited before the first `loadRequest`. Messages from other origins or
  /// subframes are never delivered to [onMessage].
  static Future<BridgeMode> install(
    WebViewController controller, {
    required String script,
    required Set<String> allowedOrigins,
    required void Function(BridgeMessage) onMessage,
  }) {
    throw UnimplementedError('TltWebViewBridge.install (step-0 stub; package A)');
  }

  /// Removes the message channel for [controller]'s view (call before disposing it).
  static Future<void> uninstall(WebViewController controller) {
    throw UnimplementedError('TltWebViewBridge.uninstall (step-0 stub; package A)');
  }

  /// Keeps the screen on while media plays in a visible tool (Android `FLAG_KEEP_SCREEN_ON`, iOS
  /// `isIdleTimerDisabled`).
  static Future<void> setKeepScreenOn(bool on) {
    throw UnimplementedError('TltWebViewBridge.setKeepScreenOn (step-0 stub; package A)');
  }
}
