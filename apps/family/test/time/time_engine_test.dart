import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/time/time_engine_impl.dart';

import '../auth/fakes.dart';

class _Settings implements SettingsStore {
  // Child mode: limits and counting are in force (open mode is tested separately).
  @override
  FamilySettings current = FamilySettings.initial().copyWith(mode: FamilyMode.child);

  @override
  Stream<FamilySettings> get changes => const Stream.empty();

  @override
  Future<void> load() async {}

  @override
  Future<void> save(FamilySettings next) async => current = next;

  void limits({int? flashcards, int? byheart, int? total}) {
    var s = current;
    s = s.withTool(ToolId.flashcards, s.tool(ToolId.flashcards).copyWith(dailyMinutes: () => flashcards));
    s = s.withTool(ToolId.byheart, s.tool(ToolId.byheart).copyWith(dailyMinutes: () => byheart));
    current = s.copyWith(profile: s.profile.copyWith(dailyTotalMinutes: () => total));
  }
}

class _Rig {
  _Rig(this.async, DateTime start) : clock = FakeTimeSource(start, elapsed: () => async.elapsed) {
    engine = TimeEngineImpl(clock, prefs, settings);
    engine.load();
    async.flushMicrotasks();
    engine.events.listen(events.add);
    engine.ticks.listen((_) => ticks++);
  }

  final FakeAsync async;
  final FakeTimeSource clock;
  final prefs = MemPrefs();
  final settings = _Settings();
  late TimeEngineImpl engine;
  final events = <TimeEvent>[];
  int ticks = 0;

  void elapse(Duration d) => async.elapse(d);

  int todayFor(ToolId t) => engine.today().seconds[t] ?? 0;

  /// A new engine on the same prefs (an app kill and relaunch).
  TimeEngineImpl reload() {
    async.flushMicrotasks();
    final e = TimeEngineImpl(clock, prefs, settings);
    e.load();
    async.flushMicrotasks();
    return e;
  }
}

void _run(DateTime start, void Function(_Rig r) body) {
  fakeAsync((async) => body(_Rig(async, start)));
}

final _morning = DateTime(2026, 12, 3, 10);

void main() {
  test('counts only between start and stop', () {
    _run(_morning, (r) {
      r.elapse(const Duration(seconds: 5));
      expect(r.engine.today().totalSeconds, 0);
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 10));
      expect(r.todayFor(ToolId.flashcards), 10);
      expect(r.ticks, 10);
      r.engine.stopCounting();
      r.elapse(const Duration(minutes: 1));
      expect(r.todayFor(ToolId.flashcards), 10);
      expect(r.engine.today().totalSeconds, 10);
      expect(r.ticks, 10);
    });
  });

  test('a partial second is kept and added on stop', () {
    _run(_morning, (r) {
      r.engine.startCounting(ToolId.byheart);
      r.elapse(const Duration(milliseconds: 2500));
      expect(r.todayFor(ToolId.byheart), 2);
      r.elapse(const Duration(milliseconds: 600));
      r.engine.stopCounting();
      expect(r.todayFor(ToolId.byheart), 3);
    });
  });

  test('switching tools counts each one', () {
    _run(_morning, (r) {
      r.engine.startCounting(ToolId.byheart);
      r.elapse(const Duration(seconds: 4));
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 6));
      r.engine.stopCounting();
      expect(r.todayFor(ToolId.byheart), 4);
      expect(r.todayFor(ToolId.flashcards), 6);
      expect(r.engine.today().totalSeconds, 10);
    });
  });

  test('a 30 s gap (suspended isolate, missed ticks) counts as 2 s', () {
    _run(_morning, (r) {
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 3));
      // The isolate was suspended: both clocks moved 30 s and no timer fired.
      r.clock.mono += const Duration(seconds: 30);
      r.clock.wall = r.clock.wall.add(const Duration(seconds: 30));
      r.elapse(const Duration(seconds: 1));
      expect(r.todayFor(ToolId.flashcards), 3 + 2);
      r.elapse(const Duration(seconds: 1));
      expect(r.todayFor(ToolId.flashcards), 6);
    });
  });

  test('a jump on stop is capped too', () {
    _run(_morning, (r) {
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(milliseconds: 500));
      r.clock.mono += const Duration(minutes: 5);
      r.engine.stopCounting();
      expect(r.todayFor(ToolId.flashcards), 2);
    });
  });

  test('backgrounding: stopped while in the background, nothing counted', () {
    _run(_morning, (r) {
      r.engine.startCounting(ToolId.kidsstories);
      r.elapse(const Duration(seconds: 20));
      r.engine.stopCounting(); // lifecycle paused
      r.elapse(const Duration(hours: 1));
      r.engine.startCounting(ToolId.kidsstories); // resumed
      r.elapse(const Duration(seconds: 5));
      r.engine.stopCounting();
      expect(r.todayFor(ToolId.kidsstories), 25);
    });
  });

  test('a session across 04:00 is split between two days', () {
    _run(DateTime(2026, 12, 3, 3, 59, 50), (r) {
      expect(r.engine.today().day, '2026-12-02');
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 25));
      r.engine.stopCounting();
      final days = r.engine.lastDays(2);
      expect(days.map((d) => d.day), ['2026-12-03', '2026-12-02']);
      // Each tick goes to the day at its end: the tick at 04:00:00 already counts for the new day.
      expect(days[0].seconds[ToolId.flashcards], 16);
      expect(days[1].seconds[ToolId.flashcards], 9);
    });
  });

  test('midnight is not a new day; 04:00 is', () {
    _run(DateTime(2026, 12, 3, 23, 59), (r) {
      expect(r.engine.today().day, '2026-12-03');
      r.elapse(const Duration(hours: 2));
      expect(r.engine.today().day, '2026-12-03');
      r.elapse(const Duration(hours: 2, minutes: 1));
      expect(r.engine.today().day, '2026-12-04');
    });
  });

  test('clock set back gives the same day', () {
    _run(_morning, (r) {
      r.settings.limits(flashcards: 1);
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 60));
      r.engine.stopCounting();
      expect(r.engine.stateFor(ToolId.flashcards).exhausted, isTrue);
      r.clock.wall = r.clock.wall.subtract(const Duration(days: 1));
      expect(r.engine.today().day, '2026-12-03');
      expect(r.engine.stateFor(ToolId.flashcards).exhausted, isTrue);
      r.engine.startCounting(ToolId.byheart);
      r.elapse(const Duration(seconds: 5));
      r.engine.stopCounting();
      expect(r.todayFor(ToolId.byheart), 5);
      // Also after a relaunch.
      final e = r.reload();
      expect(e.today().day, '2026-12-03');
      expect(e.stateFor(ToolId.flashcards).exhausted, isTrue);
    });
  });

  test('clock forward then back spends the future day', () {
    _run(_morning, (r) {
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 5));
      r.engine.stopCounting();
      r.clock.wall = r.clock.wall.add(const Duration(days: 1));
      expect(r.engine.today().day, '2026-12-04');
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 7));
      r.engine.stopCounting();
      r.clock.wall = r.clock.wall.subtract(const Duration(days: 1));
      expect(r.engine.today().day, '2026-12-04');
      expect(r.todayFor(ToolId.flashcards), 7);
    });
  });

  test('server offset: a clock a day behind uses the server day, and is remembered offline', () {
    _run(DateTime(2026, 12, 2, 10), (r) {
      r.engine.applyServerTime(DateTime(2026, 12, 3, 10));
      expect(r.engine.today().day, '2026-12-03');
      final e = r.reload(); // offline relaunch: the last offset is reused
      expect(e.today().day, '2026-12-03');
      expect(e.serverOffsetMs, const Duration(days: 1).inMilliseconds);
    });
  });

  test('server offset under 10 min is ignored', () {
    _run(_morning, (r) {
      r.engine.applyServerTime(_morning.add(const Duration(minutes: 9)));
      expect(r.engine.serverOffsetMs, 0);
      r.engine.applyServerTime(_morning.add(const Duration(minutes: 11)));
      expect(r.engine.serverOffsetMs, greaterThan(const Duration(minutes: 10).inMilliseconds));
      r.engine.applyServerTime(_morning);
      expect(r.engine.serverOffsetMs, 0);
    });
  });

  test('server time repairs a clock that was set forward by mistake', () {
    _run(_morning, (r) {
      r.clock.wall = r.clock.wall.add(const Duration(days: 2));
      expect(r.engine.today().day, '2026-12-05');
      r.clock.wall = r.clock.wall.subtract(const Duration(days: 2)); // the parent fixes the clock
      expect(r.engine.today().day, '2026-12-05');
      r.engine.applyServerTime(_morning);
      expect(r.engine.today().day, '2026-12-03');
    });
  });

  test('secondsLeft is the minimum of the tool and total limits', () {
    _run(_morning, (r) {
      expect(r.engine.stateFor(ToolId.flashcards), TimeState.unlimited);
      r.settings.limits(flashcards: 10);
      expect(r.engine.stateFor(ToolId.flashcards).secondsLeft, 600);
      expect(r.engine.stateFor(ToolId.byheart), TimeState.unlimited);
      r.settings.limits(flashcards: 10, total: 5);
      expect(r.engine.stateFor(ToolId.flashcards).secondsLeft, 300);
      expect(r.engine.stateFor(ToolId.byheart).secondsLeft, 300);
      r.engine.startCounting(ToolId.byheart);
      r.elapse(const Duration(minutes: 2));
      r.engine.stopCounting();
      expect(r.engine.stateFor(ToolId.flashcards).secondsLeft, 180);
      r.settings.limits(flashcards: 2, total: 5);
      expect(r.engine.stateFor(ToolId.flashcards).secondsLeft, 120);
    });
  });

  test('the total limit stops every tool', () {
    _run(_morning, (r) {
      r.settings.limits(total: 1);
      r.engine.startCounting(ToolId.bedtimestories);
      r.elapse(const Duration(minutes: 1));
      r.engine.stopCounting();
      for (final t in ToolId.values) {
        expect(r.engine.stateFor(t), const TimeState(secondsLeft: 0, warning: false, exhausted: true));
      }
    });
  });

  test('warning at 120 s and expiry at 0, each emitted once', () {
    _run(_morning, (r) {
      r.settings.limits(flashcards: 3);
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 59));
      expect(r.events, isEmpty);
      expect(r.engine.stateFor(ToolId.flashcards).warning, isFalse);
      r.elapse(const Duration(seconds: 1));
      expect(r.events.single, isA<TimeWarning>().having((e) => e.tool, 'tool', ToolId.flashcards));
      expect(r.engine.stateFor(ToolId.flashcards), const TimeState(secondsLeft: 120, warning: true, exhausted: false));
      r.elapse(const Duration(seconds: 119));
      expect(r.events, hasLength(1));
      r.elapse(const Duration(seconds: 1));
      expect(r.events.last, isA<TimeExpired>());
      expect(r.engine.stateFor(ToolId.flashcards), const TimeState(secondsLeft: 0, warning: false, exhausted: true));
      r.elapse(const Duration(seconds: 30)); // the busy grace: still counting, no more events
      expect(r.events, hasLength(2));
      r.engine.stopCounting();
    });
  });

  test('no warning when counting starts inside the last 2 minutes; expiry still comes', () {
    _run(_morning, (r) {
      r.settings.limits(flashcards: 1);
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 60));
      expect(r.events.map((e) => e.runtimeType), [TimeExpired]);
      r.engine.stopCounting();
    });
  });

  test('bonus: 15 minutes on the exhausted limit, today only', () {
    _run(_morning, (r) {
      r.settings.limits(flashcards: 1);
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 70)); // 10 s past the limit (busy grace)
      expect(r.engine.stateFor(ToolId.flashcards).exhausted, isTrue);
      r.engine.addBonus(ToolId.flashcards, addTimeBonus);
      r.async.flushMicrotasks();
      expect(r.engine.stateFor(ToolId.flashcards).secondsLeft, 900);
      r.elapse(const Duration(seconds: 780));
      expect(r.events.whereType<TimeWarning>(), hasLength(1), reason: 'warning again before the bonus runs out');
      r.elapse(const Duration(seconds: 120));
      expect(r.events.whereType<TimeExpired>(), hasLength(2));
      r.engine.stopCounting();
      // Tomorrow the bonus is gone.
      r.elapse(const Duration(days: 1));
      expect(r.engine.stateFor(ToolId.flashcards).secondsLeft, 60);
    });
  });

  test('bonus goes to both limits when both are exhausted, and only to the exhausted one otherwise', () {
    _run(_morning, (r) {
      r.settings.limits(flashcards: 1, total: 1);
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 60));
      r.engine.stopCounting();
      r.engine.addBonus(ToolId.flashcards, addTimeBonus);
      expect(r.engine.stateFor(ToolId.flashcards).secondsLeft, 900);
      expect(r.engine.stateFor(ToolId.byheart).secondsLeft, 900, reason: 'the total got the bonus too');

      r.settings.limits(flashcards: 1, byheart: 30, total: 60);
      r.engine.addBonus(ToolId.flashcards, addTimeBonus); // only the tool limit binds
      expect(r.engine.stateFor(ToolId.flashcards).secondsLeft, 1800);
      expect(r.engine.stateFor(ToolId.byheart).secondsLeft, 1800);
    });
  });

  test('persistence: every 10 ticks and on stop; a relaunch reads it back', () {
    _run(_morning, (r) {
      r.engine.startCounting(ToolId.flashcards);
      r.elapse(const Duration(seconds: 9));
      r.async.flushMicrotasks();
      expect(r.prefs.values[usagePrefsKey], isNull);
      r.elapse(const Duration(seconds: 1));
      r.async.flushMicrotasks();
      expect(r.reload().today().seconds[ToolId.flashcards], 10);
      r.elapse(const Duration(seconds: 3));
      r.engine.stopCounting();
      final e = r.reload();
      expect(e.today().seconds[ToolId.flashcards], 13);
      final j = jsonDecode(r.prefs.values[usagePrefsKey]! as String) as Map<String, Object?>;
      expect(j.keys, containsAll(['maxWallSeen', 'serverOffsetMs', 'days']));
      expect((j['days']! as Map)['2026-12-03'], {
        'tools': {'flashcards': 13},
        'total': 13,
        'bonus': {'tools': <String, Object?>{}, 'total': 0},
      });
    });
  });

  test('pruning keeps 14 days; lastDays fills empty days', () {
    _run(_morning, (r) {
      r.prefs.values[usagePrefsKey] = jsonEncode({
        'maxWallSeen': _morning.millisecondsSinceEpoch,
        'serverOffsetMs': 0,
        'days': {
          '2026-11-01': {
            'tools': {'byheart': 100},
            'total': 100,
          },
          '2026-11-20': {
            'tools': {'byheart': 50},
            'total': 50,
          },
          '2026-11-30': {
            'tools': {'byheart': 30, 'flashcards': 10},
            'total': 40,
          },
          'junk': 1,
        },
      });
      final e = r.reload();
      final week = e.lastDays(7);
      expect(week, hasLength(7));
      expect(week.first.day, '2026-12-03');
      expect(week.last.day, '2026-11-27');
      expect(week.firstWhere((d) => d.day == '2026-11-30').totalSeconds, 40);
      expect(week.where((d) => d.day != '2026-11-30').every((d) => d.totalSeconds == 0), isTrue);
      e.startCounting(ToolId.byheart);
      r.elapse(const Duration(seconds: 1));
      e.stopCounting();
      r.async.flushMicrotasks();
      final days = (jsonDecode(r.prefs.values[usagePrefsKey]! as String) as Map)['days'] as Map;
      expect(days.keys.toSet(), {'2026-11-20', '2026-11-30', '2026-12-03'});
    });
  });

  test('unreadable usage JSON starts empty', () {
    _run(_morning, (r) {
      r.prefs.values[usagePrefsKey] = '{not json';
      expect(r.reload().today().totalSeconds, 0);
    });
  });

  test('ticks stream fires once per counted second', () {
    _run(_morning, (r) {
      final got = <void>[];
      final sub = r.engine.ticks.listen(got.add);
      r.engine.startCounting(ToolId.byheart);
      r.elapse(const Duration(seconds: 3));
      r.engine.stopCounting();
      unawaited(sub.cancel());
      expect(got, hasLength(3));
    });
  });
}
