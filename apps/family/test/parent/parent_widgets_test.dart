import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/parent_auth.dart';
import 'package:tlt_family/core/reports.dart';
import 'package:tlt_family/parent/parent_area.dart';
import 'package:tlt_family/parent/setup_flow.dart';

import 'harness.dart';

Future<void> _passAdultCheck(WidgetTester tester) async {
  // A wrong answer first: a new question comes.
  await tester.enterText(find.byKey(const ValueKey('adult-answer')), '1');
  await tester.tap(find.byKey(const ValueKey('adult-continue')));
  await tester.pump();
  expect(find.text('Not quite. Here is another one.'), findsOneWidget);
  final q = tester.widget<Text>(find.byKey(const ValueKey('adult-question'))).data!;
  final m = RegExp(r'What is (\d+) × (\d+)\?').firstMatch(q)!;
  final answer = int.parse(m[1]!) * int.parse(m[2]!);
  await tester.enterText(find.byKey(const ValueKey('adult-answer')), '$answer');
  await tester.tap(find.byKey(const ValueKey('adult-continue')));
  await tester.pumpAndSettle();
}

Future<void> _choosePin(WidgetTester tester) async {
  await typePin(tester, '1234');
  expect(find.textContaining('too easy to guess'), findsOneWidget);
  await typePin(tester, Harness.pin);
  expect(find.text('Type the same PIN again'), findsOneWidget);
  await typePin(tester, '2581');
  expect(find.textContaining('didn’t match'), findsOneWidget);
  await typePin(tester, Harness.pin);
  await typePin(tester, Harness.pin);
}

Future<GateLauncherState> _openGate(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(app(GateLauncher(services: h.services)));
  await tester.tap(find.text('open gate'));
  await tester.pumpAndSettle();
  return tester.state<GateLauncherState>(find.byType(GateLauncher, skipOffstage: false));
}

Future<void> _showArea(WidgetTester tester, Harness h, {void Function()? onExit, void Function(ToolId)? onOpen}) async {
  h.services.session.unlockedNow();
  await tester.pumpWidget(
    app(ParentArea(key: UniqueKey(), services: h.services, onExit: onExit ?? () {}, onOpenTool: onOpen ?? (_) {})),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('SetupFlow', () {
    testWidgets('without email: adult check → PIN ×2 (weak refused) → tools → done', (tester) async {
      final h = await Harness.create(email: false);
      var done = false;
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () => done = true, random: Random(3))));
      await tester.pumpAndSettle();
      await _passAdultCheck(tester);
      await _choosePin(tester);
      expect(find.text('Which tools can your children use?'), findsOneWidget);
      await tapVisible(tester, find.byKey(const ValueKey('setup-tool-storylibrary')));
      await tapVisible(tester, find.byKey(const ValueKey('setup-tool-flashcards')));
      await tester.pump();
      await tapVisible(tester, find.byKey(const ValueKey('setup-done')));
      await tester.pumpAndSettle();
      expect(done, isTrue);
      final s = h.services.settings.current;
      expect(s.setupDone, isTrue);
      expect(s.isEnabled(ToolId.storylibrary), isTrue);
      expect(s.isEnabled(ToolId.flashcards), isFalse);
      expect(await h.auth.verifyPin(Harness.pin), isA<PinOk>());
      expect(h.api.calls, isEmpty);
      expect(h.services.log.entries.map((e) => e.kind), contains(LogKind.pinSet));
    });

    testWidgets('with email: the code links it, then tools', (tester) async {
      final h = await Harness.create();
      var done = false;
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () => done = true)));
      await tester.pumpAndSettle();
      await _passAdultCheck(tester);
      await _choosePin(tester);
      expect(find.text('Add a parent email (recommended)'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('email-address')), 'parent@example.com');
      await tester.enterText(find.byKey(const ValueKey('email-label')), 'Yossi’s tablet');
      await tapVisible(tester, find.byKey(const ValueKey('email-send')));
      await tester.pumpAndSettle();
      expect(find.textContaining('p•••@example.com'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('email-code')), '123456');
      await tapVisible(tester, find.byKey(const ValueKey('email-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Which tools can your children use?'), findsOneWidget);
      final linked = await h.auth.linkedEmail();
      expect(linked!.label, 'Yossi’s tablet');
      await tapVisible(tester, find.byKey(const ValueKey('setup-done')));
      await tester.pumpAndSettle();
      expect(done, isTrue);
    });

    testWidgets('with email features on but offline: the email step is skipped', (tester) async {
      final h = await Harness.create()
        ..online = false;
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () {})));
      await tester.pumpAndSettle();
      await _passAdultCheck(tester);
      await _choosePin(tester);
      expect(find.text('Which tools can your children use?'), findsOneWidget);
    });

    testWidgets('the email step can be skipped', (tester) async {
      final h = await Harness.create();
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () {})));
      await tester.pumpAndSettle();
      await _passAdultCheck(tester);
      await _choosePin(tester);
      await tapVisible(tester, find.byKey(const ValueKey('email-skip')));
      await tester.pumpAndSettle();
      expect(find.text('Which tools can your children use?'), findsOneWidget);
      expect(await h.auth.linkedEmail(), isNull);
    });

    testWidgets('a code emailed before the app closed: PIN, then straight to the code', (tester) async {
      final h = await Harness.create(withPin: true);
      // The first run got as far as sending the code; then the system closed the app while the parent read it.
      await h.auth.startEmailVerification('parent@example.com', deviceLabel: 'Yossi’s tablet');
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () {})));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('adult-answer')), findsNothing);
      expect(find.text('Enter your parent PIN'), findsOneWidget);
      await typePin(tester, Harness.pin);
      expect(find.text('Type the code'), findsOneWidget);
      expect(find.textContaining('p•••@example.com'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('email-code')), '123456');
      await tapVisible(tester, find.byKey(const ValueKey('email-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Which tools can your children use?'), findsOneWidget);
      expect((await h.auth.linkedEmail())!.label, 'Yossi’s tablet');
    });

    testWidgets('"change the address" forgets the pending code', (tester) async {
      final h = await Harness.create(withPin: true);
      await h.auth.startEmailVerification('parent@example.com');
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () {})));
      await tester.pumpAndSettle();
      await typePin(tester, Harness.pin);
      await tapVisible(tester, find.byKey(const ValueKey('email-restart')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('email-address')), findsOneWidget);
      expect(await h.auth.pendingEmailLink(), isNull);
    });

    testWidgets('a PIN left from an interrupted setup must be entered, not replaced', (tester) async {
      final h = await Harness.create(email: false, withPin: true);
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () {})));
      await tester.pumpAndSettle();
      await _passAdultCheck(tester);
      expect(find.text('Enter your parent PIN'), findsOneWidget);
      await typePin(tester, '1397');
      expect(find.text('Wrong PIN.'), findsOneWidget);
      await typePin(tester, Harness.pin);
      expect(find.text('Which tools can your children use?'), findsOneWidget);
    });
  });

  group('PinPadGate', () {
    testWidgets('right PIN → true; close → false', (tester) async {
      final h = await Harness.create(withPin: true);
      final gate = await _openGate(tester, h);
      expect(find.text('Add 15 minutes'), findsOneWidget);
      await typePin(tester, Harness.pin);
      expect(gate.result, isTrue);
      await tester.tap(find.text('open gate'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pin-gate-close')));
      await tester.pumpAndSettle();
      expect(gate.result, isFalse);
    });

    testWidgets('wrong PINs, then a wait with a countdown, then the right PIN', (tester) async {
      final h = await Harness.create(withPin: true);
      final gate = await _openGate(tester, h);
      for (var i = 0; i < 4; i++) {
        await typePin(tester, '1397');
        expect(find.text('Wrong PIN.'), findsOneWidget);
      }
      await typePin(tester, '1397');
      expect(find.textContaining('Wait 30 seconds'), findsOneWidget);
      expect(find.textContaining('0:30'), findsOneWidget);
      // The keypad is off during the wait.
      await tester.tap(find.byKey(const ValueKey('pin-key-2')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(find.textContaining('0:20'), findsOneWidget);
      h.clock.advance(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 20));
      expect(find.text('Try again.'), findsOneWidget);
      await typePin(tester, Harness.pin);
      expect(gate.result, isTrue);
    });

    testWidgets('a PIN typed while still throttled shows the remaining wait', (tester) async {
      final h = await Harness.create(withPin: true);
      for (var i = 0; i < 6; i++) {
        h.clock.advance(const Duration(minutes: 2));
        await h.auth.verifyPin('1397');
      }
      await _openGate(tester, h);
      await typePin(tester, Harness.pin);
      expect(find.textContaining('Too many wrong tries. Wait 1 minute'), findsOneWidget);
    });

    testWidgets('Forgot PIN without an email: the reinstall text', (tester) async {
      final h = await Harness.create(withPin: true);
      await _openGate(tester, h);
      await tapVisible(tester, find.byKey(const ValueKey('forgot-pin')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('forgot-reinstall')), findsOneWidget);
      expect(find.byKey(const ValueKey('forgot-send')), findsNothing);
    });

    testWidgets('Forgot PIN with an email: code → new PIN ×2 → unlocked, logged', (tester) async {
      final h = await Harness.create(withPin: true, linked: true);
      final gate = await _openGate(tester, h);
      await tapVisible(tester, find.byKey(const ValueKey('forgot-pin')));
      await tester.pumpAndSettle();
      expect(find.text('Email a code to p•••@example.com?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('forgot-send')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('forgot-code')), '654321');
      await tester.tap(find.byKey(const ValueKey('forgot-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a new parent PIN'), findsOneWidget);
      await typePin(tester, '1397');
      await typePin(tester, '1397');
      expect(gate.result, isTrue);
      expect(await h.auth.verifyPin('1397'), isA<PinOk>());
      await tester.pump();
      expect(h.services.log.pinned.single.text, 'PIN reset by email');
    });

    testWidgets('Forgot PIN with reset-by-email off: the reinstall text', (tester) async {
      final h = await Harness.create(withPin: true, linked: true);
      await h.auth.setRecoveryAllowed(false, currentPin: Harness.pin);
      await _openGate(tester, h);
      await tapVisible(tester, find.byKey(const ValueKey('forgot-pin')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('forgot-reinstall')), findsOneWidget);
    });

    testWidgets('a recovery code asked for before the app closed: straight to typing it', (tester) async {
      final h = await Harness.create(withPin: true, linked: true);
      await h.auth.startRecovery();
      final gate = await _openGate(tester, h);
      expect(find.byKey(const ValueKey('forgot-code')), findsOneWidget);
      expect(find.textContaining('p•••@example.com'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('forgot-code')), '654321');
      await tester.tap(find.byKey(const ValueKey('forgot-confirm')));
      await tester.pumpAndSettle();
      await typePin(tester, '1397');
      await typePin(tester, '1397');
      expect(gate.result, isTrue);
    });

    testWidgets('a grant left by a killed app resumes at the new PIN', (tester) async {
      final h = await Harness.create(withPin: true, linked: true);
      await h.auth.startRecovery();
      await h.auth.confirmRecoveryCode('654321');
      final gate = await _openGate(tester, h);
      expect(find.text('Choose a new parent PIN'), findsOneWidget);
      await typePin(tester, '1397');
      await typePin(tester, '1397');
      expect(gate.result, isTrue);
    });
  });

  group('ParentArea', () {
    testWidgets('toggling a tool saves it and the log shows it', (tester) async {
      final h = await Harness.create(withPin: true);
      h.time.seconds[ToolId.byheart] = 600;
      await _showArea(tester, h);
      expect(find.textContaining('10 min today'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-tools')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tool-row-flashcards')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Applies once Cheder Flashcards has been opened'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('tool-enabled')));
      await tester.pumpAndSettle();
      expect(h.services.settings.current.isEnabled(ToolId.flashcards), isFalse);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('nav-log')));
      await tester.pumpAndSettle();
      expect(find.text('Cheder Flashcards turned off'), findsOneWidget);
      expect(find.text('PIN set'), findsOneWidget);
    });

    testWidgets('By Heart page: children from the tool, "not supported yet" for undeclared keys', (tester) async {
      final h = await Harness.create(withPin: true);
      h.services.reports.recordReady(ToolId.byheart, 1, {'deviceChild', 'guestAllowed'});
      h.services.reports.recordByHeartChildren(const [ReportedChild(id: 'c1', name: 'Rivka')]);
      await _showArea(tester, h);
      await tester.tap(find.byKey(const ValueKey('nav-tools')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tool-row-byheart')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('note-libraryShown')), findsOneWidget);
      expect(find.byKey(const ValueKey('note-guestAllowed')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('byheart-child')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rivka').last);
      await tester.pumpAndSettle();
      expect(h.services.settings.current.byHeart.fixedChildId, 'c1');
      await tester.tap(find.byKey(const ValueKey('byheart-guest')));
      await tester.pumpAndSettle();
      expect(h.services.settings.current.byHeart.guestAllowed, isFalse);
    });

    testWidgets('a "PIN reset by email" entry is on the front page', (tester) async {
      final h = await Harness.create(withPin: true);
      await h.services.log.append(LogEntry.fromAuthEvent(PinResetByEmail(DateTime.now())));
      await _showArea(tester, h);
      expect(find.byKey(const ValueKey('pinned-entry')), findsOneWidget);
    });

    testWidgets('change PIN with an email when the notice fails: old PIN kept, with a message', (tester) async {
      final h = await Harness.create(withPin: true, linked: true);
      h.api.errors['notice:pin_changed'] = const EmailNotSent();
      await _showArea(tester, h);
      await tester.tap(find.byKey(const ValueKey('nav-pin')));
      await tester.pumpAndSettle();
      await typePin(tester, Harness.pin);
      await typePin(tester, '1397');
      await typePin(tester, '1397');
      expect(find.text('We couldn’t send the notice email, so the PIN wasn’t changed.'), findsOneWidget);
      expect(await h.auth.verifyPin(Harness.pin), isA<PinOk>());
      expect(await h.auth.verifyPin('1397'), isA<PinWrong>());

      // Offline: a different message, same result.
      h.api.errors['notice:pin_changed'] = const Unavailable();
      await typePin(tester, '1397');
      await typePin(tester, '1397');
      expect(find.textContaining('Connect to the internet to change the PIN'), findsOneWidget);
      expect(await h.auth.verifyPin(Harness.pin), isA<PinOk>());
    });

    testWidgets('change PIN without an email', (tester) async {
      final h = await Harness.create(withPin: true);
      await _showArea(tester, h);
      await tester.tap(find.byKey(const ValueKey('nav-pin')));
      await tester.pumpAndSettle();
      await typePin(tester, Harness.pin);
      await typePin(tester, '1397');
      await typePin(tester, '1397');
      expect(find.text('Parents'), findsOneWidget);
      expect(await h.auth.verifyPin('1397'), isA<PinOk>());
    });

    testWidgets('parent email: a code emailed before the app locked opens at the code', (tester) async {
      final h = await Harness.create(withPin: true);
      await h.auth.startEmailVerification('parent@example.com');
      await _showArea(tester, h);
      expect(find.text('Type the code'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('email-code')), '123456');
      await tapVisible(tester, find.byKey(const ValueKey('email-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('The parent email is linked.'), findsOneWidget);
      expect(await h.auth.linkedEmail(), isNotNull);
    });

    testWidgets('parent email: remove behind the PIN', (tester) async {
      final h = await Harness.create(withPin: true, linked: true);
      await _showArea(tester, h);
      await tester.tap(find.byKey(const ValueKey('nav-email')));
      await tester.pumpAndSettle();
      expect(find.text('Notices go to p•••@example.com'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('email-remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('email-remove-confirm')));
      await tester.pumpAndSettle();
      await typePin(tester, Harness.pin);
      expect(find.text('The parent email was removed.'), findsOneWidget);
      expect(await h.auth.linkedEmail(), isNull);
      expect(h.api.deleted, isNotEmpty);
    });

    testWidgets('parent email: the reset-by-email switch needs the PIN', (tester) async {
      final h = await Harness.create(withPin: true, linked: true);
      await _showArea(tester, h);
      await tester.tap(find.byKey(const ValueKey('nav-email')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('email-recovery')));
      await tester.pumpAndSettle();
      await typePin(tester, '1397');
      expect(find.text('Wrong PIN.'), findsOneWidget);
      expect((await h.auth.linkedEmail())!.recoveryAllowed, isTrue);
      await tester.tap(find.byKey(const ValueKey('email-recovery')));
      await tester.pumpAndSettle();
      await typePin(tester, Harness.pin);
      expect((await h.auth.linkedEmail())!.recoveryAllowed, isFalse);
    });

    testWidgets('locks when the app goes to the background', (tester) async {
      final h = await Harness.create(withPin: true);
      var exited = 0;
      await _showArea(tester, h, onExit: () => exited++);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      expect(h.services.session.unlocked, isFalse);
      expect(exited, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(exited, 1);
    });

    testWidgets('locks after 5 minutes without input; input keeps it open', (tester) async {
      final h = await Harness.create(withPin: true);
      var exited = 0;
      await _showArea(tester, h, onExit: () => exited++);
      await tester.pump(const Duration(minutes: 4));
      await tapVisible(tester, find.byKey(const ValueKey('nav-about')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 4));
      expect(exited, 0);
      expect(h.services.session.unlocked, isTrue);
      await tester.pump(const Duration(minutes: 1, seconds: 1));
      expect(exited, 1);
      expect(h.services.session.unlocked, isFalse);
    });

    testWidgets('Done and opening a tool lock the area', (tester) async {
      final h = await Harness.create(withPin: true);
      var exited = 0;
      ToolId? opened;
      await _showArea(tester, h, onExit: () => exited++, onOpen: (t) => opened = t);
      await tester.tap(find.byKey(const ValueKey('nav-tools')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tool-row-byheart')));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Open By Heart'));
      await tester.pump();
      expect(opened, ToolId.byheart);
      expect(exited, 0);
      expect(h.services.session.unlocked, isFalse);

      final h2 = await Harness.create(withPin: true);
      await _showArea(tester, h2, onExit: () => exited++);
      await tester.tap(find.byKey(const ValueKey('parent-close')));
      await tester.pump();
      expect(exited, 1);
      expect(h2.services.session.unlocked, isFalse);
    });

    testWidgets('system back goes back inside the area first, then leaves it', (tester) async {
      final h = await Harness.create(withPin: true);
      var exited = 0;
      await _showArea(tester, h, onExit: () => exited++);
      await tester.tap(find.byKey(const ValueKey('nav-tools')));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav-tools')), findsOneWidget);
      expect(exited, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(exited, 1);
      expect(h.services.session.unlocked, isFalse);
    });

    testWidgets('shown without an unlock: leaves at once', (tester) async {
      final h = await Harness.create(withPin: true);
      var exited = 0;
      await tester.pumpWidget(app(ParentArea(services: h.services, onExit: () => exited++, onOpenTool: (_) {})));
      await tester.pump();
      expect(exited, 1);
    });
  });
}
