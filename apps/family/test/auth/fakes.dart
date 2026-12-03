// Test fakes shared by package B's tests: in-memory prefs and secure storage, a settable TimeSource, a recording
// FamilyApi.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tlt_family/core/parent_auth.dart';
import 'package:tlt_family/core/time.dart';

/// SharedPreferencesAsync in memory. A reinstall is a new MemPrefs.
class MemPrefs extends Fake implements SharedPreferencesAsync {
  final Map<String, Object> values = {};

  @override
  Future<String?> getString(String key) async => values[key] as String?;

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;

  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

/// FlutterSecureStorage in memory. [log] records writes and deletes in order ("write:key", "delete:key").
class MemSecure extends Fake implements FlutterSecureStorage {
  final Map<String, String> values = {};
  final List<String> log;

  MemSecure({List<String>? log}) : log = log ?? [];

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    log.add('write:$key');
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    log.add('delete:$key');
    values.remove(key);
  }

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    log.add('deleteAll');
    values.clear();
  }
}

/// A TimeSource whose wall and monotonic clocks are set by hand. [elapsed] ties both clocks to fake_async's
/// elapsed time (they then read wall + elapsed and mono + elapsed).
class FakeTimeSource implements TimeSource {
  FakeTimeSource(this.wall, {this.elapsed});

  DateTime wall;
  Duration mono = Duration.zero;
  final Duration Function()? elapsed;

  @override
  DateTime wallNow() => elapsed == null ? wall : wall.add(elapsed!());

  @override
  Duration monotonic() => elapsed == null ? mono : mono + elapsed!();

  /// Both clocks move by [d] (time passing normally; only for the non-fake_async mode).
  void advance(Duration d) {
    wall = wall.add(d);
    mono += d;
  }
}

/// A FamilyApi that records calls in [calls] (shared with MemSecure's log when given) and answers from the
/// fields; set [error] to make the next calls throw.
class FakeFamilyApi implements FamilyApi {
  FakeFamilyApi({List<String>? calls}) : calls = calls ?? [];

  final List<String> calls;
  Object? error;

  /// Per-route errors (route name → error), checked before [error].
  final Map<String, Object> errors = {};
  final List<Map<String, Object?>> notices = [];
  String token = 'tok-1';
  int tokenCounter = 1;

  Future<void> _maybeThrow(String route) async {
    calls.add('api:$route');
    final e = errors[route] ?? error;
    if (e != null) throw e;
  }

  @override
  Future<CodeSent> linkStart({
    required String email,
    required String installId,
    required String platform,
    required String label,
  }) async {
    await _maybeThrow('linkStart');
    return CodeSent(
      sentTo: '${email[0]}•••${email.substring(email.indexOf('@'))}',
      expiresIn: const Duration(minutes: 15),
    );
  }

  @override
  Future<({String deviceId, String token})> linkConfirm({
    required String email,
    required String installId,
    required String code,
  }) async {
    await _maybeThrow('linkConfirm');
    token = 'tok-${tokenCounter++}';
    return (deviceId: 'dev-1', token: token);
  }

  @override
  Future<CodeSent> recoverStart(String token, {String? tz}) async {
    await _maybeThrow('recoverStart');
    return const CodeSent(sentTo: 'p•••@example.com', expiresIn: Duration(minutes: 15));
  }

  @override
  Future<void> recoverConfirm(String token, String code, {String? tz}) async {
    await _maybeThrow('recoverConfirm');
  }

  @override
  Future<void> notice(String token, String kind, {String? tz, Map<String, Object?>? detail}) async {
    await _maybeThrow('notice:$kind');
    notices.add({'token': token, 'kind': kind, 'detail': detail});
  }

  @override
  Future<({String sentTo, String label, DateTime linkedAt})> device(String token) async {
    await _maybeThrow('device');
    return (sentTo: 'p•••@example.com', label: 'Server label', linkedAt: DateTime(2026));
  }

  final List<String> deleted = [];

  @override
  Future<void> deleteDevice(String token) async {
    await _maybeThrow('deleteDevice');
    deleted.add(token);
  }
}
