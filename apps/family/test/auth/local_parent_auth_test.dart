import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/auth/local_parent_auth.dart';
import 'package:tlt_family/auth/pin_hash.dart';
import 'package:tlt_family/core/parent_auth.dart';

import 'fakes.dart';

const _pin = '2580';
const _newPin = '1397';

class Rig {
  Rig() {
    secure = MemSecure(log: calls);
    api = FakeFamilyApi(calls: calls);
  }

  final List<String> calls = [];
  late MemSecure secure;
  MemPrefs prefs = MemPrefs();
  late FakeFamilyApi api;
  final clock = FakeTimeSource(DateTime(2026, 12, 3, 10));
  bool email = true;
  int iterations = 64;

  /// A new app instance on the same storage (an app kill and relaunch).
  Future<LocalParentAuth> open() => LocalParentAuth.open(
    secure: secure,
    prefs: prefs,
    api: api,
    emailFeaturesEnabled: email,
    clock: clock,
    hasher: PinHasher.inline,
    iterations: iterations,
    platform: 'ios',
  );

  Future<LocalParentAuth> openWithPin() async {
    final a = await open();
    await a.setInitialPin(_pin);
    return a;
  }

  Future<void> link(LocalParentAuth a) async {
    await a.startEmailVerification('parent@example.com', deviceLabel: 'Tablet');
    await a.confirmEmailCode('123456');
  }
}

Future<void> _wrong(LocalParentAuth a, int times, FakeTimeSource clock) async {
  for (var i = 0; i < times; i++) {
    var r = await a.verifyPin('0001');
    if (r is PinThrottled) {
      clock.advance(r.retryAfter);
      r = await a.verifyPin('0001');
    }
    expect(r, isA<PinWrong>());
  }
}

void main() {
  group('storage and install', () {
    test('the hash is stored and the PIN never is', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      expect(await a.isPinSet(), isTrue);
      final rec = jsonDecode(rig.secure.values[SecureKeys.pin]!) as Map<String, Object?>;
      expect(rec['alg'], 'pbkdf2-sha256');
      expect(rec['iterations'], 64);
      expect(base64.decode(rec['salt']! as String), hasLength(16));
      expect(base64.decode(rec['hash']! as String), hasLength(32));
      for (final v in [...rig.secure.values.values, ...rig.prefs.values.values.map((x) => '$x')]) {
        expect(v.contains(_pin), isFalse, reason: v);
      }
      expect(await a.verifyPin(_pin), isA<PinOk>());
      expect(await a.verifyPin('2581'), isA<PinWrong>());
    });

    test('the hash input is family-pin:<installId>:<pin>', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      final rec = PinRecord.fromJson(jsonDecode(rig.secure.values[SecureKeys.pin]!))!;
      final expected = await PinHasher.inline.derive(a.installId, _pin, rec.salt, rec.iterations);
      expect(rec.hash, expected);
      expect(PinHasher.input('abc', '1234'), 'family-pin:abc:1234');
    });

    test('the default hasher runs in an isolate', () async {
      final h = await const PinHasher().derive('id', '1234', List.filled(16, 1), 10);
      expect(h, await PinHasher.inline.derive('id', '1234', List.filled(16, 1), 10));
      expect(defaultPinIterations, greaterThanOrEqualTo(10000));
    });

    test('a relaunch keeps the PIN and installId', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      final b = await rig.open();
      expect(b.installId, a.installId);
      expect(await b.verifyPin(_pin), isA<PinOk>());
    });

    test('fresh-install wipe: keychain kept, prefs empty (iOS reinstall) → the PIN and link are gone', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      rig.prefs = MemPrefs(); // uninstall clears app storage, the Keychain survives
      final b = await rig.open();
      expect(await b.isPinSet(), isFalse);
      expect(await b.linkedEmail(), isNull);
      expect(b.installId, isNot(a.installId));
      expect(rig.secure.values.keys, [SecureKeys.installId]);
      expect(rig.prefs.values[installedPrefsKey], isTrue);
      await b.setInitialPin(_newPin);
      expect(await b.verifyPin(_newPin), isA<PinOk>());
    });

    test('weak PINs', () async {
      final a = await Rig().open();
      for (final w in ['0000', '1111', '1234', '4321', '0123', '6789', '9876', '3210', '123', '12345', 'abcd']) {
        expect(a.isWeakPin(w), isTrue, reason: w);
      }
      for (final ok in ['2580', '1397', '1123', '1357', '9780']) {
        expect(a.isWeakPin(ok), isFalse, reason: ok);
      }
      expect(() => a.setInitialPin('1234'), throwsArgumentError);
    });

    test('setInitialPin only once', () async {
      final a = await Rig().openWithPin();
      expect(() => a.setInitialPin(_newPin), throwsStateError);
    });

    test('a changed iteration count rehashes on the next right PIN', () async {
      final rig = Rig();
      await rig.openWithPin();
      rig.iterations = 128;
      final b = await rig.open();
      expect(await b.verifyPin(_pin), isA<PinOk>());
      expect(PinRecord.fromJson(jsonDecode(rig.secure.values[SecureKeys.pin]!))!.iterations, 128);
      expect(await b.verifyPin(_pin), isA<PinOk>());
    });
  });

  group('throttle', () {
    test('full schedule: none for 1–4, then 30 s, 1 min, 5 min, 15 min, 1 h', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      final waits = <Duration?>[];
      for (var i = 1; i <= 11; i++) {
        final pending = await a.verifyPin('0001');
        late PinWrong r;
        if (pending is PinThrottled) {
          // Exactly the announced wait.
          expect(pending.retryAfter, waits.last);
          rig.clock.advance(pending.retryAfter - const Duration(seconds: 1));
          expect(await a.verifyPin(_pin), isA<PinThrottled>(), reason: 'even the right PIN waits');
          rig.clock.advance(const Duration(seconds: 1));
          r = await a.verifyPin('0001') as PinWrong;
        } else {
          r = pending as PinWrong;
        }
        expect(r.wrongInARow, i);
        waits.add(r.waitBeforeNext);
      }
      expect(waits, [
        null,
        null,
        null,
        null,
        const Duration(seconds: 30),
        const Duration(minutes: 1),
        const Duration(minutes: 5),
        const Duration(minutes: 15),
        const Duration(hours: 1),
        const Duration(hours: 1),
        const Duration(hours: 1),
      ]);
      rig.clock.advance(const Duration(hours: 1));
      expect(await a.verifyPin(_pin), isA<PinOk>());
      final r = await a.verifyPin('0001') as PinWrong;
      expect(r.wrongInARow, 1, reason: 'a right PIN resets the counter');
    });

    test('clock set back during a wait stays locked (the wait restarts)', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await _wrong(a, 5, rig.clock); // 30 s wait
      rig.clock.advance(const Duration(seconds: 20));
      rig.clock.wall = rig.clock.wall.subtract(const Duration(hours: 2));
      final r = await a.verifyPin(_pin);
      expect(r, isA<PinThrottled>());
      expect((r as PinThrottled).retryAfter, const Duration(seconds: 30));
      // Also after a kill: the stored lastWrongAt moved to the new "now".
      final b = await rig.open();
      rig.clock.wall = rig.clock.wall.add(const Duration(seconds: 10));
      expect(await b.verifyPin(_pin), isA<PinThrottled>());
      rig.clock.wall = rig.clock.wall.add(const Duration(seconds: 20));
      expect(await b.verifyPin(_pin), isA<PinOk>());
    });

    test('clock set forward inside the same run does not shorten the wait', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await _wrong(a, 5, rig.clock);
      rig.clock.wall = rig.clock.wall.add(const Duration(days: 1));
      rig.clock.mono += const Duration(seconds: 5);
      final r = await a.verifyPin(_pin);
      expect(r, isA<PinThrottled>());
      expect((r as PinThrottled).retryAfter, const Duration(seconds: 25));
    });

    test('the throttle survives a relaunch', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await _wrong(a, 6, rig.clock); // 1 min
      final b = await rig.open();
      expect(await b.verifyPin(_pin), isA<PinThrottled>());
      rig.clock.advance(const Duration(minutes: 1));
      expect(await b.verifyPin(_pin), isA<PinOk>());
    });

    test('pin_guessing notice at 10 in a row, at most once a day, skipped offline', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await _wrong(a, 9, rig.clock);
      expect(rig.api.notices, isEmpty);
      await _wrong(a, 1, rig.clock);
      await a.guessNoticeInFlight;
      expect(rig.api.notices, [
        {
          'token': 'tok-1',
          'kind': 'pin_guessing',
          'detail': {'wrongTries': 10},
        },
      ]);
      await _wrong(a, 2, rig.clock); // 11, 12 the same day
      await a.guessNoticeInFlight;
      expect(rig.api.notices, hasLength(1));
      rig.clock.advance(const Duration(hours: 23));
      await _wrong(a, 1, rig.clock);
      await a.guessNoticeInFlight;
      expect(rig.api.notices, hasLength(2), reason: 'a day after the first notice');

      // Offline: skipped, not queued, and not counted as sent.
      rig.clock.advance(const Duration(days: 1));
      rig.api.error = const Unavailable();
      await _wrong(a, 1, rig.clock);
      await a.guessNoticeInFlight;
      rig.api.error = null;
      expect(rig.api.notices, hasLength(2));
      await _wrong(a, 1, rig.clock);
      await a.guessNoticeInFlight;
      expect(rig.api.notices, hasLength(3), reason: 'tried again on the next wrong PIN once online');
    });

    test('no notice without a linked email', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await _wrong(a, 10, rig.clock);
      await a.guessNoticeInFlight;
      expect(rig.calls.where((c) => c.startsWith('api:')), isEmpty);
    });
  });

  group('change PIN', () {
    test('without an email: stored at once', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await a.changePin(currentPin: _pin, newPin: _newPin);
      expect(await a.verifyPin(_newPin), isA<PinOk>());
      expect(await a.verifyPin(_pin), isA<PinWrong>());
    });

    test('wrong current PIN is refused and counts as a wrong try', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await expectLater(
        a.changePin(currentPin: '0001', newPin: _newPin),
        throwsA(isA<CurrentPinRejected>().having((e) => e.check, 'check', isA<PinWrong>())),
      );
      expect(await a.verifyPin(_pin), isA<PinOk>());
      expect(() => a.changePin(currentPin: _pin, newPin: '1111'), throwsArgumentError);
    });

    test('with an email: the notice is sent before the new PIN is saved', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      rig.calls.clear();
      await a.changePin(currentPin: _pin, newPin: _newPin);
      final notice = rig.calls.indexOf('api:notice:pin_changed');
      final write = rig.calls.indexOf('write:${SecureKeys.pin}');
      expect(notice, greaterThanOrEqualTo(0));
      expect(write, greaterThan(notice));
      expect(await a.verifyPin(_newPin), isA<PinOk>());
    });

    for (final err in [const EmailNotSent(), const Unavailable(), const RateLimited()]) {
      test('${err.runtimeType} keeps the old PIN', () async {
        final rig = Rig();
        final a = await rig.openWithPin();
        await rig.link(a);
        rig.api.errors['notice:pin_changed'] = err;
        rig.calls.clear();
        await expectLater(
          a.changePin(currentPin: _pin, newPin: _newPin),
          throwsA(predicate((e) => e.runtimeType == err.runtimeType)),
        );
        expect(rig.calls, isNot(contains('write:${SecureKeys.pin}')));
        expect(await a.verifyPin(_pin), isA<PinOk>());
        expect(await a.verifyPin(_newPin), isA<PinWrong>());
      });
    }

    test('email linked but email features off: Unavailable, old PIN kept', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      rig.email = false;
      final b = await rig.open();
      await expectLater(b.changePin(currentPin: _pin, newPin: _newPin), throwsA(isA<Unavailable>()));
      expect(await b.verifyPin(_pin), isA<PinOk>());
    });
  });

  group('email link', () {
    test('link, refresh, recovery switch', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      expect(await a.linkedEmail(), isNull);
      expect(await a.canRecoverByEmail(), isFalse);
      final sent = await a.startEmailVerification(' parent@example.com ', deviceLabel: 'Tablet\u0007');
      expect(sent.sentTo, 'p•••@example.com');
      final l = await a.confirmEmailCode('123456');
      expect(l.masked, 'p•••@example.com');
      expect(l.label, 'Tablet');
      expect(l.recoveryAllowed, isTrue);
      expect(await a.canRecoverByEmail(), isTrue);
      await a.refreshLink();
      expect((await a.linkedEmail())!.label, 'Server label');

      await expectLater(a.setRecoveryAllowed(false, currentPin: '0001'), throwsA(isA<CurrentPinRejected>()));
      await a.setRecoveryAllowed(false, currentPin: _pin);
      expect((await a.linkedEmail())!.recoveryAllowed, isFalse);
      expect(await a.canRecoverByEmail(), isFalse);
      await expectLater(a.startRecovery(), throwsA(isA<RecoveryNotAllowed>()));
    });

    test('confirm without a start is CodeExpired; email features off is Unavailable', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await expectLater(a.confirmEmailCode('123456'), throwsA(isA<CodeExpired>()));
      rig.email = false;
      final b = await rig.open();
      await expectLater(b.startEmailVerification('p@example.com'), throwsA(isA<Unavailable>()));
      expect(await b.canRecoverByEmail(), isFalse);
    });

    test('a link code survives an app kill until it is confirmed', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      expect(await a.pendingEmailLink(), isNull);
      await a.startEmailVerification('parent@example.com', deviceLabel: 'Tablet');

      final b = await rig.open(); // killed while the parent read the email
      rig.clock.advance(const Duration(minutes: 5));
      final p = await b.pendingEmailLink();
      expect(p!.sentTo, 'p•••@example.com');
      expect(p.expiresAt, DateTime(2026, 12, 3, 10, 15));
      final l = await b.confirmEmailCode('123456');
      expect(l.label, 'Tablet');
      expect(await b.pendingEmailLink(), isNull);
      expect(rig.secure.values.containsKey(SecureKeys.pendingLink), isFalse);
    });

    test('a pending link code ends at its expiry, on cancel, on a dead code, or on a clock set back', () async {
      final rig = Rig();
      final a = await rig.openWithPin();

      await a.startEmailVerification('parent@example.com');
      rig.clock.advance(const Duration(minutes: 15, seconds: 1));
      expect(await a.pendingEmailLink(), isNull);
      await expectLater(a.confirmEmailCode('123456'), throwsA(isA<CodeExpired>()));

      await a.startEmailVerification('parent@example.com');
      await a.cancelEmailVerification();
      expect(await a.pendingEmailLink(), isNull);

      await a.startEmailVerification('parent@example.com');
      rig.api.errors['linkConfirm'] = const InvalidCode(attemptsLeft: 4);
      await expectLater(a.confirmEmailCode('000000'), throwsA(isA<InvalidCode>()));
      expect(await a.pendingEmailLink(), isNotNull, reason: 'a wrong code keeps the step');
      rig.api.errors['linkConfirm'] = const CodeExpired();
      await expectLater(a.confirmEmailCode('000000'), throwsA(isA<CodeExpired>()));
      expect(await a.pendingEmailLink(), isNull);
      rig.api.errors.clear();

      await a.startEmailVerification('parent@example.com');
      rig.clock.wall = rig.clock.wall.subtract(const Duration(hours: 1));
      expect(await a.pendingEmailLink(), isNull);
    });

    test('refreshLink on 401 clears the link and throws NotLinked', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      rig.api.errors['device'] = const NotLinked();
      await expectLater(a.refreshLink(), throwsA(isA<NotLinked>()));
      expect(await a.linkedEmail(), isNull);
    });

    test('unlink online deletes on the server', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await a.unlinkEmail(currentPin: _pin);
      expect(await a.linkedEmail(), isNull);
      expect(rig.api.deleted, ['tok-1']);
      expect(await a.hasPendingUnlink(), isFalse);
    });

    test('unlink offline leaves a pending delete that is sent on the next launch', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      final events = <ParentAuthEvent>[];
      a.events.listen(events.add);
      rig.api.errors['deleteDevice'] = const Unavailable();
      await a.unlinkEmail(currentPin: _pin);
      expect(await a.linkedEmail(), isNull);
      expect(rig.secure.values[SecureKeys.pendingUnlink], 'tok-1');
      expect(events.single, isA<EmailRemoved>().having((e) => e.pendingServerDelete, 'pending', isTrue));

      // Still offline at the next launch: kept.
      final b = await rig.open();
      expect(await b.retryPendingUnlink(), isFalse);
      expect(await b.hasPendingUnlink(), isTrue);

      rig.api.errors.clear();
      final c = await rig.open(); // open() retries without awaiting
      await c.retryPendingUnlink();
      expect(rig.api.deleted, contains('tok-1'));
      expect(await c.hasPendingUnlink(), isFalse);
    });

    test('a 401 on the pending delete counts as done', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      rig.api.errors['deleteDevice'] = const Unavailable();
      await a.unlinkEmail(currentPin: _pin);
      rig.api.errors['deleteDevice'] = const NotLinked();
      expect(await a.retryPendingUnlink(), isTrue);
      expect(await a.hasPendingUnlink(), isFalse);
    });
  });

  group('recovery', () {
    test('start → confirm → app killed → grant resumes → new PIN', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await _wrong(a, 3, rig.clock);
      final sent = await a.startRecovery();
      expect(sent.sentTo, 'p•••@example.com');
      final grant = await a.confirmRecoveryCode('654321');

      final b = await rig.open(); // killed between confirm and the new PIN
      final events = <ParentAuthEvent>[];
      b.events.listen(events.add);
      rig.clock.advance(const Duration(minutes: 10));
      final resumed = await b.pendingRecoveryGrant();
      expect(resumed, isNotNull);
      expect(resumed!.grantedAt, grant.grantedAt);
      await b.setPinWithGrant(resumed, _newPin);
      expect(await b.verifyPin(_newPin), isA<PinOk>());
      expect(await b.verifyPin(_pin), isA<PinWrong>());
      expect(await b.pendingRecoveryGrant(), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(events.map((e) => e.runtimeType), containsAllInOrder([WrongPinStreak, PinResetByEmail]));
      // The settings and the link are kept.
      expect(await b.linkedEmail(), isNotNull);
    });

    test('a recovery code asked for before an app kill can still be typed', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      expect(await a.pendingRecoveryCode(), isNull);
      await a.startRecovery();

      final b = await rig.open();
      rig.clock.advance(const Duration(minutes: 10));
      final p = await b.pendingRecoveryCode();
      expect(p!.sentTo, 'p•••@example.com');
      await b.confirmRecoveryCode('654321');
      expect(await b.pendingRecoveryCode(), isNull, reason: 'used: the grant takes over');

      await b.startRecovery();
      rig.clock.advance(const Duration(minutes: 15, seconds: 1));
      expect(await b.pendingRecoveryCode(), isNull);
    });

    test('the grant expires after 15 minutes', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await a.startRecovery();
      final grant = await a.confirmRecoveryCode('654321');
      rig.clock.advance(const Duration(minutes: 15, seconds: 1));
      expect(await a.pendingRecoveryGrant(), isNull);
      await expectLater(a.setPinWithGrant(grant, _newPin), throwsA(isA<CodeExpired>()));
      expect(await a.verifyPin(_pin), isA<PinOk>());
    });

    test('a clock set back before the grant voids it', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await a.startRecovery();
      await a.confirmRecoveryCode('654321');
      rig.clock.wall = rig.clock.wall.subtract(const Duration(hours: 1));
      expect(await a.pendingRecoveryGrant(), isNull);
    });

    test('PinOk cancels a pending recovery', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await a.startRecovery();
      expect(await a.verifyPin(_pin), isA<PinOk>());
      rig.calls.clear();
      await expectLater(a.confirmRecoveryCode('654321'), throwsA(isA<CodeExpired>()));
      expect(rig.calls, isNot(contains('api:recoverConfirm')));
    });

    test('PinOk also drops a grant that was not used', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await a.startRecovery();
      await a.confirmRecoveryCode('654321');
      expect(await a.verifyPin(_pin), isA<PinOk>());
      expect(await a.pendingRecoveryGrant(), isNull);
    });

    test('a code asked for before an app kill can still be typed', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await a.startRecovery();
      final b = await rig.open();
      expect(await b.confirmRecoveryCode('654321'), isA<RecoveryGrant>());
    });

    test('the notice not sent: no grant, the request stays open', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await a.startRecovery();
      rig.api.errors['recoverConfirm'] = const EmailNotSent();
      await expectLater(a.confirmRecoveryCode('654321'), throwsA(isA<EmailNotSent>()));
      expect(await a.pendingRecoveryGrant(), isNull);
      rig.api.errors.clear();
      expect(await a.confirmRecoveryCode('654321'), isA<RecoveryGrant>());
    });

    test('server errors pass through', () async {
      final rig = Rig();
      final a = await rig.openWithPin();
      await rig.link(a);
      await a.startRecovery();
      rig.api.errors['recoverConfirm'] = const InvalidCode(attemptsLeft: 3);
      await expectLater(
        a.confirmRecoveryCode('000000'),
        throwsA(isA<InvalidCode>().having((e) => e.attemptsLeft, 'left', 3)),
      );
      rig.api.errors['recoverConfirm'] = const CodeExpired();
      await expectLater(a.confirmRecoveryCode('000000'), throwsA(isA<CodeExpired>()));
      rig.api.errors.clear();
      await expectLater(a.confirmRecoveryCode('000000'), throwsA(isA<CodeExpired>()), reason: 'ask again');
    });
  });

  test('the event stream', () async {
    final rig = Rig();
    final a = await rig.open();
    final events = <ParentAuthEvent>[];
    a.events.listen(events.add);
    await a.setInitialPin(_pin);
    await rig.link(a);
    await a.setRecoveryAllowed(false, currentPin: _pin);
    await a.changePin(currentPin: _pin, newPin: _newPin);
    await _wrong(a, 4, rig.clock);
    expect(await a.verifyPin(_newPin), isA<PinOk>());
    await a.unlinkEmail(currentPin: _newPin);
    await Future<void>.delayed(Duration.zero);
    expect(events.map((e) => e.runtimeType).toList(), [
      PinSet,
      EmailLinked,
      RecoverySwitched,
      PinChanged,
      WrongPinStreak,
      EmailRemoved,
    ]);
    expect((events[1] as EmailLinked).masked, 'p•••@example.com');
    expect((events[4] as WrongPinStreak).wrongInARow, 4);
    expect((events[5] as EmailRemoved).pendingServerDelete, isFalse);
  });

  test('tzForOffset', () {
    expect(tzForOffset(Duration.zero), 'UTC');
    expect(tzForOffset(const Duration(hours: 2)), 'Etc/GMT-2');
    expect(tzForOffset(const Duration(hours: -5)), 'Etc/GMT+5');
    expect(tzForOffset(const Duration(hours: 5, minutes: 30)), isNull);
  });
}
