// Services.production() with the real B implementations, on the plugins' in-memory test platforms: the app no
// longer stops at launch on step-0 stubs.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:tlt_family/auth/local_parent_auth.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/parent_auth.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('production() boots, a PIN can be set, and a relaunch keeps it', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    FlutterSecureStorage.setMockInitialValues({});

    final s = await Services.production();
    expect(s.auth, isA<LocalParentAuth>());
    expect(s.auth.emailFeaturesEnabled, isFalse, reason: 'host platform');
    expect(await s.auth.isPinSet(), isFalse);
    expect(s.settings.current, FamilySettings.initial());
    expect(s.time.today().totalSeconds, 0);
    expect(s.time.stateFor(ToolId.byheart).secondsLeft, isNull);
    expect(s.reports.supportedKeys(ToolId.byheart), isNull);
    expect(s.log.entries, isEmpty);
    expect(s.session.unlocked, isFalse);

    // The production default: PBKDF2 at the full iteration count, in an isolate.
    final sw = Stopwatch()..start();
    await s.auth.setInitialPin('2580');
    // ignore: avoid_print
    print('setInitialPin with the production hasher (JIT, test host): ${sw.elapsedMilliseconds} ms');
    await Future<void>.delayed(Duration.zero);
    expect(s.log.entries.single.kind, LogKind.pinSet);
    await s.settings.save(s.settings.current.copyWith(setupDone: true));

    final again = await Services.production();
    expect(await again.auth.verifyPin('2580'), isA<PinOk>());
    expect(again.settings.current.setupDone, isTrue);
    expect(again.log.entries.map((e) => e.kind), containsAll([LogKind.pinSet, LogKind.settings]));
  });
}
