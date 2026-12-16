// The app (docs/family-app/03-plan.md §4.A): routing between SetupFlow, Home, the tool screen and ParentArea, plus
// the lifecycle hooks. The class name and the `services` parameter are fixed (§2.10): main.dart constructs it.

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/contract.dart';
import '../core/settings.dart';
import '../services.dart';
import 'home.dart';
import 'shell_deps.dart';
import 'tool_screen.dart';

/// The app: routing between SetupFlow, Home, the tool screen and ParentArea, plus the lifecycle hooks.
class FamilyApp extends StatelessWidget {
  const FamilyApp({super.key, required this.services, this.deps});

  final Services services;

  /// The shell's platform pieces; [ShellDeps.production] when null. Widget tests pass fakes.
  final ShellDeps? deps;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Torah Learning Tools',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2F5D8A), useMaterial3: true),
      home: ShellRoot(services: services, deps: deps ?? ShellDeps.production()),
    );
  }
}

enum ShellRoute { loading, setup, home, tool, parent }

class ShellRoot extends StatefulWidget {
  const ShellRoot({super.key, required this.services, required this.deps});

  final Services services;
  final ShellDeps deps;

  @override
  State<ShellRoot> createState() => ShellRootState();
}

class ShellRootState extends State<ShellRoot> {
  late final AppLifecycleListener _lifecycle;
  final List<StreamSubscription<Object?>> _subs = [];

  ShellRoute _route = ShellRoute.loading;

  /// The last opened tool: the only one that keeps its page (02 §3.1).
  ToolId? _activeTool;

  /// The settings the active tool's page was created with (only the parts the page sees).
  String? _activeSnapshot;

  /// Bumped to give the active tool a fresh page.
  int _generation = 0;

  /// The first page of the active tool's view (null: its home).
  Uri? _activeStartUrl;

  bool _resumed = true;
  bool _networkKnownDown = false;
  Set<ToolId> _everLoaded = {};
  bool _gateOpen = false;

  Services get _s => widget.services;

  @visibleForTesting
  ShellRoute get route => _route;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _resumed = state == null || state == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _subs.add(_s.settings.changes.listen(_onSettings));
    _subs.add(_s.session.changes.listen(_onSession));
    _boot();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _boot() async {
    _syncServerClock();
    final everLoaded = await widget.deps.everLoaded.load();
    bool pinSet;
    try {
      pinSet = await _s.auth.isPinSet();
    } catch (e) {
      debugPrint('isPinSet failed: $e');
      pinSet = false;
    }
    if (!mounted) return;
    final settings = _s.settings.current;
    setState(() {
      _everLoaded = everLoaded;
      _route = (!settings.setupDone || !pinSet) ? ShellRoute.setup : ShellRoute.home;
    });
    // Exactly one enabled tool opens straight into it on a cold start (01 §2).
    final enabled = settings.enabledTools;
    if (_route == ShellRoute.home && enabled.length == 1) _openTool(enabled.single);
  }

  // --- lifecycle ------------------------------------------------------------------------------------------------

  void _onLifecycle(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed && !_resumed) _syncServerClock();
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      // The parent area re-locks when the app goes to the background (04 §7.4).
      _s.session.lock();
    }
    if (resumed != _resumed) setState(() => _resumed = resumed);
  }

  /// On launch and resume: our server's Date header → the time engine's day calculation (02 §4).
  Future<void> _syncServerClock() async {
    DateTime? now;
    try {
      now = await _s.serverClock.serverNow();
    } catch (_) {
      now = null;
    }
    if (now == null || !mounted) return;
    _s.time.applyServerTime(now);
    if (_networkKnownDown) setState(() => _networkKnownDown = false);
  }

  // --- settings and session -------------------------------------------------------------------------------------

  void _onSettings(FamilySettings next) {
    if (!mounted) return;
    setState(() {
      final tool = _activeTool;
      if (tool != null && (!next.isEnabled(tool) || _snapshotOf(tool, next) != _activeSnapshot)) {
        // The page's settings snapshot is stale: dispose it; the next open gets a fresh one (02 §3.1).
        _activeTool = null;
        _activeSnapshot = null;
        if (_route == ShellRoute.tool) _route = ShellRoute.home;
      }
    });
  }

  /// What a tool's page sees of the settings: its contract settings object.
  String _snapshotOf(ToolId tool, FamilySettings s) => jsonEncode(settingsPayload(tool, s));

  void _onSession(bool unlocked) {
    if (!mounted || unlocked || _route != ShellRoute.parent) return;
    setState(() => _route = ShellRoute.home);
  }

  // --- navigation -----------------------------------------------------------------------------------------------

  /// Opens [tool], at [url] when a link from another tool asked for one of its pages.
  void _openTool(ToolId tool, [Uri? url]) {
    final settings = _s.settings.current;
    if (!settings.isEnabled(tool)) return;
    setState(() {
      if (_activeTool != tool) {
        _activeTool = tool;
        _activeStartUrl = url;
        _activeSnapshot = _snapshotOf(tool, settings);
        _generation++;
      }
      _route = ShellRoute.tool;
    });
  }

  void _goHome() {
    if (!mounted) return;
    setState(() => _route = ShellRoute.home);
  }

  Future<void> _openParents() async {
    if (_gateOpen) return;
    _gateOpen = true;
    bool ok;
    try {
      ok = await _s.gate.unlock(context, reason: 'Parents only: enter your PIN.');
    } finally {
      _gateOpen = false;
    }
    if (!ok || !mounted) return;
    _s.session.unlockedNow();
    setState(() => _route = ShellRoute.parent);
  }

  void _leaveParents() {
    _s.session.lock();
    _goHome();
  }

  void _onSetupDone() {
    if (!mounted) return;
    setState(() => _route = ShellRoute.home);
  }

  void _onNetworkState(bool down) {
    if (!mounted) return;
    if (!down) {
      final tool = _activeTool;
      if (tool != null && !_everLoaded.contains(tool)) _everLoaded = {..._everLoaded, tool};
    }
    if (down != _networkKnownDown) setState(() => _networkKnownDown = down);
  }

  // --- build ----------------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final tool = _activeTool;
    final toolVisible = _route == ShellRoute.tool && tool != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (tool != null)
          Offstage(
            offstage: !toolVisible,
            child: TickerMode(
              enabled: toolVisible,
              child: ToolScreen(
                key: ValueKey('tool-$_generation'),
                services: _s,
                deps: widget.deps,
                tool: tool,
                visible: toolVisible,
                resumed: _resumed,
                networkKnownDown: _networkKnownDown,
                everLoaded: _everLoaded,
                onHome: _goHome,
                onSwitchTo: _openTool,
                startUrl: _activeStartUrl,
                onNetworkState: _onNetworkState,
              ),
            ),
          ),
        if (!toolVisible) _buildRoute(context),
      ],
    );
  }

  Widget _buildRoute(BuildContext context) {
    switch (_route) {
      case ShellRoute.loading:
      case ShellRoute.tool:
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      case ShellRoute.setup:
        return widget.deps.setupBuilder(context, _s, _onSetupDone);
      case ShellRoute.home:
        return HomeScreen(
          tools: _s.settings.current.enabledTools,
          timeFor: _s.time.stateFor,
          onOpen: _openTool,
          onParents: _openParents,
        );
      case ShellRoute.parent:
        // ParentArea handles system back itself (back inside its own pages first, then it leaves, locked) and
        // reports idle input with session.touch(). A second PopScope here would also fire on every back and
        // close the whole area from a sub-page.
        return widget.deps.parentAreaBuilder(context, _s, _leaveParents, (t) {
          _s.session.lock();
          _openTool(t);
        });
    }
  }
}
