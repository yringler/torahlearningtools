// The shell (package A) with package B's REAL SetupFlow, ParentArea, PinPadGate, ParentSessionImpl and
// LocalParentAuth (on in-memory storage). Only the web pages, the time engine and the server are fakes. This is the
// A/B seam test of 03-plan.md §6: every path into and out of the parent area, and every PIN gate the shell raises.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/contract.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/parent/parent_area.dart';
import 'package:tlt_family/parent/parent_session_impl.dart';
import 'package:tlt_family/parent/pin_pad_gate.dart';
import 'package:tlt_family/parent/setup_flow.dart';
import 'package:tlt_family/services.dart';
import 'package:tlt_family/parent/ui/pin_pad.dart';
import 'package:tlt_family/shell/app.dart';
import 'package:tlt_family/shell/copy_link_sheet.dart';
import 'package:tlt_family/shell/nav_policy.dart';
import 'package:tlt_family/shell/shell_deps.dart';
import 'package:tlt_family/time/time_engine_impl.dart';

import '../auth/fakes.dart' show FakeTimeSource;

import '../parent/harness.dart';
import '../shell/fakes.dart' as shell;

/// Real B services from [Harness], with the shell's scriptable time engine and a short idle timeout.
class _World {
  _World(this.h, {Duration idle = parentIdleTimeout}) : session = ParentSessionImpl(idleTimeout: idle);

  final Harness h;
  final ParentSessionImpl session;
  final time = shell.FakeTimeEngine();
  final host = shell.FakeToolHost();

  /// The time engine the services use: [time] unless a test sets a real one first.
  TimeEngine? engine;

  late final Services services = Services(
    settings: h.services.settings,
    time: engine ?? time,
    auth: h.auth,
    session: session,
    gate: PinPadGate(h.auth, session),
    log: h.services.log,
    reports: h.services.reports,
    timeSource: h.clock,
    serverClock: h.services.serverClock,
  );

  // The default (real) setup and parent-area builders.
  late final ShellDeps deps = ShellDeps(
    toolHost: host,
    everLoaded: MemoryEverLoadedStore(),
    keepScreenOn: (_) async {},
  );

  Future<void> enable(Set<ToolId> tools, {bool setupDone = true}) async {
    // An install that finished setup before modes existed migrates to child (05-open-mode §6).
    var s = services.settings.current.copyWith(
      setupDone: setupDone,
      mode: setupDone ? FamilyMode.child : FamilyMode.unchosen,
    );
    for (final id in ToolId.values) {
      s = s.withTool(id, s.tool(id).copyWith(enabled: tools.contains(id)));
    }
    await services.settings.save(s);
  }
}

Future<_World> _world({bool withPin = true, bool linked = false, Duration idle = parentIdleTimeout}) async {
  final w = _World(
    await Harness.create(email: linked, withPin: withPin, linked: linked),
    idle: idle,
  );
  if (withPin) await w.enable({ToolId.byheart, ToolId.flashcards});
  return w;
}

Future<void> _start(WidgetTester tester, _World w) async {
  await tester.pumpWidget(FamilyApp(services: w.services, deps: w.deps));
  await tester.pumpAndSettle();
}

Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

final _tile = find.byKey(const ValueKey('tile-byheart'));
final _parentHome = find.byKey(const ValueKey('parent-close'));

Future<void> _enterParents(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('home-parents')));
  await tester.pumpAndSettle();
  expect(find.text('Parents only: enter your PIN.'), findsOneWidget);
  await typePin(tester, Harness.pin);
}

void main() {
  testWidgets('first run: setup → Home → parent area → Done → Home', (tester) async {
    final w = await _world(withPin: false);
    await _start(tester, w);
    // A fresh install shows the first-launch choice; "Set up parental controls" starts the child setup.
    expect(find.byKey(const ValueKey('choose-not-now')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('choose-set-up')));
    await tester.pumpAndSettle();
    expect(find.byType(SetupFlow), findsOneWidget);

    final q = tester.widget<Text>(find.byKey(const ValueKey('adult-question'))).data!;
    final m = RegExp(r'What is (\d+) × (\d+)\?').firstMatch(q)!;
    await tester.enterText(find.byKey(const ValueKey('adult-answer')), '${int.parse(m[1]!) * int.parse(m[2]!)}');
    await tester.tap(find.byKey(const ValueKey('adult-continue')));
    await tester.pumpAndSettle();
    await typePin(tester, Harness.pin);
    await typePin(tester, Harness.pin);
    expect(find.text('Which tools can your children use?'), findsOneWidget);
    await tapVisible(tester, find.byKey(const ValueKey('setup-done')));
    await tester.pumpAndSettle();

    // Home with the catalog defaults.
    expect(find.byType(SetupFlow), findsNothing);
    expect(find.byKey(const ValueKey('home-parents')), findsOneWidget);
    expect(w.services.settings.current.setupDone, isTrue);

    await _enterParents(tester);
    expect(find.byType(ParentArea), findsOneWidget);
    expect(_parentHome, findsOneWidget);
    expect(w.session.unlocked, isTrue);

    await tester.tap(_parentHome);
    await tester.pumpAndSettle();
    expect(find.byType(ParentArea), findsNothing);
    expect(find.byKey(const ValueKey('home-parents')), findsOneWidget);
    expect(w.session.unlocked, isFalse);
    await _end(tester);
  });

  testWidgets('a wrong PIN or closing the pad keeps the parent area shut', (tester) async {
    final w = await _world();
    await _start(tester, w);
    await tester.tap(find.byKey(const ValueKey('home-parents')));
    await tester.pumpAndSettle();
    await typePin(tester, '9999');
    expect(find.byType(ParentArea), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pin-gate-close')));
    await tester.pumpAndSettle();
    expect(find.byType(ParentArea), findsNothing);
    expect(w.session.unlocked, isFalse);
    expect(_tile, findsOneWidget);
    await _end(tester);
  });

  testWidgets('system back: inside the parent area first, then Home (locked)', (tester) async {
    final w = await _world();
    await _start(tester, w);
    await _enterParents(tester);
    await tester.tap(find.byKey(const ValueKey('nav-log')));
    await tester.pumpAndSettle();
    expect(find.text('Change log'), findsWidgets);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_parentHome, findsOneWidget, reason: 'back from a sub-page stays in the parent area');
    expect(w.session.unlocked, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ParentArea), findsNothing);
    expect(_tile, findsOneWidget);
    expect(w.session.unlocked, isFalse);
    await _end(tester);
  });

  testWidgets('idle lock: 5 minutes without input returns Home', (tester) async {
    final w = await _world();
    await _start(tester, w);
    await _enterParents(tester);
    await tester.tap(find.byKey(const ValueKey('nav-about')));
    await tester.pumpAndSettle();
    await tester.pump(parentIdleTimeout - const Duration(seconds: 1));
    expect(find.byType(ParentArea), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(ParentArea), findsNothing);
    expect(_tile, findsOneWidget);
    expect(w.session.unlocked, isFalse);

    // The next visit needs the PIN again.
    await tester.tap(find.byKey(const ValueKey('home-parents')));
    await tester.pumpAndSettle();
    expect(find.text('Parents only: enter your PIN.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pin-gate-close')));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('background lock returns Home', (tester) async {
    final w = await _world();
    await _start(tester, w);
    await _enterParents(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pumpAndSettle();
    expect(w.session.unlocked, isFalse);
    expect(find.byType(ParentArea), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(_tile, findsOneWidget);
    await _end(tester);
  });

  testWidgets('a confirm dialog in the parent area goes when the area locks', (tester) async {
    final w = await _world(linked: true);
    await _start(tester, w);
    await _enterParents(tester);
    await tester.tap(find.byKey(const ValueKey('nav-email')));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const ValueKey('email-remove')));
    await tester.pumpAndSettle();
    expect(find.text('Remove the parent email?'), findsOneWidget);
    w.session.lock();
    await tester.pumpAndSettle();
    expect(find.text('Remove the parent email?'), findsNothing);
    expect(_tile, findsOneWidget);
    await _end(tester);
  });

  testWidgets('open a tool from the parent area: locked, and the tool shows', (tester) async {
    final w = await _world();
    await _start(tester, w);
    await _enterParents(tester);
    await tester.tap(find.byKey(const ValueKey('nav-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tool-row-flashcards')));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Open Cheder Flashcards'));
    await tester.pumpAndSettle();
    expect(w.session.unlocked, isFalse);
    expect(find.byType(ParentArea), findsNothing);
    expect(find.byKey(const ValueKey('page-flashcards')), findsOneWidget);
    expect(w.time.counting, ToolId.flashcards);

    // Home, then the parent area again needs the PIN.
    await tester.tap(find.byKey(const ValueKey('toolbar-home')));
    await tester.pumpAndSettle();
    await _enterParents(tester);
    expect(find.byType(ParentArea), findsOneWidget);
    await _end(tester);
  });

  testWidgets('parentNeeded (By Heart sign-in): the real pad, parentResult, parent area stays locked', (tester) async {
    final w = await _world();
    await _start(tester, w);
    await tester.tap(_tile);
    await tester.pumpAndSettle();
    final page = w.host.last;

    page.listener.onMessage(const ParentNeeded(reason: 'signIn'));
    await tester.pumpAndSettle();
    expect(find.text('A grown-up needs to sign in.'), findsOneWidget);
    await typePin(tester, Harness.pin);
    expect(page.sent.last, fromShellParentResult(true));
    expect(w.session.unlocked, isFalse);
    expect(find.byKey(const ValueKey('page-byheart')), findsOneWidget);

    page.listener.onMessage(const ParentNeeded(reason: 'signIn'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pin-gate-close')));
    await tester.pumpAndSettle();
    expect(page.sent.last, fromShellParentResult(false));
    await _end(tester);
  });

  testWidgets('add time behind the real pad: bonus and log entry', (tester) async {
    final w = await _world();
    await w.services.settings.save(
      w.services.settings.current.withTool(
        ToolId.flashcards,
        w.services.settings.current.tool(ToolId.flashcards).copyWith(dailyMinutes: () => 10),
      ),
    );
    w.time.states[ToolId.flashcards] = shell.FakeTimeEngine.left(0);
    await _start(tester, w);
    await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
    await tester.pumpAndSettle();
    expect(find.textContaining('All done with'), findsOneWidget);

    await tester.tap(find.text('Parent: add 15 minutes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Add 15 minutes of Cheder Flashcards'), findsOneWidget);
    await typePin(tester, Harness.pin);
    expect(w.time.bonuses, hasLength(1));
    expect(w.services.log.entries.first.kind, LogKind.timeAdded);
    expect(find.textContaining('All done with'), findsNothing);
    expect(w.session.unlocked, isFalse);
    await _end(tester);
  });

  testWidgets('an off-list link shows the copy sheet, with no PIN pad and nothing opened', (tester) async {
    final w = await _world();
    await _start(tester, w);
    await tester.tap(_tile);
    await tester.pumpAndSettle();
    final mail = Uri.parse('mailto:hello@example.com');
    w.host.last.listener.onNavigation(NavCopyLink(mail));
    await tester.pumpAndSettle();
    expect(find.byType(CopyLinkSheet), findsOneWidget);
    expect(find.text('This link opens outside the app'), findsOneWidget);
    expect(find.byType(PinPad), findsNothing);
    expect(w.session.unlocked, isFalse);
    await _end(tester);
  });

  testWidgets('a settings change in the parent area refreshes the open tool page', (tester) async {
    final w = await _world();
    await _start(tester, w);
    await tester.tap(_tile);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('toolbar-home')));
    await tester.pumpAndSettle();
    await _enterParents(tester);
    await tester.tap(find.byKey(const ValueKey('nav-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tool-row-byheart')));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const ValueKey('byheart-guest')));
    await tester.pumpAndSettle();
    final FamilySettings s = w.services.settings.current;
    expect(s.tool(ToolId.byheart).prefs, isNotEmpty);
    // Back to the parent area's front page, then Done.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(_parentHome);
    await tester.pumpAndSettle();
    expect(find.byType(ParentArea), findsNothing);
    await tester.tap(_tile);
    await tester.pumpAndSettle();
    expect(w.host.pages, hasLength(2), reason: 'a fresh page with the new settings');
    await _end(tester);
  });

  testWidgets('real TimeEngineImpl: switching tools keeps counting the new tool; Home stops it', (tester) async {
    final h = await Harness.create(email: false, withPin: true);
    // Child mode: only child mode counts time (05-open-mode.md §2.5).
    await h.services.settings.save(h.services.settings.current.copyWith(mode: FamilyMode.child, setupDone: true));
    final t0 = tester.binding.clock.now();
    final clock = FakeTimeSource(DateTime(2026, 12, 3, 10), elapsed: () => tester.binding.clock.now().difference(t0));
    final engine = TimeEngineImpl(clock, h.prefs, h.services.settings);
    await engine.load();
    final w = _World(h)..engine = engine;
    await w.enable({ToolId.byheart, ToolId.flashcards});
    await _start(tester, w);

    await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
    await tester.pumpAndSettle();
    expect(engine.counting, ToolId.flashcards);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    // A link to By Heart replaces the Flashcards screen: the new screen starts counting before the old one is
    // disposed, and the old one must not stop the new count.
    w.host.last.listener.onNavigation(const NavSwitchTo(ToolId.byheart));
    await tester.pumpAndSettle();
    expect(w.host.pages.first.disposed, isTrue);
    expect(engine.counting, ToolId.byheart);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.tap(find.byKey(const ValueKey('toolbar-home')));
    await tester.pumpAndSettle();
    expect(engine.counting, isNull);
    final today = engine.today();
    expect(today.seconds[ToolId.flashcards], inInclusiveRange(9, 11));
    expect(today.seconds[ToolId.byheart], inInclusiveRange(4, 6));
    await _end(tester);
    await engine.flushed;
  });
}
