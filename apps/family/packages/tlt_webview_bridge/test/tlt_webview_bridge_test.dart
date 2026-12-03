import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_webview_bridge/tlt_webview_bridge.dart';
import 'package:tlt_webview_bridge/tlt_webview_bridge_pigeon.dart';
import 'package:tlt_webview_bridge/tlt_webview_bridge_platform_interface.dart';

void main() {
  test('PigeonTltWebviewBridge is the default instance', () {
    expect(TltWebviewBridgePlatform.instance, isInstanceOf<PigeonTltWebviewBridge>());
  });

  test('BridgeMessage holds its fields', () {
    const m = BridgeMessage(origin: 'https://byheart.torahlearningtools.com', isMainFrame: true, data: '{}');
    expect(m.origin, 'https://byheart.torahlearningtools.com');
    expect(m.isMainFrame, isTrue);
    expect(m.data, '{}');
  });

  test('BridgeMode values', () {
    expect(BridgeMode.values, [BridgeMode.documentStart, BridgeMode.fallback]);
  });
}
