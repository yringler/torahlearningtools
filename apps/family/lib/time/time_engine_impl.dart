// Owner: package B (docs/family-app/03-plan.md §4.B). The class name and constructor are fixed (§2.8; the third
// parameter is a step-0 decision, see "Step 0 notes" in 03-plan.md).

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/catalog.dart';
import '../core/settings.dart';
import '../core/time.dart';

/// Usage days kept (the week summary needs 7; 14 leaves room).
const int usageDaysKept = 14;

/// A single tick never adds more than this (02 §4, gotcha 13).
const Duration maxTick = Duration(seconds: 2);

/// Persist every this many ticks while counting (and on every stop), so a kill loses at most about 10 s.
const int persistEveryTicks = 10;

/// The server offset is used only when the device clock is off by more than this.
const Duration serverOffsetThreshold = Duration(minutes: 10);

/// TimeEngine per docs/family-app/02-technical.md §4. Usage in shared_preferences key `family.v1.usage`:
/// `{maxWallSeen, serverOffsetMs, days: {"yyyy-mm-dd": {tools: {id: secs}, total: secs, bonus: {tools: {id: secs},
/// total: secs}}}}`. Limits from [settings].current.
///
/// - Counts only between [startCounting] and [stopCounting], in 1 s ticks measured on the monotonic clock and
///   capped at 2 s each, so a suspended isolate or a missed tick can't add a jump.
/// - The day is the local date of (wall + server offset − 4 h). It never moves backwards: the engine keeps the
///   latest effective wall time seen (`maxWallSeen`) and uses the later of the two, so setting the clock back never
///   gives a fresh day, and setting it forward then back spends the future day.
class TimeEngineImpl implements TimeEngine {
  TimeEngineImpl(this.clock, this.prefs, this.settings);

  final TimeSource clock;
  final SharedPreferencesAsync prefs;
  final SettingsStore settings;

  final Map<String, _Day> _days = {};
  int? _maxWallSeen;
  int _serverOffsetMs = 0;

  ToolId? _counting;
  Duration _lastTick = Duration.zero;
  int _carryMs = 0;
  int _ticksSincePersist = 0;
  int? _prevLeft;
  Timer? _timer;

  final StreamController<TimeEvent> _events = StreamController.broadcast(sync: true);
  final StreamController<void> _ticks = StreamController.broadcast(sync: true);
  Future<void> _tail = Future.value();

  /// The last queued write (tests await it).
  Future<void> get flushed => _tail;

  /// The tool being counted, if any.
  ToolId? get counting => _counting;

  @override
  Stream<TimeEvent> get events => _events.stream;

  @override
  Stream<void> get ticks => _ticks.stream;

  // ───────────────────────── Persistence ─────────────────────────

  @override
  Future<void> load() async {
    _days.clear();
    _maxWallSeen = null;
    _serverOffsetMs = 0;
    final raw = await prefs.getString(usagePrefsKey);
    if (raw == null) return;
    Object? j;
    try {
      j = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (j is! Map) return;
    final mw = j['maxWallSeen'];
    final off = j['serverOffsetMs'];
    _maxWallSeen = mw is int ? mw : null;
    _serverOffsetMs = off is int ? off : 0;
    final days = j['days'];
    if (days is Map) {
      for (final e in days.entries) {
        if (e.key is String && _isDayKey(e.key as String)) _days[e.key as String] = _Day.fromJson(e.value);
      }
    }
  }

  Future<void> _persist() {
    _prune();
    final json = jsonEncode({
      'maxWallSeen': _maxWallSeen,
      'serverOffsetMs': _serverOffsetMs,
      'days': {for (final e in _days.entries) e.key: e.value.toJson()},
    });
    _ticksSincePersist = 0;
    final write = _tail.then((_) => prefs.setString(usagePrefsKey, json));
    _tail = write.catchError((Object _) {});
    return write;
  }

  void _prune() {
    final keep = <String>{for (final d in _dayKeysBack(_dayKey(), usageDaysKept)) d};
    final oldest = keep.reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    _days.removeWhere((k, _) => k.compareTo(oldest) < 0);
  }

  // ───────────────────────── Days ─────────────────────────

  /// The current day key; also moves maxWallSeen forward.
  String _dayKey() {
    final eff = clock.wallNow().millisecondsSinceEpoch + _serverOffsetMs;
    final seen = _maxWallSeen;
    final t = seen == null ? eff : max(seen, eff);
    _maxWallSeen = t;
    return dayKeyOf(t);
  }

  _Day _day(String key) => _days[key] ??= _Day();

  // ───────────────────────── Counting ─────────────────────────

  /// Counting happens only in child mode (docs/family-app/05-open-mode.md §2.5): open mode writes no usage.
  bool get _limitsInForce => settings.current.mode == FamilyMode.child;

  @override
  void startCounting(ToolId tool) {
    if (!_limitsInForce) {
      stopCounting();
      return;
    }
    if (_counting == tool && _timer != null) return;
    if (_counting != null) _addElapsed();
    _timer?.cancel();
    _counting = tool;
    _lastTick = clock.monotonic();
    _carryMs = 0;
    _prevLeft = stateFor(tool).secondsLeft;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void stopCounting() {
    if (_counting == null) return;
    _addElapsed();
    _timer?.cancel();
    _timer = null;
    _counting = null;
    _prevLeft = null;
    unawaited(_persist());
  }

  void _tick() {
    final tool = _counting;
    if (tool == null) return;
    _addElapsed();
    if (_ticks.hasListener) _ticks.add(null);
    _checkCrossings(tool);
    if (++_ticksSincePersist >= persistEveryTicks) unawaited(_persist());
  }

  /// Adds the monotonic time since the last tick (at most 2 s) to the current day.
  void _addElapsed() {
    final tool = _counting;
    if (tool == null) return;
    final now = clock.monotonic();
    var delta = now - _lastTick;
    _lastTick = now;
    if (delta.isNegative) delta = Duration.zero;
    if (delta > maxTick) delta = maxTick;
    final ms = _carryMs + delta.inMilliseconds;
    final secs = ms ~/ 1000;
    _carryMs = ms % 1000;
    if (secs == 0) return;
    final d = _day(_dayKey());
    d.tools[tool] = (d.tools[tool] ?? 0) + secs;
    d.total += secs;
  }

  void _checkCrossings(ToolId tool) {
    final left = stateFor(tool).secondsLeft;
    final prev = _prevLeft;
    _prevLeft = left;
    if (left == null || prev == null) return;
    if (prev > 0 && left == 0) {
      _events.add(TimeExpired(tool));
    } else if (prev > warningSeconds && left <= warningSeconds && left > 0) {
      _events.add(TimeWarning(tool));
    }
  }

  // ───────────────────────── Limits ─────────────────────────

  /// Seconds left under the tool's own limit and under the daily total (null = that limit is off), today.
  ({int? tool, int? total}) _left(ToolId tool, _Day? d) {
    final s = settings.current;
    final toolMin = s.tool(tool).dailyMinutes;
    final totalMin = s.profile.dailyTotalMinutes;
    return (
      tool: toolMin == null ? null : toolMin * 60 + (d?.bonusTools[tool] ?? 0) - (d?.tools[tool] ?? 0),
      total: totalMin == null ? null : totalMin * 60 + (d?.bonusTotal ?? 0) - (d?.total ?? 0),
    );
  }

  @override
  TimeState stateFor(ToolId tool) {
    if (!_limitsInForce) return TimeState.unlimited;
    final l = _left(tool, _days[_dayKey()]);
    final candidates = [?l.tool, ?l.total];
    if (candidates.isEmpty) return TimeState.unlimited;
    final left = max(0, candidates.reduce(min));
    return TimeState(secondsLeft: left, warning: left > 0 && left <= warningSeconds, exhausted: left == 0);
  }

  @override
  Future<void> addBonus(ToolId tool, Duration extra) {
    final key = _dayKey();
    final d = _day(key);
    final l = _left(tool, d);
    final secs = extra.inSeconds;
    var toTool = l.tool != null && l.tool! <= 0;
    var toTotal = l.total != null && l.total! <= 0;
    if (!toTool && !toTotal) {
      // Nothing exhausted yet: extend whichever limit binds now (both when they're equal).
      final lo = [?l.tool, ?l.total];
      if (lo.isNotEmpty) {
        final m = lo.reduce(min);
        toTool = l.tool == m;
        toTotal = l.total == m;
      }
    }
    // An exhausted limit restarts from 0 left, not from the overrun during the busy grace.
    if (toTool) d.bonusTools[tool] = (d.bonusTools[tool] ?? 0) + secs + max(0, -(l.tool!));
    if (toTotal) d.bonusTotal += secs + max(0, -(l.total!));
    if (_counting == tool) _prevLeft = stateFor(tool).secondsLeft;
    if (_ticks.hasListener) _ticks.add(null);
    return _persist();
  }

  // ───────────────────────── Reports ─────────────────────────

  @override
  DayUsage today() => _usage(_dayKey());

  @override
  List<DayUsage> lastDays(int n) => [for (final k in _dayKeysBack(_dayKey(), n)) _usage(k)];

  DayUsage _usage(String key) {
    final d = _days[key];
    return DayUsage(day: key, seconds: Map.unmodifiable(d?.tools ?? const {}), totalSeconds: d?.total ?? 0);
  }

  // ───────────────────────── Server time ─────────────────────────

  @override
  void applyServerTime(DateTime serverNow) {
    final wall = clock.wallNow().millisecondsSinceEpoch;
    final offset = serverNow.millisecondsSinceEpoch - wall;
    _serverOffsetMs = offset.abs() > serverOffsetThreshold.inMilliseconds ? offset : 0;
    // The server's word repairs a clock that was set forward by mistake; days already counted keep their usage.
    _maxWallSeen = wall + _serverOffsetMs;
    unawaited(_persist());
  }

  /// Test hook: the offset in use.
  int get serverOffsetMs => _serverOffsetMs;
}

/// "yyyy-mm-dd" of the local date of ([effectiveWallMs] − 4 h).
String dayKeyOf(int effectiveWallMs) {
  final t = DateTime.fromMillisecondsSinceEpoch(effectiveWallMs - dayStartOffset.inMilliseconds);
  return _fmt(t.year, t.month, t.day);
}

String _fmt(int y, int m, int d) =>
    '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';

bool _isDayKey(String k) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(k);

/// [key] and the n − 1 calendar days before it, newest first.
List<String> _dayKeysBack(String key, int n) {
  final y = int.parse(key.substring(0, 4));
  final m = int.parse(key.substring(5, 7));
  final d = int.parse(key.substring(8, 10));
  return [
    for (var i = 0; i < n; i++)
      () {
        final t = DateTime.utc(y, m, d - i);
        return _fmt(t.year, t.month, t.day);
      }(),
  ];
}

class _Day {
  final Map<ToolId, int> tools = {};
  int total = 0;
  final Map<ToolId, int> bonusTools = {};
  int bonusTotal = 0;

  Map<String, Object?> toJson() => {
    'tools': {for (final e in tools.entries) toolKey(e.key): e.value},
    'total': total,
    'bonus': {
      'tools': {for (final e in bonusTools.entries) toolKey(e.key): e.value},
      'total': bonusTotal,
    },
  };

  factory _Day.fromJson(Object? j) {
    final d = _Day();
    if (j is! Map) return d;
    void readTools(Object? m, Map<ToolId, int> into) {
      if (m is! Map) return;
      for (final e in m.entries) {
        final id = e.key is String ? toolIdFromKey(e.key as String) : null;
        if (id != null && e.value is int && (e.value as int) >= 0) into[id] = e.value as int;
      }
    }

    readTools(j['tools'], d.tools);
    final total = j['total'];
    d.total = total is int && total >= 0 ? total : d.tools.values.fold(0, (a, b) => a + b);
    final bonus = j['bonus'];
    if (bonus is Map) {
      readTools(bonus['tools'], d.bonusTools);
      final bt = bonus['total'];
      d.bonusTotal = bt is int && bt >= 0 ? bt : 0;
    }
    return d;
  }

  _Day();
}
