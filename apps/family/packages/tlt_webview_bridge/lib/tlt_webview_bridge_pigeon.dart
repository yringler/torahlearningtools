import 'package:flutter/foundation.dart';

import 'tlt_webview_bridge_platform_interface.dart';
import 'src/messages.g.dart';

/// An implementation of [TltWebviewBridgePlatform] that uses Pigeon, for
/// non-web platforms.
class PigeonTltWebviewBridge extends TltWebviewBridgePlatform {
  /// Creates a new plugin implementation instance.
  PigeonTltWebviewBridge({@visibleForTesting TltWebviewBridgePluginApi? api})
    : _hostApi = api ?? TltWebviewBridgePluginApi();

  final TltWebviewBridgePluginApi _hostApi;

  @override
  Future<String?> getPlatformVersion() async {
    return _hostApi.getPlatformVersion();
  }
}
