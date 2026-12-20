// Open mode and first launch (docs/family-app/05-open-mode.md §1, §2, §5.2, §10 Package 1, §11).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/contract.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/shell/app.dart';
import 'package:tlt_family/shell/nav_policy.dart';
import 'package:tlt_family/shell/overlays.dart';
import 'package:tlt_family/shell/shell_deps.dart';

import 'fakes.dart';

final _allTools = {for (final t in catalog) t.id};

Future<void> _start(WidgetTester tester, Harness h) async {
  await tester.pumpWidget(FamilyApp(services: h.services, deps: h.deps));
  await tester.pumpAndSettle();
}

/// Unmounts the app so its timers are cancelled.
Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

/// A fresh install: mode unchosen, no PIN, nothing set up.
Harness _freshInstall() => Harness(settings: settingsWith({}, setupDone: false), pinSet: false);

/// Open mode (the default after "Not now") with [enabled] stored (the stored choice is kept under open mode).
Harness _open({Set<ToolId> enabled = const {}, Map<ToolId, int>? minutes}) => Harness(
  settings: settingsWith(enabled, minutes: minutes, mode: FamilyMode.open),
  pinSet: true,
);

void main() {
  group('first launch', () {
    testWidgets('a fresh install shows Screen A, with "Not now" as the focused primary button', (tester) async {
      final h = _freshInstall();
      await _start(tester, h);

      expect(find.text('Set this up with parental controls?'), findsOneWidget);
      expect(find.byKey(const ValueKey('choose-not-now')), findsOneWidget);
      expect(find.byKey(const ValueKey('choose-set-up')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-byheart')), findsNothing);
      final notNow = tester.widget<FilledButton>(find.byKey(const ValueKey('choose-not-now')));
      expect(notNow.autofocus, isTrue);
      await _end(tester);
    });

    testWidgets('"Not now" opens the app in open mode: all eight tools, no PIN, no limit labels', (tester) async {
      final h = _freshInstall();
      h.time.states[ToolId.flashcards] = FakeTimeEngine.left(60);
      await _start(tester, h);

      await tester.tap(find.byKey(const ValueKey('choose-not-now')));
      await tester.pumpAndSettle();

      expect(h.settings.current.mode, FamilyMode.open);
      for (final t in catalog) {
        expect(find.byKey(ValueKey('tile-${t.id.name}')), findsOneWidget, reason: t.name);
      }
      expect(find.byKey(const ValueKey('tile-time-flashcards')), findsNothing);
      expect(find.textContaining('left'), findsNothing);
      expect(h.gate.reasons, isEmpty);
      expect(h.adultGate.reasons, isEmpty);
      expect(h.host.pages, isEmpty);
      await _end(tester);
    });

    testWidgets('"Set up parental controls" runs the child setup, and Back returns to Screen A', (tester) async {
      final h = _freshInstall();
      await _start(tester, h);

      await tester.tap(find.byKey(const ValueKey('choose-set-up')));
      await tester.pumpAndSettle();
      expect(find.text('SETUP'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('setup-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('choose-not-now')), findsOneWidget);
      expect(h.settings.current.mode, FamilyMode.unchosen);
      await _end(tester);
    });

    testWidgets('finishing child setup from Screen A lands on Home', (tester) async {
      final h = Harness(settings: settingsWith({ToolId.byheart}, setupDone: false), pinSet: false);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('choose-set-up')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('SETUP'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      await _end(tester);
    });

    testWidgets('an interrupted child setup (PIN saved, not done) resumes setup, not Screen A', (tester) async {
      final h = Harness(settings: settingsWith({}, setupDone: false), pinSet: true);
      await _start(tester, h);
      expect(find.text('SETUP'), findsOneWidget);
      expect(find.byKey(const ValueKey('choose-not-now')), findsNothing);
      await _end(tester);
    });

    testWidgets('a child-mode install goes straight to Home, with no choice screen', (tester) async {
      final h = Harness(settings: settingsWith({ToolId.byheart, ToolId.flashcards}));
      await _start(tester, h);
      expect(find.byKey(const ValueKey('choose-not-now')), findsNothing);
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-storylibrary')), findsNothing);
      await _end(tester);
    });

    testWidgets('screen A keeps its text and buttons usable at 200% text scale', (tester) async {
      final h = _freshInstall();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(360, 640), textScaler: TextScaler.linear(2)),
          child: FamilyApp(services: h.services, deps: h.deps),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Not now'), findsOneWidget);
      await _end(tester);
    });
  });

  group('open mode Home', () {
    testWidgets('shows every catalog tool, even those stored as off, with no PIN prompt', (tester) async {
      final h = _open(enabled: {ToolId.byheart});
      await _start(tester, h);
      for (final t in catalog) {
        expect(find.byKey(ValueKey('tile-${t.id.name}')), findsOneWidget, reason: t.name);
      }
      expect(h.gate.reasons, isEmpty);
      expect(h.host.pages, isEmpty);
      await _end(tester);
    });

    testWidgets('a single stored tool does not open straight in: open mode keeps Home', (tester) async {
      final h = _open(enabled: {ToolId.flashcards});
      await _start(tester, h);
      expect(h.host.pages, isEmpty);
      expect(find.byKey(const ValueKey('tile-flashcards')), findsOneWidget);
      await _end(tester);
    });

    testWidgets('a tile opens its tool with no time counting and no limit on the bar', (tester) async {
      final h = _open(minutes: {ToolId.flashcards: 1});
      h.time.states[ToolId.flashcards] = TimeState.unlimited;
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();

      expect(h.host.last.tool, ToolId.flashcards);
      expect(find.byKey(const ValueKey('toolbar-time')), findsNothing);
      expect(find.byKey(const ValueKey('toolbar-home')), findsOneWidget);
      expect(h.time.counting, isNull);
      expect(h.time.calls, isEmpty);
      expect(h.host.last.sent.last, fromShellTime(TimeState.unlimited));
      await _end(tester);
    });

    testWidgets('a time-up state from before does not cover the tool in open mode', (tester) async {
      final h = _open(enabled: _allTools);
      h.time.states[ToolId.flashcards] = FakeTimeEngine.left(0);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();
      expect(find.byType(TimesUpOverlay), findsNothing);
      expect(find.byType(ShellMessage), findsNothing);
      expect(h.host.last.sent.last, fromShellTime(TimeState.unlimited));
      await _end(tester);
    });

    testWidgets('a link to another tool switches tools in open mode', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();

      h.host.last.listener.onNavigation(const NavSwitchTo(ToolId.byheart));
      await tester.pumpAndSettle();
      expect(h.host.last.tool, ToolId.byheart);
      expect(find.byType(BlockedScreen), findsNothing);
      await _end(tester);
    });

    testWidgets('a link out asks the adult check (not the PIN), then opens outside the app', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();

      final mail = Uri.parse('mailto:someone@example.com');
      h.host.last.listener.onNavigation(NavExternal(mail));
      await tester.pumpAndSettle();
      expect(h.adultGate.reasons, hasLength(1));
      expect(h.gate.reasons, isEmpty);
      expect(h.opened, [mail]);
      await _end(tester);
    });

    testWidgets('a wrong answer at the links-out gate opens nothing', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
      await tester.pumpAndSettle();

      h.adultGate.answers.add(false);
      h.host.last.listener.onNavigation(NavExternal(Uri.parse('https://example.com/')));
      await tester.pumpAndSettle();
      expect(h.adultGate.reasons, hasLength(1));
      expect(h.opened, isEmpty);
      await _end(tester);
    });

    testWidgets('a tool asking for a grown-up is answered by the adult check in open mode', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('tile-byheart')));
      await tester.pumpAndSettle();

      h.host.last.listener.onMessage(const ParentNeeded(reason: 'signIn'));
      await tester.pumpAndSettle();
      expect(h.adultGate.reasons, hasLength(1));
      expect(h.gate.reasons, isEmpty);
      await _end(tester);
    });
  });

  group('the Parents button', () {
    testWidgets('open mode: the adult check, then the Parents page (no PIN, no session)', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);

      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();
      expect(h.adultGate.reasons, hasLength(1));
      expect(h.gate.reasons, isEmpty);
      expect(find.text('OPEN PARENTS'), findsOneWidget);
      expect(h.session.unlocked, isFalse);
      await _end(tester);
    });

    testWidgets('open mode: a wrong answer keeps Home', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      h.adultGate.answers.add(false);
      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();
      expect(find.text('OPEN PARENTS'), findsNothing);
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      await _end(tester);
    });

    testWidgets('open mode: the Parents page can start child setup', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('OPEN PARENTS'));
      await tester.pumpAndSettle();
      expect(find.text('SETUP'), findsOneWidget);
      // Setup can be backed out of: open mode returns Home, with nothing changed.
      await tester.tap(find.byKey(const ValueKey('setup-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      expect(h.settings.current.mode, FamilyMode.open);
      await _end(tester);
    });

    testWidgets('child mode keeps the PIN for the Parents button and the links out', (tester) async {
      final h = Harness(settings: settingsWith({ToolId.byheart, ToolId.flashcards}));
      await _start(tester, h);

      await tester.tap(find.byKey(const ValueKey('home-parents')));
      await tester.pumpAndSettle();
      expect(h.gate.reasons, ['Parents only: enter your PIN.']);
      expect(h.adultGate.reasons, isEmpty);
      await _end(tester);
    });
  });

  group('the Home card', () {
    testWidgets('shows in open mode until its X is tapped once, and does not come back after a restart', (
      tester,
    ) async {
      final h = _freshInstall();
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('choose-not-now')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('setup-prompt')), findsOneWidget);
      expect(find.text('Using this with children?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('setup-prompt-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setup-prompt')), findsNothing);
      expect(h.settings.current.setupPromptDismissed, isTrue);
      await _end(tester);

      // A restart with the saved settings: still hidden, the Parents button stays.
      final again = Harness(settings: h.settings.current);
      await _start(tester, again);
      expect(find.byKey(const ValueKey('setup-prompt')), findsNothing);
      expect(find.byKey(const ValueKey('home-parents')), findsOneWidget);
      await _end(tester);
    });

    testWidgets('its button starts child setup', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      await tester.tap(find.byKey(const ValueKey('setup-prompt-set-up')));
      await tester.pumpAndSettle();
      expect(find.text('SETUP'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('is never shown in child mode', (tester) async {
      final h = Harness(settings: settingsWith({ToolId.byheart}));
      await _start(tester, h);
      expect(find.byKey(const ValueKey('setup-prompt')), findsNothing);
      await _end(tester);
    });
  });

  group('accessibility', () {
    testWidgets('a tile is announced by its English name first, with its Hebrew title', (tester) async {
      final handle = tester.ensureSemantics();
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      expect(find.bySemanticsLabel(RegExp(r'^By Heart, Hebrew word בַּעַל פֶּה')), findsOneWidget);
      handle.dispose();
      await _end(tester);
    });

    testWidgets('the Home card close button says what it does', (tester) async {
      final h = _open(enabled: _allTools);
      await _start(tester, h);
      expect(find.byTooltip('Hide this suggestion'), findsOneWidget);
      await _end(tester);
    });
  });

  // Regression: SetupFlow saves mode child just before it calls onDone. While the mode was not child the shell wrapped
  // setup in a Scaffold with a Back button and dropped the wrapper once the mode became child, so the save remounted
  // the flow at its first step and the old flow (no longer mounted) never called onDone: one tap on "Turn on" put the
  // parent back at the adult check.
  group('finishing child setup', () {
    Future<_SetupProbe> startSetup(WidgetTester tester, Harness h, {required bool fromScreenA}) async {
      final probe = _SetupProbe();
      await tester.pumpWidget(FamilyApp(services: h.services, deps: _depsWithSetup(h, probe)));
      await tester.pumpAndSettle();
      if (fromScreenA) {
        await tester.tap(find.byKey(const ValueKey('choose-set-up')));
      } else {
        await tester.tap(find.byKey(const ValueKey('home-parents')));
        await tester.pumpAndSettle();
        await tester.longPress(find.text('OPEN PARENTS'));
      }
      await tester.pumpAndSettle();
      expect(find.text('STEP 0'), findsOneWidget);
      return probe;
    }

    Future<void> finish(WidgetTester tester, _SetupProbe probe) async {
      for (var i = 0; i < _SetupProbe.steps; i++) {
        await tester.tap(find.byKey(const ValueKey('probe-next')));
        // A frame before the flow's async work ends, as on a device (the save already reached the shell).
        await tester.pump();
        await tester.pumpAndSettle();
      }
    }

    testWidgets('from open mode, one tap on the last step lands on child Home', (tester) async {
      final h = _open(enabled: {ToolId.byheart, ToolId.flashcards});
      final probe = await startSetup(tester, h, fromScreenA: false);
      await finish(tester, probe);

      expect(h.settings.current.mode, FamilyMode.child);
      expect(probe.mounts, 1, reason: 'setup must not restart from its first step');
      expect(probe.done, 1);
      expect(find.textContaining('STEP'), findsNothing);
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-storylibrary')), findsNothing);
      await _end(tester);
    });

    testWidgets('from Screen A, one tap on the last step lands on child Home', (tester) async {
      final h = Harness(settings: settingsWith({ToolId.byheart}, setupDone: false), pinSet: false);
      final probe = await startSetup(tester, h, fromScreenA: true);
      await finish(tester, probe);

      expect(h.settings.current.mode, FamilyMode.child);
      expect(probe.mounts, 1);
      expect(probe.done, 1);
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      await _end(tester);
    });

    testWidgets('a resumed setup (PIN saved, mode unchosen) also finishes in one tap', (tester) async {
      final h = Harness(settings: settingsWith({ToolId.byheart}, setupDone: false), pinSet: true);
      final probe = _SetupProbe();
      await tester.pumpWidget(FamilyApp(services: h.services, deps: _depsWithSetup(h, probe)));
      await tester.pumpAndSettle();
      expect(find.text('STEP 0'), findsOneWidget);
      await finish(tester, probe);

      expect(probe.mounts, 1);
      expect(probe.done, 1);
      expect(find.byKey(const ValueKey('tile-byheart')), findsOneWidget);
      await _end(tester);
    });
  });
}

/// The harness's deps with a setup that behaves like SetupFlow: several steps of its own state, and a last step that
/// saves mode child, does more async work, then calls onDone only if it is still mounted.
ShellDeps _depsWithSetup(Harness h, _SetupProbe probe) {
  final d = h.deps;
  return ShellDeps(
    toolHost: d.toolHost,
    everLoaded: d.everLoaded,
    openExternal: d.openExternal,
    keepScreenOn: d.keepScreenOn,
    adultGate: d.adultGate,
    openParentsBuilder: d.openParentsBuilder,
    parentAreaBuilder: d.parentAreaBuilder,
    setupBuilder: (context, services, onDone) => _ProbeSetup(probe: probe, settings: services.settings, onDone: onDone),
  );
}

class _SetupProbe {
  static const steps = 3;
  int mounts = 0;
  int done = 0;
}

class _ProbeSetup extends StatefulWidget {
  const _ProbeSetup({required this.probe, required this.settings, required this.onDone});
  final _SetupProbe probe;
  final SettingsStore settings;
  final VoidCallback onDone;

  @override
  State<_ProbeSetup> createState() => _ProbeSetupState();
}

class _ProbeSetupState extends State<_ProbeSetup> {
  int _step = 0;

  @override
  void initState() {
    super.initState();
    widget.probe.mounts++;
  }

  Future<void> _next() async {
    if (_step < _SetupProbe.steps - 1) {
      setState(() => _step++);
      return;
    }
    await widget.settings.save(widget.settings.current.copyWith(setupDone: true, mode: FamilyMode.child));
    // SetupFlow then logs parental_on (real I/O): frames run before onDone, as on a device.
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (!mounted) return;
    widget.probe.done++;
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(key: const ValueKey('probe-next'), onPressed: _next, child: Text('STEP $_step')),
  );
}
