// FROZEN in step 0 (docs/family-app/03-plan.md §2.3). Ask the integrator to change it.
// Behaviour: docs/family-app/02-technical.md §4.

import 'package:flutter/foundation.dart';

import 'catalog.dart';

/// Seconds left at which the 2-minute warning starts.
const int warningSeconds = 120;

/// What "Parent: add 15 minutes" adds, today only.
const Duration addTimeBonus = Duration(minutes: 15);

/// The day starts at 04:00 local time: dayKey = localDate(wall − 4 h).
const Duration dayStartOffset = Duration(hours: 4);

/// shared_preferences key of the usage JSON.
const String usagePrefsKey = 'family.v1.usage';

/// Injected clocks. SystemTimeSource uses DateTime.now() and a Stopwatch.
abstract interface class TimeSource {
  /// Device wall-clock time (may be changed by the user).
  DateTime wallNow();

  /// Monotonic time since an arbitrary origin; never jumps with wall-clock changes.
  Duration monotonic();
}

/// The time left for one tool now.
@immutable
class TimeState {
  const TimeState({required this.secondsLeft, required this.warning, required this.exhausted});

  /// No limit applies.
  static const TimeState unlimited = TimeState(secondsLeft: null, warning: false, exhausted: false);

  /// null = unlimited. Never negative.
  final int? secondsLeft;

  /// 0 < secondsLeft <= warningSeconds.
  final bool warning;

  /// secondsLeft == 0.
  final bool exhausted;

  @override
  bool operator ==(Object other) =>
      other is TimeState &&
      other.secondsLeft == secondsLeft &&
      other.warning == warning &&
      other.exhausted == exhausted;

  @override
  int get hashCode => Object.hash(secondsLeft, warning, exhausted);

  @override
  String toString() => 'TimeState(secondsLeft: $secondsLeft, warning: $warning, exhausted: $exhausted)';
}

/// Emitted once per crossing, while counting [tool].
sealed class TimeEvent {
  const TimeEvent(this.tool);
  final ToolId tool;
}

/// secondsLeft reached warningSeconds.
final class TimeWarning extends TimeEvent {
  const TimeWarning(super.tool);
}

/// secondsLeft reached 0.
final class TimeExpired extends TimeEvent {
  const TimeExpired(super.tool);
}

/// Usage of one day ("yyyy-mm-dd", the day key after the 04:00 shift).
@immutable
class DayUsage {
  const DayUsage({required this.day, required this.seconds, required this.totalSeconds});

  final String day;

  /// Counted seconds per tool (tools with no usage may be missing).
  final Map<ToolId, int> seconds;
  final int totalSeconds;

  @override
  bool operator ==(Object other) =>
      other is DayUsage && other.day == day && mapEquals(other.seconds, seconds) && other.totalSeconds == totalSeconds;

  @override
  int get hashCode =>
      Object.hash(day, totalSeconds, Object.hashAllUnordered(seconds.entries.map((e) => (e.key, e.value))));

  @override
  String toString() => 'DayUsage($day, total: $totalSeconds, $seconds)';
}

/// Counts foreground seconds of the visible tool and answers "how much is left". Implemented by TimeEngineImpl
/// (package B); the limits come from the SettingsStore it is given.
abstract interface class TimeEngine {
  /// Reads `family.v1.usage`.
  Future<void> load();

  /// Start counting [tool]: call when the tool is visible AND the app is resumed. Stops any other count.
  void startCounting(ToolId tool);

  /// Stop counting and persist.
  void stopCounting();

  TimeState stateFor(ToolId tool);

  /// TimeWarning / TimeExpired for the tool being counted.
  Stream<TimeEvent> get events;

  /// Once per counted second (for labels).
  Stream<void> get ticks;

  /// Adds [extra] to whichever limit is exhausted (both, if both are), today only. Persists.
  Future<void> addBonus(ToolId tool, Duration extra);

  DayUsage today();

  /// The last [n] days, newest first, today included; days without usage have zero totals.
  List<DayUsage> lastDays(int n);

  /// The server's time (from the Date header). Used for the day calculation when the offset is over 10 min.
  void applyServerTime(DateTime serverNow);
}
