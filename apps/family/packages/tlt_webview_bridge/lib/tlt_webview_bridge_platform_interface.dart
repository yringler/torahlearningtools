import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'tlt_webview_bridge_pigeon.dart';

abstract class TltWebviewBridgePlatform extends PlatformInterface {
  /// Constructs a TltWebviewBridgePlatform.
  TltWebviewBridgePlatform() : super(token: _token);

  static final Object _token = Object();

  static TltWebviewBridgePlatform _instance = PigeonTltWebviewBridge();

  /// The instance of [TltWebviewBridgePlatform] to use.
  ///
  /// Defaults to [PigeonTltWebviewBridge].
  static TltWebviewBridgePlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [TltWebviewBridgePlatform] when
  /// they register themselves.
  static set instance(TltWebviewBridgePlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
