// Fakes for the shell's widget tests. They implement the frozen core interfaces only, so the tests don't depend on
// package B's implementations.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:tlt_family/audio/audio_controller.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/parent_auth.dart';
import 'package:tlt_family/core/reports.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/services.dart';
import 'package:tlt_family/shell/shell_deps.dart';
import 'package:tlt_family/shell/tool_host.dart';
import 'package:tlt_family/time/server_clock.dart';

/// Settings with exactly [enabled] switched on. Child mode once set up (what every install before modes was), unchosen
/// otherwise; pass [mode] to choose another.
FamilySettings settingsWith(Set<ToolId> enabled, {Map<ToolId, int>? minutes, bool setupDone = true, FamilyMode? mode}) {
  var s = FamilySettings.initial().copyWith(
    setupDone: setupDone,
    mode: mode ?? (setupDone ? FamilyMode.child : FamilyMode.unchosen),
  );
  for (final id in ToolId.values) {
    s = s.withTool(id, s.tool(id).copyWith(enabled: enabled.contains(id), dailyMinutes: () => minutes?[id]));
  }
  return s;
}

class FakeSettingsStore implements SettingsStore {
  FakeSettingsStore(this._current);

  FamilySettings _current;
  final _changes = StreamController<FamilySettings>.broadcast(sync: true);

  @override
  FamilySettings get current => _current;

  @override
  Stream<FamilySettings> get changes => _changes.stream;

  @override
  Future<void> load() async {}

  @override
  Future<void> save(FamilySettings next) async {
    _current = next;
    _changes.add(next);
  }
}

class FakeTimeEngine implements TimeEngine {
  final Map<ToolId, TimeState> states = {};
  final List<String> calls = [];
  final List<(ToolId, Duration)> bonuses = [];
  final List<DateTime> serverTimes = [];
  ToolId? counting;
  final _events = StreamController<TimeEvent>.broadcast(sync: true);
  final _ticks = StreamController<void>.broadcast(sync: true);

  static TimeState left(int seconds) =>
      TimeState(secondsLeft: seconds, warning: seconds > 0 && seconds <= warningSeconds, exhausted: seconds == 0);

  void emit(TimeEvent e) => _events.add(e);
  void tick() => _ticks.add(null);

  @override
  Future<void> load() async {}

  @override
  void startCounting(ToolId tool) {
    counting = tool;
    calls.add('start:${tool.name}');
  }

  @override
  void stopCounting() {
    counting = null;
    calls.add('stop');
  }

  @override
  TimeState stateFor(ToolId tool) => states[tool] ?? TimeState.unlimited;

  @override
  Stream<TimeEvent> get events => _events.stream;

  @override
  Stream<void> get ticks => _ticks.stream;

  @override
  Future<void> addBonus(ToolId tool, Duration extra) async {
    bonuses.add((tool, extra));
    states[tool] = left(extra.inSeconds);
  }

  @override
  DayUsage today() => const DayUsage(day: '2026-12-03', seconds: {}, totalSeconds: 0);

  @override
  List<DayUsage> lastDays(int n) => [for (var i = 0; i < n; i++) today()];

  @override
  void applyServerTime(DateTime serverNow) => serverTimes.add(serverNow);
}

class FakeParentAuth implements ParentAuth {
  FakeParentAuth({this.pinSet = true});
  bool pinSet;

  @override
  Future<bool> isPinSet() async => pinSet;

  @override
  bool get emailFeaturesEnabled => false;

  @override
  Stream<ParentAuthEvent> get events => const Stream.empty();

  @override
  Future<PendingCode?> pendingEmailLink() async => null;

  @override
  Future<PendingCode?> pendingRecoveryCode() async => null;

  @override
  Future<RecoveryGrant?> pendingRecoveryGrant() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('FakeParentAuth: ${invocation.memberName}');
}

class FakeSession implements ParentSession {
  bool _unlocked = false;
  int touches = 0;
  final _changes = StreamController<bool>.broadcast(sync: true);

  @override
  bool get unlocked => _unlocked;

  @override
  Stream<bool> get changes => _changes.stream;

  @override
  void unlockedNow() {
    _unlocked = true;
    _changes.add(true);
  }

  @override
  void lock() {
    if (!_unlocked) return;
    _unlocked = false;
    _changes.add(false);
  }

  @override
  void touch() => touches++;
}

/// Answers each unlock with the next entry of [answers] (true when it runs out).
class FakeGate implements ParentGate {
  final List<bool> answers = [];
  final List<String> reasons = [];

  @override
  Future<bool> unlock(BuildContext context, {required String reason}) async {
    reasons.add(reason);
    return answers.isEmpty ? true : answers.removeAt(0);
  }
}

class FakeChangeLog implements ChangeLog {
  @override
  final List<LogEntry> entries = [];

  @override
  Future<void> load() async {}

  @override
  Future<void> append(LogEntry e) async => entries.insert(0, e);

  @override
  List<LogEntry> get pinned => [];
}

class FakeReports implements ToolReports {
  final Map<ToolId, (int, Set<String>)> ready = {};
  final List<ActivityEntry> activity = [];
  @override
  List<ReportedChild> byHeartChildren = [];

  @override
  Future<void> load() async {}

  @override
  void recordReady(ToolId tool, int contract, Set<String> supports) => ready[tool] = (contract, supports);

  @override
  Set<String>? supportedKeys(ToolId tool) => ready[tool]?.$2;

  @override
  void recordActivity(ActivityEntry e) => activity.insert(0, e);

  @override
  List<ActivityEntry> recent(ToolId tool) => activity.where((e) => e.tool == tool).toList();

  @override
  void recordByHeartChildren(List<ReportedChild> children) => byHeartChildren = children;
}

class FakeTimeSource implements TimeSource {
  DateTime now = DateTime(2026, 12, 3, 10);

  @override
  DateTime wallNow() => now;

  @override
  Duration monotonic() => Duration.zero;
}

class FakeServerClock implements ServerClock {
  DateTime? answer;
  int calls = 0;

  @override
  http.Client get client => throw UnsupportedError('FakeServerClock.client');

  @override
  Uri get url => Uri.parse('https://example.invalid/');

  @override
  Future<DateTime?> serverNow() async {
    calls++;
    return answer;
  }
}

class FakeToolPage implements ToolPage {
  FakeToolPage(this.tool, this.snapshot, this.listener);

  @override
  final ToolId tool;
  final FamilySettings snapshot;
  final ToolPageListener listener;

  final List<Map<String, Object?>> sent = [];
  int pauses = 0;
  int retries = 0;
  int backs = 0;
  bool canGoBackResult = false;
  bool disposed = false;
  bool _started = false;

  @override
  bool get started => _started;

  @override
  Future<void> start() async => _started = true;

  @override
  Widget buildView(BuildContext context) => SizedBox.expand(key: ValueKey('page-${tool.name}'));

  @override
  Future<void> retry() async => retries++;

  final List<Uri> opened = [];

  @override
  Future<void> open(Uri url) async => opened.add(url);

  @override
  Future<bool> canGoBack() async => canGoBackResult;

  @override
  Future<void> goBack() async => backs++;

  @override
  Future<void> send(Map<String, Object?> fromShell) async => sent.add(fromShell);

  @override
  Future<void> pausePlayback() async => pauses++;

  @override
  Future<void> dispose() async => disposed = true;

  List<Object?> get sentTypes => [for (final m in sent) m['type']];
}

class FakeToolHost implements ToolHost {
  final List<FakeToolPage> pages = [];

  FakeToolPage get last => pages.last;

  /// The startUrl of each create, in order.
  final List<Uri?> startUrls = [];

  @override
  ToolPage create(ToolId tool, FamilySettings snapshot, ToolPageListener listener, {Uri? startUrl}) {
    final p = FakeToolPage(tool, snapshot, listener);
    pages.add(p);
    startUrls.add(startUrl);
    return p;
  }
}

/// Everything a shell test needs, wired together.
class Harness {
  Harness({required FamilySettings settings, bool pinSet = true, Set<ToolId>? everLoaded, this.audio})
    : settings = FakeSettingsStore(settings),
      auth = FakeParentAuth(pinSet: pinSet),
      everLoaded = MemoryEverLoadedStore(everLoaded);

  final FakeSettingsStore settings;
  final FakeParentAuth auth;
  final time = FakeTimeEngine();
  final session = FakeSession();
  final gate = FakeGate();

  /// Open mode's gate (links out, the Parents button in open mode).
  final adultGate = FakeGate();
  final log = FakeChangeLog();
  final reports = FakeReports();
  final timeSource = FakeTimeSource();
  final serverClock = FakeServerClock();
  final host = FakeToolHost();
  final MemoryEverLoadedStore everLoaded;
  final List<bool> keepAwake = [];

  /// Native audio, for the shiurim tools' tests (built over [settings] by the test).
  AudioController? audio;

  Services get services => Services(
    settings: settings,
    time: time,
    auth: auth,
    session: session,
    gate: gate,
    log: log,
    reports: reports,
    timeSource: timeSource,
    serverClock: serverClock,
    audio: audio,
  );

  ShellDeps get deps => ShellDeps(
    toolHost: host,
    everLoaded: everLoaded,
    keepScreenOn: (on) async => keepAwake.add(on),
    setupBuilder: (context, services, onDone) => _Stub(label: 'SETUP', onTap: onDone),
    adultGate: adultGate,
    openParentsBuilder: (context, services, onSetUp, onExit) =>
        _Stub(label: 'OPEN PARENTS', onTap: onExit, onLongPress: onSetUp),
    parentAreaBuilder: (context, services, onExit, onOpenTool) =>
        _Stub(label: 'PARENT AREA', onTap: onExit, onLongPress: () => onOpenTool(ToolId.byheart)),
  );
}

class _Stub extends StatelessWidget {
  const _Stub({required this.label, required this.onTap, this.onLongPress});
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    onLongPress: onLongPress,
    child: Center(child: Text(label, textDirection: TextDirection.ltr)),
  );
}
