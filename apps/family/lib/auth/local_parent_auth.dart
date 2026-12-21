// Owner: package B (docs/family-app/03-plan.md §4.B(a)). The class name and the open(...) signature are fixed
// (§2.8); open() gained optional, test-only named parameters after the fixed ones.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart' as config;
import '../core/parent_auth.dart';
import '../core/time.dart';
import 'pin_hash.dart';
import 'pin_throttle.dart';

/// Secure-storage keys (04 §7.1).
abstract final class SecureKeys {
  static const pin = 'pin.v1';
  static const throttle = 'pin.throttle';
  static const link = 'family.link';
  static const pendingUnlink = 'family.pendingUnlink';
  static const recoveryGrant = 'family.recoveryGrant';
  static const pendingLink = 'family.pendingLink';
  static const installId = 'installId';

  static const all = [pin, throttle, link, pendingUnlink, recoveryGrant, pendingLink, installId];
}

/// shared_preferences flag "this install has run" (an uninstall clears it; the iOS Keychain survives).
const String installedPrefsKey = 'family.v1.installed';

/// A recovery code request and a recovery grant are good this long (04 §5.4).
const Duration recoveryWindow = Duration(minutes: 15);

/// Thrown by changePin, unlinkEmail and setRecoveryAllowed when `currentPin` is not accepted: [check] is the
/// PinWrong or PinThrottled result (the try counts toward the throttle).
class CurrentPinRejected implements Exception {
  const CurrentPinRejected(this.check);
  final PinCheck check;

  @override
  String toString() => 'CurrentPinRejected($check)';
}

/// ParentAuth per docs/family-app/04-parent-auth.md §5 and §7: the PIN (PBKDF2 in Isolate.run), the throttle, the
/// email link, recovery and notices, on top of [FamilyApi].
class LocalParentAuth implements ParentAuth {
  LocalParentAuth._({
    required this.secure,
    required this.prefs,
    required this.api,
    required this.emailFeaturesEnabled,
    required this.clock,
    required this.hasher,
    required this.iterations,
    required this.platform,
    required this.installId,
  });

  /// Opens the store. Does the fresh-install wipe first: when the prefs flag `family.v1.installed` is missing,
  /// deletes every secure-storage key, makes a new installId, then sets the flag. Nothing may read secure storage
  /// before this returns. Starts (without awaiting) the retry of a pending server-side unlink.
  ///
  /// [hasher], [iterations] and [platform] are for tests.
  static Future<LocalParentAuth> open({
    required FlutterSecureStorage secure,
    required SharedPreferencesAsync prefs,
    required FamilyApi api,
    required bool emailFeaturesEnabled,
    required TimeSource clock,
    PinHasher hasher = const PinHasher(),
    int iterations = defaultPinIterations,
    String? platform,
  }) async {
    String? installId;
    final installed = await prefs.getBool(installedPrefsKey) ?? false;
    if (!installed) {
      // Fresh install (or reinstall on iOS, where the Keychain kept the old keys): wipe before anything reads.
      for (final k in SecureKeys.all) {
        await _safeDelete(secure, k);
      }
    } else {
      installId = await _safeRead(secure, SecureKeys.installId);
    }
    if (installId == null || installId.isEmpty) {
      installId = _uuidV4();
      await secure.write(key: SecureKeys.installId, value: installId);
    }
    if (!installed) await prefs.setBool(installedPrefsKey, true);

    final auth = LocalParentAuth._(
      secure: secure,
      prefs: prefs,
      api: api,
      emailFeaturesEnabled: emailFeaturesEnabled,
      clock: clock,
      hasher: hasher,
      iterations: iterations,
      platform: platform ?? config.shellPlatform,
      installId: installId,
    );
    unawaited(auth.retryPendingUnlink());
    return auth;
  }

  final FlutterSecureStorage secure;
  final SharedPreferencesAsync prefs;
  final FamilyApi api;
  final TimeSource clock;
  final PinHasher hasher;

  /// For new hashes; an older count is rehashed on the next right PIN.
  final int iterations;

  /// "ios" | "android" for /link/start.
  final String platform;

  @override
  final bool emailFeaturesEnabled;

  /// Random per installation (04 §7.1); sent with /link/start and part of the hash input.
  final String installId;

  /// Identifies this run, so a stored monotonic time is only trusted by the run that wrote it.
  final String _runId = _uuidV4();

  final StreamController<ParentAuthEvent> _events = StreamController.broadcast();

  @override
  Stream<ParentAuthEvent> get events => _events.stream;

  /// The pin_guessing notice that is being sent, if any (tests await it).
  @visibleForTesting
  Future<void>? guessNoticeInFlight;

  Future<void> _tail = Future.value();

  /// Runs [f] after every earlier call, so concurrent taps never race on secure storage.
  Future<T> _serial<T>(Future<T> Function() f) {
    final prev = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return prev.then((_) => f()).whenComplete(done.complete);
  }

  DateTime get _now => clock.wallNow();
  int get _nowMs => _now.millisecondsSinceEpoch;

  // ───────────────────────── Storage helpers ─────────────────────────

  Future<Map<String, Object?>?> _readJson(String key) async {
    final raw = await _safeRead(secure, key);
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw);
      return j is Map<String, Object?> ? j : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _writeJson(String key, Map<String, Object?> value) => secure.write(key: key, value: jsonEncode(value));

  Future<PinRecord?> _pin() async => PinRecord.fromJson(await _readJson(SecureKeys.pin));
  Future<ThrottleState> _throttle() async => ThrottleState.fromJson(await _readJson(SecureKeys.throttle));
  Future<void> _saveThrottle(ThrottleState t) => _writeJson(SecureKeys.throttle, t.toJson());
  Future<_Link?> _link() async => _Link.fromJson(await _readJson(SecureKeys.link));
  Future<void> _saveLink(_Link l) => _writeJson(SecureKeys.link, l.toJson());

  void _emit(ParentAuthEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  // ───────────────────────── PIN ─────────────────────────

  @override
  bool isWeakPin(String pin) => isWeakPinValue(pin);

  @override
  Future<bool> isPinSet() async => await _pin() != null;

  @override
  Future<void> setInitialPin(String pin) => _serial(() async {
    if (await _pin() != null) throw StateError('A PIN is already set');
    if (isWeakPin(pin)) throw ArgumentError.value(pin, 'pin', 'weak PIN');
    await _storePin(pin);
    await _saveThrottle(ThrottleState.none);
    _emit(PinSet(_now));
  });

  Future<void> _storePin(String pin) async {
    final record = await hasher.create(installId, pin, iterations, _now);
    await _writeJson(SecureKeys.pin, record.toJson());
  }

  @override
  Future<PinCheck> verifyPin(String pin) => _serial(() => _verify(pin));

  /// The PIN check with the throttle; callers hold the serial lock.
  Future<PinCheck> _verify(String pin) async {
    final record = await _pin();
    var t = await _throttle();
    final nowMs = _nowMs;
    final upMs = clock.monotonic().inMilliseconds;

    final last = t.lastWrongAt;
    if (last != null && nowMs < last && waitAfterWrong(t.wrongInARow) != null) {
      // The clock was set back during a wait: restart the wait from now (fail closed).
      t = t.copyWith(lastWrongAt: () => nowMs, lastWrongUptimeMs: () => upMs, runId: () => _runId);
      await _saveThrottle(t);
    }
    final left = t.remaining(nowMs: nowMs, uptimeMs: upMs, currentRunId: _runId);
    if (left != null) return PinThrottled(retryAfter: left);

    final ok = record != null && await hasher.verify(record, installId, pin);
    if (ok) {
      if (t.wrongInARow >= 3) {
        _emit(WrongPinStreak(DateTime.fromMillisecondsSinceEpoch(t.lastWrongAt ?? nowMs), wrongInARow: t.wrongInARow));
      }
      if (t.wrongInARow != 0 || t.lastWrongAt != null) {
        await _saveThrottle(ThrottleState(lastGuessNoticeAt: t.lastGuessNoticeAt));
      }
      await _cancelRecovery();
      if (record.iterations != iterations) await _storePin(pin);
      return const PinOk();
    }

    final n = t.wrongInARow + 1;
    t = t.copyWith(wrongInARow: n, lastWrongAt: () => nowMs, lastWrongUptimeMs: () => upMs, runId: () => _runId);
    await _saveThrottle(t);
    if (n >= guessNoticeAt) _maybeSendGuessNotice(t, n);
    return PinWrong(wrongInARow: n, waitBeforeNext: waitAfterWrong(n));
  }

  /// 04 §5.2: best effort, at most once a day, skipped (not queued) offline or without a link.
  void _maybeSendGuessNotice(ThrottleState t, int n) {
    if (!emailFeaturesEnabled || guessNoticeInFlight != null) return;
    final lastNotice = t.lastGuessNoticeAt;
    final nowMs = _nowMs;
    if (lastNotice != null && nowMs >= lastNotice && nowMs - lastNotice < const Duration(days: 1).inMilliseconds) {
      return;
    }
    late final Future<void> f;
    f = () async {
      try {
        final link = await _link();
        if (link == null) return;
        await api.notice(link.token, 'pin_guessing', tz: _tz(), detail: {'wrongTries': n});
        await _serial(() async {
          final cur = await _throttle();
          await _saveThrottle(cur.copyWith(lastGuessNoticeAt: () => nowMs));
        });
      } on NotLinked {
        await _serial(_dropLinkAfter401);
      } catch (_) {
        // Best effort.
      } finally {
        if (identical(guessNoticeInFlight, f)) guessNoticeInFlight = null;
      }
    }();
    guessNoticeInFlight = f;
  }

  /// Verifies [currentPin] for a sensitive action, or throws [CurrentPinRejected]. Callers hold the lock.
  Future<void> _requirePin(String currentPin) async {
    final check = await _verify(currentPin);
    if (check is! PinOk) throw CurrentPinRejected(check);
  }

  @override
  Future<void> changePin({required String currentPin, required String newPin}) => _serial(() async {
    await _requirePin(currentPin);
    if (isWeakPin(newPin)) throw ArgumentError.value(newPin, 'newPin', 'weak PIN');
    final link = await _link();
    if (link != null) {
      // 04 §5.3: the notice goes out first; on any failure the old PIN stays.
      if (!emailFeaturesEnabled) throw const Unavailable();
      try {
        await api.notice(link.token, 'pin_changed', tz: _tz());
      } on NotLinked {
        // The server no longer knows this device: there is no address to notify. Drop the link and go on.
        await _dropLinkAfter401();
      }
    }
    await _storePin(newPin);
    _emit(PinChanged(_now));
  });

  // ───────────────────────── Email link ─────────────────────────

  @override
  Future<LinkedEmail?> linkedEmail() async => (await _link())?.toLinkedEmail();

  @override
  Future<void> refreshLink() => _serial(() async {
    final link = await _link();
    if (link == null) throw const NotLinked();
    if (!emailFeaturesEnabled) throw const Unavailable();
    try {
      final d = await api.device(link.token);
      await _saveLink(link.copyWith(masked: d.sentTo, label: d.label));
    } on NotLinked {
      await _dropLinkAfter401();
      rethrow;
    }
  });

  /// The server answered 401: the link is gone there. Forget it here (nothing to delete on the server).
  Future<void> _dropLinkAfter401() async {
    if (await _link() == null) return;
    await _safeDelete(secure, SecureKeys.link);
    await _safeDelete(secure, SecureKeys.recoveryGrant);
    _emit(EmailRemoved(_now, pendingServerDelete: false));
  }

  @override
  Future<CodeSent> startEmailVerification(String email, {String? deviceLabel}) async {
    if (!emailFeaturesEnabled) throw const Unavailable();
    final e = email.trim();
    final label = _cleanLabel(deviceLabel) ?? defaultDeviceLabel(platform);
    final sent = await api.linkStart(email: e, installId: installId, platform: platform, label: label);
    // Kept in secure storage, not memory: the parent leaves the app to read the email, and the system may close it.
    final nowMs = _nowMs;
    await _serial(
      () => _writeJson(
        SecureKeys.pendingLink,
        _PendingLink(
          email: e,
          label: label,
          sentTo: sent.sentTo,
          startedAt: nowMs,
          expiresAt: nowMs + sent.expiresIn.inMilliseconds,
        ).toJson(),
      ),
    );
    return sent;
  }

  /// The stored link in progress while its code is still good; deletes a stale one. Callers hold the lock.
  Future<_PendingLink?> _validPendingLink() async {
    final raw = await _readJson(SecureKeys.pendingLink);
    if (raw == null) return null;
    final p = _PendingLink.fromJson(raw);
    final nowMs = _nowMs;
    // A clock set back before the start counts as stale, like the recovery grant.
    if (p != null && nowMs >= p.startedAt && nowMs <= p.expiresAt) return p;
    await _safeDelete(secure, SecureKeys.pendingLink);
    return null;
  }

  @override
  Future<PendingCode?> pendingEmailLink() => _serial(() async {
    if (!emailFeaturesEnabled) return null;
    final p = await _validPendingLink();
    return p == null
        ? null
        : PendingCode(sentTo: p.sentTo, expiresAt: DateTime.fromMillisecondsSinceEpoch(p.expiresAt));
  });

  @override
  Future<void> cancelEmailVerification() => _serial(() => _safeDelete(secure, SecureKeys.pendingLink));

  @override
  Future<LinkedEmail> confirmEmailCode(String code) => _serial(() async {
    final pending = await _validPendingLink();
    if (pending == null) throw const CodeExpired();
    if (!emailFeaturesEnabled) throw const Unavailable();
    final ({String deviceId, String token}) r;
    try {
      r = await api.linkConfirm(email: pending.email, installId: installId, code: code.trim());
    } on CodeExpired {
      // Superseded or too many tries: this code is dead, so don't bring its screen back.
      await _safeDelete(secure, SecureKeys.pendingLink);
      rethrow;
    }
    final old = await _link();
    final link = _Link(
      deviceId: r.deviceId,
      token: r.token,
      email: pending.email,
      masked: maskEmail(pending.email),
      label: pending.label,
      recoveryAllowed: old?.recoveryAllowed ?? true,
    );
    await _saveLink(link);
    await _safeDelete(secure, SecureKeys.pendingLink);
    _emit(EmailLinked(_now, masked: link.masked));
    return link.toLinkedEmail();
  });

  @override
  Future<void> unlinkEmail({required String currentPin}) => _serial(() async {
    await _requirePin(currentPin);
    final link = await _link();
    if (link == null) return;
    // 04 §5.6: wiped locally either way; the token is kept only as a pending server delete.
    await secure.write(key: SecureKeys.pendingUnlink, value: link.token);
    await _safeDelete(secure, SecureKeys.link);
    await _safeDelete(secure, SecureKeys.recoveryGrant);
    final deleted = await _deleteOnServer(link.token);
    if (deleted) await _safeDelete(secure, SecureKeys.pendingUnlink);
    _emit(EmailRemoved(_now, pendingServerDelete: !deleted));
  });

  /// Whether a removed email still has to be deleted on the server.
  Future<bool> hasPendingUnlink() async => await _safeRead(secure, SecureKeys.pendingUnlink) != null;

  /// Sends a pending `DELETE /device`. Called by open() on every launch, without awaiting. The network call runs
  /// outside the lock so a PIN check never waits for it. True when nothing is pending any more.
  Future<bool> retryPendingUnlink() async {
    final token = await _safeRead(secure, SecureKeys.pendingUnlink);
    if (token == null) return true;
    if (!await _deleteOnServer(token)) return false;
    await _serial(() async {
      // Only if no newer unlink replaced it meanwhile.
      if (await _safeRead(secure, SecureKeys.pendingUnlink) == token) {
        await _safeDelete(secure, SecureKeys.pendingUnlink);
      }
    });
    return true;
  }

  /// True when the server no longer has the device (deleted now, or already gone).
  Future<bool> _deleteOnServer(String token) async {
    if (!emailFeaturesEnabled) return false;
    try {
      await api.deleteDevice(token);
    } on NotLinked {
      // Already gone on the server.
    } catch (_) {
      return false;
    }
    return true;
  }

  @override
  Future<void> setRecoveryAllowed(bool allowed, {required String currentPin}) => _serial(() async {
    await _requirePin(currentPin);
    final link = await _link();
    if (link == null) throw const NotLinked();
    if (link.recoveryAllowed == allowed) return;
    await _saveLink(link.copyWith(recoveryAllowed: allowed));
    if (!allowed) await _cancelRecovery();
    _emit(RecoverySwitched(_now, allowed: allowed));
  });

  // ───────────────────────── Forgot PIN ─────────────────────────

  @override
  Future<bool> canRecoverByEmail() async {
    if (!emailFeaturesEnabled) return false;
    final link = await _link();
    return link != null && link.recoveryAllowed;
  }

  @override
  Future<CodeSent> startRecovery() => _serial(() async {
    final link = await _link();
    if (!emailFeaturesEnabled || link == null || !link.recoveryAllowed) throw const RecoveryNotAllowed();
    try {
      final sent = await api.recoverStart(link.token, tz: _tz());
      await _saveLink(link.copyWith(recoveryStartedAt: () => _nowMs));
      return sent;
    } on NotLinked {
      await _dropLinkAfter401();
      rethrow;
    }
  });

  @override
  Future<RecoveryGrant> confirmRecoveryCode(String code) => _serial(() async {
    final link = await _link();
    if (!emailFeaturesEnabled || link == null || !link.recoveryAllowed) throw const RecoveryNotAllowed();
    final started = link.recoveryStartedAt;
    final nowMs = _nowMs;
    if (started == null || nowMs < started || nowMs - started > recoveryWindow.inMilliseconds) {
      // Never asked, cancelled by a right PIN, or too old.
      throw const CodeExpired();
    }
    try {
      await api.recoverConfirm(link.token, code.trim(), tz: _tz());
    } on CodeExpired {
      await _saveLink(link.copyWith(recoveryStartedAt: () => null));
      rethrow;
    } on NotLinked {
      await _dropLinkAfter401();
      rethrow;
    }
    // The server sent the reset notice before answering 200. Hold the grant so a killed app can resume.
    final grant = RecoveryGrant(grantedAt: DateTime.fromMillisecondsSinceEpoch(nowMs));
    await _writeJson(SecureKeys.recoveryGrant, {'grantedAt': nowMs});
    await _saveLink(link.copyWith(recoveryStartedAt: () => null));
    return grant;
  });

  @override
  Future<PendingCode?> pendingRecoveryCode() => _serial(() async {
    final link = await _link();
    if (!emailFeaturesEnabled || link == null || !link.recoveryAllowed) return null;
    final started = link.recoveryStartedAt;
    final nowMs = _nowMs;
    if (started == null || nowMs < started || nowMs - started > recoveryWindow.inMilliseconds) return null;
    // Only one recovery code is waiting at a time: a grant means it was already used.
    if (await _validGrantMs() != null) return null;
    return PendingCode(
      sentTo: link.masked,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(started + recoveryWindow.inMilliseconds),
    );
  });

  @override
  Future<RecoveryGrant?> pendingRecoveryGrant() => _serial(() async {
    final at = await _validGrantMs();
    return at == null ? null : RecoveryGrant(grantedAt: DateTime.fromMillisecondsSinceEpoch(at));
  });

  /// The stored grant time when it is still good; deletes a stale one.
  Future<int?> _validGrantMs() async {
    final j = await _readJson(SecureKeys.recoveryGrant);
    if (j == null) return null;
    final at = j['grantedAt'];
    final nowMs = _nowMs;
    // A clock before the grant counts as expired (fail closed).
    if (at is int && nowMs >= at && nowMs - at <= recoveryWindow.inMilliseconds) return at;
    await _safeDelete(secure, SecureKeys.recoveryGrant);
    return null;
  }

  @override
  Future<void> setPinWithGrant(RecoveryGrant grant, String newPin) => _serial(() async {
    final at = await _validGrantMs();
    if (at == null || at != grant.grantedAt.millisecondsSinceEpoch) throw const CodeExpired();
    if (isWeakPin(newPin)) throw ArgumentError.value(newPin, 'newPin', 'weak PIN');
    await _storePin(newPin);
    final t = await _throttle();
    if (t.wrongInARow >= 3) {
      _emit(WrongPinStreak(DateTime.fromMillisecondsSinceEpoch(t.lastWrongAt ?? at), wrongInARow: t.wrongInARow));
    }
    await _saveThrottle(ThrottleState(lastGuessNoticeAt: t.lastGuessNoticeAt));
    await _safeDelete(secure, SecureKeys.recoveryGrant);
    _emit(PinResetByEmail(_now));
  });

  /// A right PIN forgets a pending recovery request and grant (04 §5.2).
  Future<void> _cancelRecovery() async {
    final link = await _link();
    if (link != null && link.recoveryStartedAt != null) await _saveLink(link.copyWith(recoveryStartedAt: () => null));
    if (await _safeRead(secure, SecureKeys.recoveryGrant) != null) {
      await _safeDelete(secure, SecureKeys.recoveryGrant);
    }
  }

  String? _tz() => tzForOffset(_now.timeZoneOffset);

  /// Closes the event stream (tests).
  @visibleForTesting
  Future<void> close() => _events.close();
}

/// The `family.pendingLink` record: a link code that was emailed and not yet typed (04 §5.5). The full address is
/// needed for /link/confirm; secure storage already holds it in `family.link` once linked.
class _PendingLink {
  const _PendingLink({
    required this.email,
    required this.label,
    required this.sentTo,
    required this.startedAt,
    required this.expiresAt,
  });

  final String email;
  final String label;
  final String sentTo;
  final int startedAt;
  final int expiresAt;

  Map<String, Object?> toJson() => {
    'email': email,
    'label': label,
    'sentTo': sentTo,
    'startedAt': startedAt,
    'expiresAt': expiresAt,
  };

  static _PendingLink? fromJson(Map<String, Object?> j) {
    final email = j['email'];
    final label = j['label'];
    final sentTo = j['sentTo'];
    final startedAt = j['startedAt'];
    final expiresAt = j['expiresAt'];
    if (email is! String || label is! String || startedAt is! int || expiresAt is! int) return null;
    return _PendingLink(
      email: email,
      label: label,
      sentTo: sentTo is String ? sentTo : maskEmail(email),
      startedAt: startedAt,
      expiresAt: expiresAt,
    );
  }
}

/// The `family.link` record (04 §7.1), plus the masked address shown in the parent area and the time a recovery
/// code was asked for (so a killed app can still take the code; a right PIN clears it).
class _Link {
  const _Link({
    required this.deviceId,
    required this.token,
    required this.email,
    required this.masked,
    required this.label,
    required this.recoveryAllowed,
    this.recoveryStartedAt,
  });

  final String deviceId;
  final String token;
  final String email;
  final String masked;
  final String label;
  final bool recoveryAllowed;
  final int? recoveryStartedAt;

  LinkedEmail toLinkedEmail() => LinkedEmail(masked: masked, label: label, recoveryAllowed: recoveryAllowed);

  _Link copyWith({String? masked, String? label, bool? recoveryAllowed, int? Function()? recoveryStartedAt}) => _Link(
    deviceId: deviceId,
    token: token,
    email: email,
    masked: masked ?? this.masked,
    label: label ?? this.label,
    recoveryAllowed: recoveryAllowed ?? this.recoveryAllowed,
    recoveryStartedAt: recoveryStartedAt != null ? recoveryStartedAt() : this.recoveryStartedAt,
  );

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'token': token,
    'email': email,
    'masked': masked,
    'label': label,
    'recoveryAllowed': recoveryAllowed,
    'recoveryStartedAt': recoveryStartedAt,
  };

  static _Link? fromJson(Map<String, Object?>? j) {
    if (j == null) return null;
    final deviceId = j['deviceId'];
    final token = j['token'];
    final email = j['email'];
    if (deviceId is! String || token is! String || token.isEmpty || email is! String) return null;
    final masked = j['masked'];
    final label = j['label'];
    final started = j['recoveryStartedAt'];
    return _Link(
      deviceId: deviceId,
      token: token,
      email: email,
      masked: masked is String ? masked : maskEmail(email),
      label: label is String ? label : '',
      recoveryAllowed: j['recoveryAllowed'] != false,
      recoveryStartedAt: started is int ? started : null,
    );
  }
}

/// A read that treats a storage error (e.g. an Android Keystore value that can't be decrypted any more) as
/// absent. Losing the PIN that way is the same as a reinstall, which the threat model accepts; crashing at launch
/// would brick the app.
Future<String?> _safeRead(FlutterSecureStorage s, String key) async {
  try {
    return await s.read(key: key);
  } catch (e) {
    debugPrint('secure storage read $key failed: $e');
    return null;
  }
}

Future<void> _safeDelete(FlutterSecureStorage s, String key) async {
  try {
    await s.delete(key: key);
  } catch (e) {
    debugPrint('secure storage delete $key failed: $e');
  }
}

String _uuidV4() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// The device name when the parent gives none (no device-info dependency in v1).
String defaultDeviceLabel(String platform) => platform == 'ios' ? 'iPhone or iPad' : 'Android device';

/// Trimmed, control characters removed, at most 40 characters (FAMILY.LABEL_MAX_LENGTH); null when empty.
String? _cleanLabel(String? label) {
  if (label == null) return null;
  final s = label.replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), '').trim();
  if (s.isEmpty) return null;
  return s.length > 40 ? s.substring(0, 40) : s;
}

/// "yossi@gmail.com" → "y•••@gmail.com" (like the worker's maskEmail; the server's masked form replaces it on the
/// next refreshLink).
String maskEmail(String email) {
  final at = email.lastIndexOf('@');
  if (at <= 0) return '•••';
  return '${email[0]}•••${email.substring(at)}';
}

/// An IANA zone for the email times. Dart has no IANA zone name without a plugin, so a whole-hour offset becomes
/// `Etc/GMT∓N` (the sign is inverted in those names) and anything else is left out (the server uses UTC). The
/// time in the email is right for the moment it is sent.
String? tzForOffset(Duration offset) {
  if (offset.inMinutes % 60 != 0) return null;
  final h = offset.inHours;
  if (h == 0) return 'UTC';
  if (h < -12 || h > 14) return null;
  return h > 0 ? 'Etc/GMT-$h' : 'Etc/GMT+${-h}';
}
