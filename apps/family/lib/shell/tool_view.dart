// The real ToolHost: a webview_flutter WebView per tool, with the tlt_webview_bridge plugin
// (docs/family-app/02-technical.md §2, §3, §8).

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:tlt_webview_bridge/tlt_webview_bridge.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../config.dart';
import '../core/catalog.dart';
import '../core/contract.dart';
import '../core/settings.dart';
import 'injected_script.dart';
import 'nav_policy.dart';
import 'tool_host.dart';

class WebViewToolHost implements ToolHost {
  const WebViewToolHost();

  @override
  ToolPage create(ToolId tool, FamilySettings snapshot, ToolPageListener listener, {Uri? startUrl}) =>
      WebViewToolPage(tool, snapshot, listener, startUrl: startUrl);
}

class WebViewToolPage implements ToolPage {
  WebViewToolPage(this.tool, this.snapshot, this.listener, {this.startUrl});

  @override
  final ToolId tool;
  final FamilySettings snapshot;
  final ToolPageListener listener;
  final Uri? startUrl;

  ToolInfo get _info => toolInfo(tool);

  WebViewController? _controller;
  BridgeMode? _mode;
  bool _userAgentSet = false;
  bool _disposed = false;

  @override
  bool get started => _controller != null;

  @override
  Future<void> start() async {
    if (_controller != null) return;
    final c = WebViewController.fromPlatformCreationParams(_creationParams());
    _controller = c;

    await c.setJavaScriptMode(JavaScriptMode.unrestricted);
    final platform = c.platform;
    if (platform is AndroidWebViewController) {
      // The child must not have devtools (02 §2).
      await AndroidWebViewController.enableDebugging(kDebugMode);
      // Bedtime Stories plays the next track by itself.
      await platform.setMediaPlaybackRequiresUserGesture(false);
      await platform.setAllowFileAccess(false);
      await platform.setAllowContentAccess(false);
    } else if (platform is WebKitWebViewController) {
      try {
        await platform.setInspectable(kDebugMode);
      } catch (_) {
        // setInspectable needs iOS 16.4; older systems are never inspectable in release anyway.
      }
      await platform.setAllowsBackForwardNavigationGestures(true);
    }
    await _applyUserAgent(c);

    await c.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: _onNavigationRequest,
        onPageStarted: _onPageStarted,
        onPageFinished: _onPageFinished,
        onWebResourceError: _onWebResourceError,
        onUrlChange: (change) => listener.onUrlChange(change.url),
      ),
    );

    // The document-start script must be installed before the first loadRequest (02 §8 gotcha 4).
    try {
      _mode = await TltWebViewBridge.install(
        c,
        script: _script(attachedEvent: false),
        allowedOrigins: _info.origins,
        onMessage: _onBridgeMessage,
      );
    } catch (e) {
      // No bridge: the tool still works as Tier 0 (visibility, time, host confinement and links stay native).
      debugPrint('tlt_webview_bridge install failed for $tool: $e');
      _mode = null;
    }
    if (_disposed) return;
    final first = startUrl;
    await c.loadRequest(first != null && isToolPage(first, tool) ? first : _info.homeUrl);
  }

  PlatformWebViewControllerCreationParams _creationParams() {
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      return WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
        // Service workers (and so the offline tools) need App-Bound Domains (02 §8 gotcha 1).
        limitsNavigationsToAppBoundDomains: true,
      );
    }
    return const PlatformWebViewControllerCreationParams();
  }

  String _script({required bool attachedEvent}) => buildInjectedScript(
    tool,
    snapshot,
    platform: shellPlatform,
    version: appVersion,
    attachedEvent: attachedEvent,
    nativeAudio: listener.nativeAudio,
  );

  /// The default UA plus ` TorahLearningToolsFamily/<version>` (a hint only). On iOS, reading the default UA
  /// evaluates JavaScript, which App-Bound Domains may refuse before the first page; then it is retried after the
  /// first page has loaded.
  Future<void> _applyUserAgent(WebViewController c) async {
    if (_userAgentSet) return;
    try {
      final ua = await c.getUserAgent();
      if (ua == null || ua.isEmpty) return;
      if (!ua.contains(userAgentSuffix.trim())) await c.setUserAgent('$ua$userAgentSuffix');
      _userAgentSet = true;
    } catch (_) {
      // Retried in onPageFinished.
    }
  }

  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    final decision = decide(uri, isMainFrame: request.isMainFrame, current: tool, enabled: listener.enabledTools);
    if (decision is NavAllow) return NavigationDecision.navigate;
    if (decision is! NavBlocked || decision.tool != null) listener.onNavigation(decision);
    return NavigationDecision.prevent;
  }

  void _onPageStarted(String url) {
    final c = _controller;
    if (c != null && _mode == BridgeMode.fallback && _isOwnOrigin(url)) {
      // No document-start support: inject now; the script dispatches {type:"attached"} (02 §3.1 Fallback).
      c.runJavaScript(_script(attachedEvent: true)).catchError((Object _) {});
    }
    listener.onPageStarted(url);
  }

  void _onPageFinished(String url) {
    final c = _controller;
    if (c != null && !_userAgentSet) _applyUserAgent(c);
    listener.onPageFinished(url);
  }

  void _onWebResourceError(WebResourceError error) {
    if (error.isForMainFrame != true) return;
    // A navigation we prevented, or one replaced by another, is not "offline": NSURLErrorCancelled (-999) and
    // WebKitErrorFrameLoadInterruptedByPolicyChange (102) on iOS.
    if (error.errorCode == -999 || error.errorCode == 102) return;
    listener.onMainFrameError();
  }

  bool _isOwnOrigin(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme == 'https' && _info.hosts.contains(uri.host.toLowerCase());
  }

  void _onBridgeMessage(BridgeMessage m) {
    if (_disposed || !m.isMainFrame || !_info.origins.contains(m.origin)) return;
    final message = ToShell.parse(m.data);
    if (message != null) listener.onMessage(message);
  }

  @override
  Widget buildView(BuildContext context) {
    final c = _controller;
    if (c == null) return const SizedBox.expand();
    return WebViewWidget(controller: c);
  }

  @override
  Future<void> retry() async {
    final c = _controller;
    if (c == null) return start();
    final current = await c.currentUrl();
    final uri = current == null ? null : Uri.tryParse(current);
    final allowed = uri != null && decide(uri, isMainFrame: true, current: tool, enabled: const {}) is NavAllow;
    await c.loadRequest(allowed ? uri : _info.homeUrl);
  }

  @override
  Future<void> open(Uri url) async {
    final c = _controller;
    if (c == null || _disposed) return;
    if (decide(url, isMainFrame: true, current: tool, enabled: const {}) is NavAllow) await c.loadRequest(url);
  }

  @override
  Future<bool> canGoBack() async => await _controller?.canGoBack() ?? false;

  @override
  Future<void> goBack() async => _controller?.goBack();

  @override
  Future<void> send(Map<String, Object?> fromShell) => _run(pushScript(fromShell));

  @override
  Future<void> pausePlayback() => _run(pausePlaybackScript);

  Future<void> _run(String js) async {
    final c = _controller;
    if (c == null || _disposed) return;
    try {
      await c.runJavaScript(js);
    } catch (_) {
      // No page yet, or a page of another origin (the in-app legal pages): nothing to deliver.
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    final c = _controller;
    if (c != null) await _run(pausePlaybackScript);
    _disposed = true;
    if (c == null) return;
    try {
      await TltWebViewBridge.uninstall(c);
    } catch (_) {}
  }
}
