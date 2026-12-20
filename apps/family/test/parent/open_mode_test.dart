// Open mode and the parental-controls switch, the parent side (docs/family-app/05-open-mode.md §2–§5, §10, §11).

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/parent_auth.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/parent/open_parents_page.dart';
import 'package:tlt_family/parent/parent_area.dart';
import 'package:tlt_family/parent/setup_flow.dart';
import 'package:tlt_family/parent/ui/adult_check.dart';
import 'package:tlt_family/parent/ui/info_pages.dart';

import 'harness.dart';

Future<void> _answerAdultCheck(WidgetTester tester) async {
  await tester.enterText(find.byKey(const ValueKey('adult-answer')), '1');
  await tester.tap(find.byKey(const ValueKey('adult-continue')));
  await tester.pump();
  expect(find.text('Not quite. Here is another one.'), findsOneWidget);
  final q = tester.widget<Text>(find.byKey(const ValueKey('adult-question'))).data!;
  final m = RegExp(r'What is (\d+) × (\d+)\?').firstMatch(q)!;
  await tester.enterText(find.byKey(const ValueKey('adult-answer')), '${int.parse(m[1]!) * int.parse(m[2]!)}');
  await tester.tap(find.byKey(const ValueKey('adult-continue')));
  await tester.pumpAndSettle();
}

Future<void> _setMode(Harness h, {required FamilyMode mode, bool setupDone = true}) async {
  final s = h.services.settings;
  await s.save(s.current.copyWith(mode: mode, setupDone: setupDone));
}

Future<void> _showArea(WidgetTester tester, Harness h, {void Function()? onExit}) async {
  h.services.session.unlockedNow();
  await tester.pumpWidget(
    app(ParentArea(key: UniqueKey(), services: h.services, onExit: onExit ?? () {}, onOpenTool: (_) {})),
  );
  await tester.pumpAndSettle();
}

Future<void> _openTurnOff(WidgetTester tester) async {
  // The front page is a lazy ListView: scroll until the bottom row is built.
  final row = find.byKey(const ValueKey('nav-turn-off'));
  await tester.dragUntilVisible(row, find.byType(ListView), const Offset(0, -200));
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

void main() {
  group('AdultCheckGate', () {
    Future<List<bool>> launch(WidgetTester tester, {required void Function() answer}) async {
      final results = <bool>[];
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  results.add(
                    await const AdultCheckGate().unlock(context, reason: 'Open example.org outside the app?'),
                  );
                },
                child: const Text('open gate'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open gate'));
      await tester.pumpAndSettle();
      answer();
      return results;
    }

    testWidgets('a wrong answer asks a new question; the right one passes', (tester) async {
      final results = await launch(tester, answer: () {});
      expect(find.text('Open example.org outside the app?'), findsOneWidget);
      expect(find.text('Answer this to continue. A grown-up can do this.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('adult-answer')), '0');
      await tester.tap(find.byKey(const ValueKey('adult-continue')));
      await tester.pump();
      expect(find.text('Not quite. Here is another one.'), findsOneWidget);
      final q = tester.widget<Text>(find.byKey(const ValueKey('adult-question'))).data!;
      final m = RegExp(r'What is (\d+) × (\d+)\?').firstMatch(q)!;
      await tester.enterText(find.byKey(const ValueKey('adult-answer')), '${int.parse(m[1]!) * int.parse(m[2]!)}');
      await tester.tap(find.byKey(const ValueKey('adult-continue')));
      await tester.pumpAndSettle();
      expect(results, [true]);
    });

    testWidgets('Stay in the app returns false', (tester) async {
      final results = await launch(tester, answer: () {});
      await tester.tap(find.byKey(const ValueKey('adult-cancel')));
      await tester.pumpAndSettle();
      expect(results, [false]);
    });
  });

  group('turning parental controls on (SetupFlow)', () {
    testWidgets('a fresh device: mode child, setupDone, parental_on logged', (tester) async {
      final h = await Harness.create(email: false);
      var done = false;
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () => done = true, random: Random(3))));
      await tester.pumpAndSettle();
      await _answerAdultCheck(tester);
      await typePin(tester, '1234');
      await typePin(tester, Harness.pin);
      await typePin(tester, Harness.pin);
      await tapVisible(tester, find.byKey(const ValueKey('setup-done')));
      await tester.pumpAndSettle();
      expect(done, isTrue);
      final s = h.services.settings.current;
      expect(s.mode, FamilyMode.child);
      expect(s.setupDone, isTrue);
      expect(h.services.log.entries.where((e) => e.kind == LogKind.parentalOn), hasLength(1));
    });

    testWidgets('open mode with a PIN stored: the PIN is asked for, not chosen; the tools are kept', (tester) async {
      final h = await Harness.create(email: false, withPin: true);
      await _setMode(h, mode: FamilyMode.open, setupDone: false);
      var done = false;
      await tester.pumpWidget(app(SetupFlow(services: h.services, onDone: () => done = true, random: Random(3))));
      await tester.pumpAndSettle();
      await _answerAdultCheck(tester);
      expect(find.text('Enter your parent PIN'), findsOneWidget);
      expect(find.text('Your PIN is still saved on this device.'), findsOneWidget);
      await typePin(tester, Harness.pin);
      await tapVisible(tester, find.byKey(const ValueKey('setup-done')));
      await tester.pumpAndSettle();
      expect(done, isTrue);
      expect(h.services.settings.current.mode, FamilyMode.child);
      expect(h.services.log.entries.where((e) => e.kind == LogKind.parentalOn), hasLength(1));
      expect(await h.auth.verifyPin(Harness.pin), isA<PinOk>());
    });
  });

  group('turning parental controls off', () {
    testWidgets('confirm, PIN again → mode open; PIN and tool settings kept; parental_off logged', (tester) async {
      final h = await Harness.create(withPin: true);
      await _setMode(h, mode: FamilyMode.child);
      final s = h.services.settings.current;
      await h.services.settings.save(s.withTool(ToolId.flashcards, s.tool(ToolId.flashcards).copyWith(enabled: true)));
      final logBefore = h.services.log.entries.length;
      await _showArea(tester, h);
      await _openTurnOff(tester);
      expect(find.text('Turn off parental controls?'), findsOneWidget);
      // Links out have no gate in either mode (05-open-mode.md §5): the page must not promise one.
      expect(find.text('• links out are shown to copy, never opened'), findsOneWidget);
      expect(find.textContaining('quick question'), findsNothing);
      // Cancel is the initial focus.
      expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('turn-off-cancel'))).autofocus, isTrue);
      await tapVisible(tester, find.byKey(const ValueKey('turn-off-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Enter your PIN to turn off parental controls.'), findsOneWidget);
      await typePin(tester, Harness.pin);
      await tester.pumpAndSettle();

      final after = h.services.settings.current;
      expect(after.mode, FamilyMode.open);
      expect(after.setupDone, isTrue);
      expect(after.isEnabled(ToolId.flashcards), isTrue);
      expect(await h.auth.verifyPin(Harness.pin), isA<PinOk>());
      expect(h.services.session.unlocked, isFalse);

      final added = h.services.log.entries.take(h.services.log.entries.length - logBefore).toList();
      expect(added.where((e) => e.kind == LogKind.parentalOff), hasLength(1));
      // Only one line for the switch: no generic settings line describes the mode change.
      expect(added.where((e) => e.text.contains('arental')), hasLength(1));
    });

    testWidgets('a wrong PIN keeps the controls on', (tester) async {
      final h = await Harness.create(withPin: true);
      await _setMode(h, mode: FamilyMode.child);
      await _showArea(tester, h);
      await _openTurnOff(tester);
      await tapVisible(tester, find.byKey(const ValueKey('turn-off-confirm')));
      await tester.pumpAndSettle();
      await typePin(tester, '1397');
      expect(h.services.settings.current.mode, FamilyMode.child);
      expect(h.services.log.entries.where((e) => e.kind == LogKind.parentalOff), isEmpty);
    });
  });

  group('open-mode Parents page and About', () {
    testWidgets('shows the status, sets up on tap, and About shows the open state', (tester) async {
      final h = await Harness.create(withPin: true);
      await _setMode(h, mode: FamilyMode.open, setupDone: false);
      var setUp = 0;
      var exited = 0;
      await tester.pumpWidget(
        app(OpenParentsPage(services: h.services, onSetUp: () => setUp++, onExit: () => exited++)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Parental controls: off.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('open-parents-setup')));
      expect(setUp, 1);

      await tester.tap(find.byKey(const ValueKey('open-parents-about')));
      await tester.pumpAndSettle();
      expect(find.byType(AboutPage), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Device controls'), findsNothing);
      expect(find.text('admin@torahlearningtools.com'), findsOneWidget);
      expect(find.byKey(const ValueKey('about-privacy')), findsOneWidget);
      expect(exited, 0);
    });

    testWidgets('child-mode About shows On and the device-controls paragraph', (tester) async {
      final h = await Harness.create(withPin: true);
      await _setMode(h, mode: FamilyMode.child);
      await tester.pumpWidget(app(AboutPage(services: h.services)));
      await tester.pumpAndSettle();
      expect(find.text('On'), findsOneWidget);
      expect(find.text('Device controls'), findsOneWidget);
    });
  });
}
