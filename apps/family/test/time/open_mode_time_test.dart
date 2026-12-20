// Open mode (docs/family-app/05-open-mode.md §2.5): no counting, no usage written, no limits in force.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/time/time_engine_impl.dart';

import '../auth/fakes.dart';

class _Settings implements SettingsStore {
  _Settings(this.current);

  @override
  FamilySettings current;

  @override
  Stream<FamilySettings> get changes => const Stream.empty();

  @override
  Future<void> load() async {}

  @override
  Future<void> save(FamilySettings next) async => current = next;
}

FamilySettings _withLimit(FamilyMode mode) {
  final s = FamilySettings.initial().copyWith(mode: mode);
  return s.withTool(ToolId.flashcards, s.tool(ToolId.flashcards).copyWith(dailyMinutes: () => 1));
}

void main() {
  final morning = DateTime(2026, 12, 3, 10);

  test('open mode: startCounting writes no usage and nothing is persisted', () {
    fakeAsync((async) {
      final prefs = MemPrefs();
      final clock = FakeTimeSource(morning, elapsed: () => async.elapsed);
      final engine = TimeEngineImpl(clock, prefs, _Settings(_withLimit(FamilyMode.open)));
      engine.load();
      async.flushMicrotasks();

      engine.startCounting(ToolId.flashcards);
      async.elapse(const Duration(minutes: 5));
      engine.stopCounting();
      async.flushMicrotasks();

      expect(engine.today().totalSeconds, 0);
      expect(engine.today().seconds, isEmpty);
      expect(prefs.values.containsKey(usagePrefsKey), isFalse);
    });
  });

  test('open mode: no limit is in force, even with a daily limit stored', () {
    fakeAsync((async) {
      final clock = FakeTimeSource(morning, elapsed: () => async.elapsed);
      final engine = TimeEngineImpl(clock, MemPrefs(), _Settings(_withLimit(FamilyMode.open)));
      engine.load();
      async.flushMicrotasks();
      expect(engine.stateFor(ToolId.flashcards), TimeState.unlimited);
    });
  });

  test('child mode: the same stored limit counts and is enforced', () {
    fakeAsync((async) {
      final clock = FakeTimeSource(morning, elapsed: () => async.elapsed);
      final engine = TimeEngineImpl(clock, MemPrefs(), _Settings(_withLimit(FamilyMode.child)));
      engine.load();
      async.flushMicrotasks();

      engine.startCounting(ToolId.flashcards);
      async.elapse(const Duration(seconds: 10));
      expect(engine.today().seconds[ToolId.flashcards], 10);
      expect(engine.stateFor(ToolId.flashcards).secondsLeft, 50);
      engine.stopCounting();
    });
  });
}
