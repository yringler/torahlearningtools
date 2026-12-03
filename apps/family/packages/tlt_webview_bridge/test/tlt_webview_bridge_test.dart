import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_webview_bridge/tlt_webview_bridge.dart';

const _origin = 'https://byheart.torahlearningtools.com';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(BridgeChannel.channelName);
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> calls;
  late String installResult;

  setUp(() {
    calls = [];
    installResult = 'documentStart';
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'install' ? installResult : null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// Delivers a native → Dart call as the platform would.
  Future<void> fromNative(String method, Object? args) async {
    final data = const StandardMethodCodec().encodeMethodCall(MethodCall(method, args));
    await messenger.handlePlatformMessage(BridgeChannel.channelName, data, (_) {});
  }

  test('install sends the view id, script and origins; maps the mode', () async {
    final bridge = BridgeChannel();
    final mode = await bridge.install(7, script: 'S', allowedOrigins: {_origin}, onMessage: (_) {});
    expect(mode, BridgeMode.documentStart);
    expect(calls.single.method, 'install');
    expect(calls.single.arguments, {
      'viewId': 7,
      'script': 'S',
      'allowedOrigins': [_origin],
    });

    installResult = 'fallback';
    expect(await bridge.install(8, script: 'S', allowedOrigins: {_origin}, onMessage: (_) {}), BridgeMode.fallback);
  });

  test('a failed install leaves nothing registered', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: 'no_webview'));
    final bridge = BridgeChannel();
    await expectLater(
      bridge.install(1, script: 'S', allowedOrigins: {_origin}, onMessage: (_) {}),
      throwsA(isA<PlatformException>()),
    );
    expect(bridge.isInstalled(1), isFalse);
  });

  test('onMessage delivers main-frame messages from an allowed origin only', () async {
    final bridge = BridgeChannel();
    final got = <BridgeMessage>[];
    await bridge.install(3, script: 'S', allowedOrigins: {_origin}, onMessage: got.add);

    await fromNative('onMessage', {'viewId': 3, 'origin': _origin, 'isMainFrame': true, 'data': '{"type":"busy"}'});
    await fromNative('onMessage', {'viewId': 3, 'origin': _origin, 'isMainFrame': false, 'data': 'sub'});
    await fromNative('onMessage', {
      'viewId': 3,
      'origin': 'https://challenges.cloudflare.com',
      'isMainFrame': true,
      'data': 'evil',
    });
    await fromNative('onMessage', {'viewId': 4, 'origin': _origin, 'isMainFrame': true, 'data': 'other view'});
    await fromNative('onMessage', {'viewId': 3, 'origin': _origin, 'isMainFrame': true, 'data': 42});
    await fromNative('somethingElse', {'viewId': 3});

    expect(got, hasLength(1));
    expect(got.single.origin, _origin);
    expect(got.single.isMainFrame, isTrue);
    expect(got.single.data, '{"type":"busy"}');
  });

  test('uninstall stops delivery and tells the platform', () async {
    final bridge = BridgeChannel();
    final got = <BridgeMessage>[];
    await bridge.install(5, script: 'S', allowedOrigins: {_origin}, onMessage: got.add);
    await bridge.uninstall(5);
    expect(calls.last.method, 'uninstall');
    expect(calls.last.arguments, {'viewId': 5});
    await fromNative('onMessage', {'viewId': 5, 'origin': _origin, 'isMainFrame': true, 'data': 'x'});
    expect(got, isEmpty);
    expect(bridge.isInstalled(5), isFalse);
  });

  test('setKeepScreenOn', () async {
    await TltWebViewBridge.setKeepScreenOn(true);
    await TltWebViewBridge.setKeepScreenOn(false);
    expect(calls.map((c) => c.method), ['setKeepScreenOn', 'setKeepScreenOn']);
    expect(calls.map((c) => (c.arguments as Map)['on']), [true, false]);
  });

  test('BridgeMode values', () {
    expect(BridgeMode.values, [BridgeMode.documentStart, BridgeMode.fallback]);
  });
}
