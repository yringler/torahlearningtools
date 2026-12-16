import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/contract.dart';
import 'package:tlt_family/core/reports.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/shell/app.dart';
import 'package:tlt_family/shell/nav_policy.dart';
import 'package:tlt_family/shell/overlays.dart';
import 'package:tlt_family/shell/tool_screen.dart';

import 'fakes.dart';

const _two = {ToolId.byheart, ToolId.flashcards};

/// The Home button of a time's-up, blocked or offline screen (not the bar's).
final _overlayHome = find.descendant(of: find.byType(ShellMessage), matching: find.text('Home'));

Future<void> _start(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(FamilyApp(services: h.services, deps: h.deps));
  await tester.pumpAndSettle();
}

/// Unmounts the app so its timers are cancelled.
Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

Future<void> _systemBack(WidgetTester tester) async {
  await tester.state<NavigatorState>(find.byType(Navigator).first).maybePop();
  await tester.pumpAndSettle();
}

void main() {
  group('Home', () {
    testWidgets('shows a tile per enabled tool, with time left only when limited', (tester) async {
      final h = Harness(settings: settingsWith({ToolId.byheart, ToolId.flashcards, ToolId.bedtimestories}));
      h.time.states[ToolId.flashcards] = FakeTimeEngine.left(12 * 60);
      h.time.states[ToolId.bedtimestories] = FakeTimeEngine.left(0);
      await _start(tester, h);

      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-flashcards')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-bedtimestories')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-kidsstories')), findsNothing);
      expect(find.byKey(const ValueKey('tile-storylibrary')), findsNothing);

      expect(find.byKey(const ValueKey('tile-time-byheart')), findsNothing);
      expect(find.text('12 minutes left'), findsOneWidget);
      expect(find.text('All done for today'), findsOneWidget);
      expect(find.text('Parents'), findsOneWidget);
      expect(h.host.pages, isEmpty);
      await _end(tester);
    });

    testWidgets('a single enabled tool opens straight into it on a cold start', (tester) async {
      final h = Harness(settings: settingsWith({ToolId.flashcards}));
      await _start(tester, h);

      expect(h.host.pages.single.tool, ToolId.flashcards);
      expect(h.host.last.started, isTrue);
      expect(find.byKey(const ValueKey('page-flashcards')), findsOneWidget);
      expect(find.byType(ToolBar), findsOneWidget);
      expect(h.time.counting, ToolId.flashcards);

      // Home is still one tap away, with the one tile.
      await tester.tap(find.byKey(const ValueKey('toolbar-home')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tile-flashcards')), findsOneWidget);
      await _end(tester);
    });

    testWidgets('setup runs until setup is done and a PIN is set', (tester) async {
      final h = Harness(settings: settingsWith(_two, setupDone: false));
      await _start(tester, h);
      expect(find.text('SETUP'), findsOneWidget);
      await tester.tap(find.text('SETUP'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      await _end(tester);

      final noPin = Harness(settings: settingsWith(_two), pinSet: false);
      await _start(tester, noPin);
      expect(find.text('SETUP'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('launch syncs the server clock into the time engine', (tester) async {
      final h = Harness(settings: settingsWith(_two));
      h.serverClock.answer = DateTime.utc(2026, 12, 3, 12);
      await _start(tester, h);
      expect(h.serverClock.calls, 1);
      expect(h.time.serverTimes, [DateTime.utc(2026, 12, 3, 12)]);
      await _end(tester);
    });
  });

  group('Parents', () {
    testWidgets('the gate opens the parent area; leaving or a lock returns Home', (tester) async {
      final h = Harness(settings: settingsWith(_two));
      await _start(tester, h);

      h.gate.answers.add(false);
      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();
      expect(find.text('PARENT AREA'), findsNothing);
      expect(h.session.unlocked, isFalse);

      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();
      expect(find.text('PARENT AREA'), findsOneWidget);
      expect(h.session.unlocked, isTrue);

      // The session re-locks (idle, background): back to Home.
      h.session.lock();
      await tester.pumpAndSettle();
      expect(find.text('PARENT AREA'), findsNothing);
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);

      // Leaving locks.
      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PARENT AREA'));
      await tester.pumpAndSettle();
      expect(h.session.unlocked, isFalse);
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      await _end(tester);
    });

    testWidgets('backgrounding the app locks the parent area', (tester) async {
      final h = Harness(settings: settingsWith(_two));
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();
      expect(find.text('PARENT AREA'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pumpAndSettle();
      expect(h.session.unlocked, isFalse);
      expect(find.text('PARENT AREA'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await _end(tester);
    });

    testWidgets('a tool opened from the parent area locks it', (tester) async {
      final h = Harness(settings: settingsWith(_two));
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('PARENT AREA'));
      await tester.pumpAndSettle();
      expect(h.session.unlocked, isFalse);
      expect(find.byKey(const ValueKey('page-byheart')), findsOneWidget);
      await _end(tester);
    });
  });

  group('Tool screen', () {
    Future<Harness> openFlashcards(WidgetTester tester, {int? secondsLeft}) async {
      final h = Harness(settings: settingsWith(_two, minutes: {ToolId.flashcards: 20}));
      if (secondsLeft != null) h.time.states[ToolId.flashcards] = FakeTimeEngine.left(secondsLeft);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();
      return h;
    }

    testWidgets('the bar shows the time left, then the warning', (tester) async {
      final h = await openFlashcards(tester, secondsLeft: 12 * 60);
      expect(find.text('12 min left'), findsOneWidget);
      expect(h.time.counting, ToolId.flashcards);

      h.time.states[ToolId.flashcards] = FakeTimeEngine.left(110);
      h.time.emit(const TimeWarning(ToolId.flashcards));
      await tester.pump();
      expect(find.text('2 more minutes'), findsOneWidget);
      expect(h.host.last.sent.last, fromShellTime(FakeTimeEngine.left(110)));

      h.time.states[ToolId.flashcards] = FakeTimeEngine.left(45);
      h.time.tick();
      await tester.pump();
      expect(find.text('1 more minute'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('no time label for an unlimited tool', (tester) async {
      final h = await openFlashcards(tester);
      expect(find.byKey(const ValueKey('toolbar-time')), findsNothing);
      expect(h.host.last.sent.last, fromShellTime(TimeState.unlimited));
      await _end(tester);
    });

    testWidgets('time is up: stopping, playback paused, overlay, clock stopped', (tester) async {
      final h = await openFlashcards(tester, secondsLeft: 5);
      final page = h.host.last;
      h.time.states[ToolId.flashcards] = FakeTimeEngine.left(0);
      h.time.emit(const TimeExpired(ToolId.flashcards));
      await tester.pumpAndSettle();

      expect(find.text('All done with Cheder Flashcards for today.'), findsOneWidget);
      expect(page.sentTypes, contains('stopping'));
      expect(page.pauses, greaterThan(0));
      expect(h.time.counting, isNull);
      expect(h.time.calls.last, 'stop');
      await _end(tester);
    });

    testWidgets('busy holds the time\'s-up screen for at most 60 s, once', (tester) async {
      final h = await openFlashcards(tester, secondsLeft: 5);
      h.host.last.listener.onMessage(const Busy(busy: true));
      h.time.states[ToolId.flashcards] = FakeTimeEngine.left(0);
      h.time.emit(const TimeExpired(ToolId.flashcards));
      await tester.pump();
      expect(find.textContaining('All done with'), findsNothing);
      expect(h.host.last.sentTypes, contains('stopping'));

      await tester.pump(busyGrace - const Duration(seconds: 1));
      expect(find.textContaining('All done with'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('All done with'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('busy:false during the grace raises the overlay at once', (tester) async {
      final h = await openFlashcards(tester, secondsLeft: 5);
      h.host.last.listener.onMessage(const Busy(busy: true));
      h.time.states[ToolId.flashcards] = FakeTimeEngine.left(0);
      h.time.emit(const TimeExpired(ToolId.flashcards));
      await tester.pump();
      h.host.last.listener.onMessage(const Busy(busy: false));
      await tester.pump();
      expect(find.textContaining('All done with'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('a tool opened with no time left shows the overlay without counting', (tester) async {
      final h = await openFlashcards(tester, secondsLeft: 0);
      expect(find.text('All done with Cheder Flashcards for today.'), findsOneWidget);
      expect(h.time.calls, isNot(contains('start:flashcards')));
      await _end(tester);
    });

    testWidgets('add time: the gate, then addBonus, a log entry and the tool again', (tester) async {
      final h = await openFlashcards(tester, secondsLeft: 0);

      h.gate.answers.add(false);
      await tester.tap(find.text('Parent: add 15 minutes'));
      await tester.pumpAndSettle();
      expect(h.time.bonuses, isEmpty);
      expect(find.textContaining('All done with'), findsOneWidget);

      await tester.tap(find.text('Parent: add 15 minutes'));
      await tester.pumpAndSettle();
      expect(h.gate.reasons.last, contains('15 minutes'));
      expect(h.time.bonuses, [(ToolId.flashcards, addTimeBonus)]);
      expect(h.log.entries.single.kind, LogKind.timeAdded);
      expect(h.log.entries.single.text, 'Added 15 minutes today for Cheder Flashcards');
      expect(find.textContaining('All done with'), findsNothing);
      expect(find.text('15 min left'), findsOneWidget);
      expect(h.time.counting, ToolId.flashcards);
      await _end(tester);
    });

    testWidgets('Home pauses the clock and the audio; back to the tool resumes it', (tester) async {
      final h = await openFlashcards(tester);
      final page = h.host.last;
      await tester.tap(find.byKey(const ValueKey('toolbar-home')));
      await tester.pumpAndSettle();
      expect(h.time.counting, isNull);
      expect(page.pauses, 1);
      expect(find.byKey(const ValueKey('tile-flashcards')), findsOneWidget);

      // The same page is kept for the last opened tool.
      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();
      expect(h.host.pages, hasLength(1));
      expect(h.time.counting, ToolId.flashcards);

      // Another tool replaces it.
      await tester.tap(find.byKey(const ValueKey('toolbar-home')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tile-byheart')));
      await tester.pumpAndSettle();
      expect(h.host.pages, hasLength(2));
      expect(page.disposed, isTrue);
      await _end(tester);
    });

    testWidgets('system back goes back in the tool first, then Home', (tester) async {
      final h = await openFlashcards(tester);
      final page = h.host.last..canGoBackResult = true;
      await _systemBack(tester);
      expect(page.backs, 1);
      expect(find.byType(ToolBar), findsOneWidget);

      page.canGoBackResult = false;
      await _systemBack(tester);
      expect(find.byKey(const ValueKey('tile-flashcards')), findsOneWidget);
      expect(h.time.counting, isNull);
      await _end(tester);
    });

    testWidgets('backgrounding stops the clock and pauses playback', (tester) async {
      final h = await openFlashcards(tester);
      final page = h.host.last;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(h.time.counting, isNull);
      expect(page.pauses, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(h.time.counting, ToolId.flashcards);
      expect(h.serverClock.calls, 2);
      await _end(tester);
    });

    testWidgets('a link to a switched-off tool shows the blocked screen', (tester) async {
      final h = await openFlashcards(tester);
      h.host.last.listener.onNavigation(const NavBlocked(ToolId.kidsstories));
      await tester.pumpAndSettle();
      expect(find.text('Ask a parent to turn this on.'), findsOneWidget);
      expect(find.text('Kids’ Stories is switched off on this device.'), findsOneWidget);
      expect(h.time.counting, isNull);

      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(find.text('Ask a parent to turn this on.'), findsNothing);
      expect(h.time.counting, ToolId.flashcards);

      h.host.last.listener.onNavigation(const NavBlocked(ToolId.kidsstories));
      await tester.pumpAndSettle();
      await tester.tap(_overlayHome);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tile-flashcards')), findsOneWidget);
      await _end(tester);
    });

    testWidgets('a link to another enabled tool switches tools', (tester) async {
      final h = await openFlashcards(tester);
      final page = Uri.parse('https://byheart.torahlearningtools.com/library/berakhot');
      h.host.last.listener.onNavigation(NavSwitchTo(ToolId.byheart, page));
      await tester.pumpAndSettle();
      expect(h.host.last.tool, ToolId.byheart);
      expect(h.host.startUrls.last, page);
      expect(find.byKey(const ValueKey('page-byheart')), findsOneWidget);
      expect(h.time.counting, ToolId.byheart);
      await _end(tester);
    });

    testWidgets('a link out asks for the PIN, then opens outside the app', (tester) async {
      final h = await openFlashcards(tester);
      final mail = Uri.parse('mailto:hello@example.com');
      h.gate.answers.add(false);
      h.host.last.listener.onNavigation(NavExternal(mail));
      await tester.pumpAndSettle();
      expect(h.opened, isEmpty);

      h.host.last.listener.onNavigation(NavExternal(mail));
      await tester.pumpAndSettle();
      expect(h.gate.reasons, hasLength(2));
      expect(h.opened, [mail]);
      await _end(tester);
    });

    testWidgets('parentNeeded shows the gate and answers parentResult', (tester) async {
      final h = await openFlashcards(tester);
      final page = h.host.last;
      h.gate.answers.addAll([true, false]);
      page.listener.onMessage(const ParentNeeded(reason: 'signIn'));
      await tester.pumpAndSettle();
      expect(h.gate.reasons.last, 'A grown-up needs to sign in.');
      expect(page.sent.last, fromShellParentResult(true));

      page.listener.onMessage(const ParentNeeded(reason: 'other'));
      await tester.pumpAndSettle();
      expect(page.sent.last, fromShellParentResult(false));
      await _end(tester);
    });

    testWidgets('ready, activity and children go to the reports', (tester) async {
      final h = await openFlashcards(tester);
      final page = h.host.last;
      page.listener.onMessage(const Ready(contract: 1, supports: {'listsOpenUpTo', 'lockMix'}));
      page.listener.onMessage(const Activity(text: 'List 3 test: 11/12', kind: 'test'));
      page.listener.onMessage(const Children(children: [(id: 'c1', name: 'Dovi')]));
      await tester.pump();
      expect(h.reports.supportedKeys(ToolId.flashcards), {'listsOpenUpTo', 'lockMix'});
      expect(
        h.reports.activity.single,
        ActivityEntry(tool: ToolId.flashcards, kind: 'test', text: 'List 3 test: 11/12', at: h.timeSource.now),
      );
      // Children are By Heart's only.
      expect(h.reports.byHeartChildren, isEmpty);

      h.host.last.listener.onNavigation(const NavSwitchTo(ToolId.byheart));
      await tester.pumpAndSettle();
      h.host.last.listener.onMessage(const Children(children: [(id: 'c1', name: 'Dovi')]));
      expect(h.reports.byHeartChildren, [const ReportedChild(id: 'c1', name: 'Dovi')]);
      await _end(tester);
    });

    testWidgets('media keeps the screen awake only while the tool is visible', (tester) async {
      final h = await openFlashcards(tester);
      h.host.last.listener.onMessage(const ShellMedia(playing: true));
      await tester.pump();
      expect(h.keepAwake, [true]);
      await tester.tap(find.byKey(const ValueKey('toolbar-home')));
      await tester.pumpAndSettle();
      expect(h.keepAwake, [true, false]);
      await _end(tester);
    });

    testWidgets('a main-frame error shows the offline screen; Try again retries', (tester) async {
      final h = await openFlashcards(tester);
      final page = h.host.last;
      page.listener.onPageStarted('https://chederflashcards.torahlearningtools.com/');
      page.listener.onMainFrameError();
      page.listener.onPageFinished('https://chederflashcards.torahlearningtools.com/');
      await tester.pumpAndSettle();
      expect(find.text('Cheder Flashcards needs the internet.'), findsOneWidget);
      expect(h.time.counting, isNull);
      expect(h.everLoaded.loaded, isEmpty);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(page.retries, 1);
      expect(find.text('Cheder Flashcards needs the internet.'), findsNothing);

      page.listener.onPageStarted('https://chederflashcards.torahlearningtools.com/');
      page.listener.onPageFinished('https://chederflashcards.torahlearningtools.com/');
      await tester.pump();
      expect(h.everLoaded.loaded, {ToolId.flashcards});
      await _end(tester);
    });

    testWidgets('known offline: a streaming tool shows the offline screen without loading', (tester) async {
      final h = Harness(
        settings: settingsWith({ToolId.flashcards, ToolId.bedtimestories}),
        everLoaded: {ToolId.flashcards, ToolId.bedtimestories},
      );
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();
      h.host.last.listener.onMainFrameError();
      await tester.pumpAndSettle();
      await tester.tap(_overlayHome);
      await tester.pumpAndSettle();

      // Bedtime Stories streams: it doesn't even try.
      await tester.tap(find.byKey(const ValueKey('tile-bedtimestories')));
      await tester.pumpAndSettle();
      expect(find.text('Bedtime Stories needs the internet.'), findsOneWidget);
      expect(h.host.last.started, isFalse);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(h.host.last.started, isTrue);
      await _end(tester);
    });

    testWidgets('changing the tool\'s settings disposes its page', (tester) async {
      final h = await openFlashcards(tester);
      final page = h.host.last;

      // Another tool's change keeps it.
      final s = h.settings.current;
      await h.settings.save(s.withTool(ToolId.byheart, s.tool(ToolId.byheart).copyWith(dailyMinutes: () => 10)));
      await tester.pumpAndSettle();
      expect(page.disposed, isFalse);
      expect(find.byType(ToolBar), findsOneWidget);

      // Its own settings snapshot changes: disposed, back to Home; the next open gets a fresh page.
      final s2 = h.settings.current;
      await h.settings.save(
        s2.withTool(
          ToolId.flashcards,
          s2.tool(ToolId.flashcards).copyWith(prefs: const FlashcardsPrefs(listsOpenUpTo: 3, lockMix: true).toPrefs()),
        ),
      );
      await tester.pumpAndSettle();
      expect(page.disposed, isTrue);
      expect(find.byKey(const ValueKey('tile-flashcards')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();
      expect(h.host.pages, hasLength(2));
      expect(h.host.last.snapshot.flashcards.listsOpenUpTo, 3);
      await _end(tester);
    });

    testWidgets('switching the open tool off disposes it', (tester) async {
      final h = await openFlashcards(tester);
      final page = h.host.last;
      final s = h.settings.current;
      await h.settings.save(s.withTool(ToolId.flashcards, s.tool(ToolId.flashcards).copyWith(enabled: false)));
      await tester.pumpAndSettle();
      expect(page.disposed, isTrue);
      expect(find.byKey(const ValueKey('tile-flashcards')), findsNothing);
      await _end(tester);
    });

    testWidgets('time is pushed every 60 s while visible', (tester) async {
      final h = await openFlashcards(tester, secondsLeft: 600);
      final page = h.host.last;
      final before = page.sent.length;
      await tester.pump(timePushInterval);
      expect(page.sent.length, before + 1);
      expect(page.sent.last['type'], 'time');
      await _end(tester);
    });
  });
}
