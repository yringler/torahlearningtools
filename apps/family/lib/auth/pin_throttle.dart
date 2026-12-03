// Owner: package B. The wrong-PIN throttle of docs/family-app/04-parent-auth.md §5.2.

/// At this many wrong tries in a row a `pin_guessing` notice goes out (when an email is linked and online).
const int guessNoticeAt = 10;

/// The wait after the [wrongInARow]-th wrong try in a row: none after tries 1–4, then 30 s, 1 min, 5 min,
/// 15 min, then 1 h per try. Never a permanent lockout.
Duration? waitAfterWrong(int wrongInARow) => switch (wrongInARow) {
  <= 4 => null,
  5 => const Duration(seconds: 30),
  6 => const Duration(minutes: 1),
  7 => const Duration(minutes: 5),
  8 => const Duration(minutes: 15),
  _ => const Duration(hours: 1),
};

/// `pin.throttle` in secure storage (04 §7.1). Times are epoch ms (wall clock). `lastWrongUptimeMs` is the
/// TimeSource's monotonic time of the last wrong try; it means something only inside the run that wrote it, so
/// it is checked together with [runId].
class ThrottleState {
  const ThrottleState({
    this.wrongInARow = 0,
    this.lastWrongAt,
    this.lastWrongUptimeMs,
    this.runId,
    this.lastGuessNoticeAt,
  });

  static const ThrottleState none = ThrottleState();

  final int wrongInARow;
  final int? lastWrongAt;
  final int? lastWrongUptimeMs;
  final String? runId;
  final int? lastGuessNoticeAt;

  ThrottleState copyWith({
    int? wrongInARow,
    int? Function()? lastWrongAt,
    int? Function()? lastWrongUptimeMs,
    String? Function()? runId,
    int? Function()? lastGuessNoticeAt,
  }) => ThrottleState(
    wrongInARow: wrongInARow ?? this.wrongInARow,
    lastWrongAt: lastWrongAt != null ? lastWrongAt() : this.lastWrongAt,
    lastWrongUptimeMs: lastWrongUptimeMs != null ? lastWrongUptimeMs() : this.lastWrongUptimeMs,
    runId: runId != null ? runId() : this.runId,
    lastGuessNoticeAt: lastGuessNoticeAt != null ? lastGuessNoticeAt() : this.lastGuessNoticeAt,
  );

  Map<String, Object?> toJson() => {
    'wrongInARow': wrongInARow,
    'lastWrongAt': lastWrongAt,
    'lastWrongUptimeMs': lastWrongUptimeMs,
    'runId': runId,
    'lastGuessNoticeAt': lastGuessNoticeAt,
  };

  /// Lenient: malformed fields read as absent (the child can't reach secure storage to corrupt it).
  factory ThrottleState.fromJson(Object? j) {
    if (j is! Map) return none;
    int? i(String k) => j[k] is int ? j[k] as int : null;
    return ThrottleState(
      wrongInARow: (i('wrongInARow') ?? 0).clamp(0, 1 << 30),
      lastWrongAt: i('lastWrongAt'),
      lastWrongUptimeMs: i('lastWrongUptimeMs'),
      runId: j['runId'] is String ? j['runId'] as String : null,
      lastGuessNoticeAt: i('lastGuessNoticeAt'),
    );
  }

  /// How long until the next try is allowed, or null when it is allowed now.
  ///
  /// Elapsed time is the wall-clock time since the last wrong try; inside the same run it is also capped by the
  /// monotonic clock, so setting the clock forward doesn't shorten the wait. A wall clock before [lastWrongAt]
  /// (clock set back) must be handled by the caller first (it resets lastWrongAt to now: fail closed).
  Duration? remaining({required int nowMs, required int uptimeMs, required String currentRunId}) {
    final wait = waitAfterWrong(wrongInARow);
    final last = lastWrongAt;
    if (wait == null || last == null) return null;
    var elapsed = nowMs - last;
    final lastUp = lastWrongUptimeMs;
    if (runId == currentRunId && lastUp != null) {
      final mono = uptimeMs - lastUp;
      if (mono >= 0 && mono < elapsed) elapsed = mono;
    }
    if (elapsed < 0) elapsed = 0;
    final left = wait.inMilliseconds - elapsed;
    return left > 0 ? Duration(milliseconds: left) : null;
  }
}
