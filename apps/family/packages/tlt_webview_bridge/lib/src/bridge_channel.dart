import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../tlt_webview_bridge.dart';

/// The method-channel half of the plugin, addressed by the native view identifier (the
/// `webViewIdentifier` of `AndroidWebViewController` / `WebKitWebViewController`).
///
/// Dart → native (`tlt_webview_bridge`):
/// - `install` `{viewId, script, allowedOrigins}` → `"documentStart"` | `"fallback"`
/// - `uninstall` `{viewId}`
/// - `setKeepScreenOn` `{on}`
/// - `excludeFromBackup` `{path}` (iOS: `isExcludedFromBackup`; Android: nothing, backup is off app-wide)
///
/// Native → Dart: `onMessage` `{viewId, origin, isMainFrame, data}`. The native side already drops messages from
/// other origins and subframes; this side checks again.
class BridgeChannel {
  BridgeChannel([MethodChannel? channel]) : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_onCall);
  }

  static const String channelName = 'tlt_webview_bridge';

  final MethodChannel _channel;
  final Map<int, _Registration> _views = {};

  Future<BridgeMode> install(
    int viewId, {
    required String script,
    required Set<String> allowedOrigins,
    required void Function(BridgeMessage) onMessage,
  }) async {
    // Register first: the native side may deliver a message as soon as it has installed the listener.
    _views[viewId] = _Registration(Set.unmodifiable(allowedOrigins), onMessage);
    try {
      final mode = await _channel.invokeMethod<String>('install', {
        'viewId': viewId,
        'script': script,
        'allowedOrigins': allowedOrigins.toList(),
      });
      return mode == 'documentStart' ? BridgeMode.documentStart : BridgeMode.fallback;
    } catch (_) {
      _views.remove(viewId);
      rethrow;
    }
  }

  Future<void> uninstall(int viewId) async {
    _views.remove(viewId);
    await _channel.invokeMethod<void>('uninstall', {'viewId': viewId});
  }

  Future<void> setKeepScreenOn(bool on) => _channel.invokeMethod<void>('setKeepScreenOn', {'on': on});

  Future<void> excludeFromBackup(String path) => _channel.invokeMethod<void>('excludeFromBackup', {'path': path});

  @visibleForTesting
  bool isInstalled(int viewId) => _views.containsKey(viewId);

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method != 'onMessage') return null;
    final args = call.arguments;
    if (args is! Map) return null;
    final viewId = args['viewId'];
    final origin = args['origin'];
    final isMainFrame = args['isMainFrame'];
    final data = args['data'];
    if (viewId is! int || origin is! String || isMainFrame is! bool || data is! String) return null;
    final reg = _views[viewId];
    if (reg == null || !isMainFrame || !reg.allowedOrigins.contains(origin)) return null;
    reg.onMessage(BridgeMessage(origin: origin, isMainFrame: isMainFrame, data: data));
    return null;
  }
}

class _Registration {
  _Registration(this.allowedOrigins, this.onMessage);
  final Set<String> allowedOrigins;
  final void Function(BridgeMessage) onMessage;
}
