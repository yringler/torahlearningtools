// FROZEN in step 0 (docs/family-app/03-plan.md §2.5). Ask the integrator to change it.
// The local parent log of docs/family-app/04-parent-auth.md §7.3: append-only, newest 200, no UI deletes entries.

import 'package:flutter/foundation.dart';

import 'catalog.dart';
import 'parent_auth.dart';

/// shared_preferences key of the log JSON (a list of LogEntry.toJson, newest first).
const String changeLogPrefsKey = 'family.v1.log';

/// The log keeps this many entries.
const int changeLogCap = 200;

/// A pinned entry stays on the parent area's front page this long.
const Duration pinnedFor = Duration(days: 30);

/// LogEntry.kind values.
abstract final class LogKind {
  static const pinSet = 'pin_set';
  static const pinChanged = 'pin_changed';
  static const pinResetByEmail = 'pin_reset_email';
  static const emailLinked = 'email_linked';
  static const emailRemoved = 'email_removed';
  static const recoverySwitched = 'recovery_switched';
  static const wrongPinStreak = 'wrong_pin_streak';

  /// Written by PrefsSettingsStore.save.
  static const settings = 'settings';

  /// "Parent: add 15 minutes" (written by the shell after ParentGate and TimeEngine.addBonus).
  static const timeAdded = 'time_added';

  /// Parental controls switched on (setup finished). Text: "Parental controls turned on".
  static const parentalOn = 'parental_on';

  /// Parental controls switched off (behind the PIN). Text: "Parental controls turned off".
  static const parentalOff = 'parental_off';
}

@immutable
class LogEntry {
  const LogEntry({required this.at, required this.kind, required this.text, this.pinned30Days = false});

  final DateTime at;

  /// A LogKind value.
  final String kind;

  /// What the parent reads, e.g. "PIN changed".
  final String text;

  /// Shown on the parent area's front page for 30 days after [at] ("PIN reset by email").
  final bool pinned30Days;

  /// The log line for a ParentAuth event.
  factory LogEntry.fromAuthEvent(ParentAuthEvent e) => switch (e) {
    PinSet() => LogEntry(at: e.at, kind: LogKind.pinSet, text: 'PIN set'),
    PinChanged() => LogEntry(at: e.at, kind: LogKind.pinChanged, text: 'PIN changed'),
    PinResetByEmail() => LogEntry(
      at: e.at,
      kind: LogKind.pinResetByEmail,
      text: 'PIN reset by email',
      pinned30Days: true,
    ),
    EmailLinked(:final masked) => LogEntry(at: e.at, kind: LogKind.emailLinked, text: 'Parent email linked: $masked'),
    EmailRemoved(:final pendingServerDelete) => LogEntry(
      at: e.at,
      kind: LogKind.emailRemoved,
      text: pendingServerDelete
          ? 'Parent email removed (it will be removed from our server next time you are online)'
          : 'Parent email removed',
    ),
    RecoverySwitched(:final allowed) => LogEntry(
      at: e.at,
      kind: LogKind.recoverySwitched,
      text: allowed ? 'PIN reset by email turned on' : 'PIN reset by email turned off',
    ),
    WrongPinStreak(:final wrongInARow) => LogEntry(
      at: e.at,
      kind: LogKind.wrongPinStreak,
      text: 'Wrong PIN entered $wrongInARow times in a row',
    ),
  };

  /// The log line for "Parent: add N minutes" on [tool].
  factory LogEntry.timeAdded(DateTime at, ToolId tool, Duration extra) => LogEntry(
    at: at,
    kind: LogKind.timeAdded,
    text: 'Added ${extra.inMinutes} minutes today for ${toolInfo(tool).name}',
  );

  /// Whether this entry is on the front page at [now].
  bool isPinnedAt(DateTime now) => pinned30Days && now.difference(at) < pinnedFor;

  Map<String, Object?> toJson() => {
    'at': at.toUtc().millisecondsSinceEpoch,
    'kind': kind,
    'text': text,
    if (pinned30Days) 'pinned30Days': true,
  };

  /// null for a malformed entry.
  static LogEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = j['at'];
    final kind = j['kind'];
    final text = j['text'];
    if (at is! int || kind is! String || text is! String) return null;
    return LogEntry(
      at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toLocal(),
      kind: kind,
      text: text,
      pinned30Days: j['pinned30Days'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LogEntry &&
      other.at.isAtSameMomentAs(at) &&
      other.kind == kind &&
      other.text == text &&
      other.pinned30Days == pinned30Days;

  @override
  int get hashCode => Object.hash(at.millisecondsSinceEpoch, kind, text, pinned30Days);

  @override
  String toString() => 'LogEntry($at, $kind, $text${pinned30Days ? ', pinned' : ''})';
}

/// Implemented by PrefsChangeLog (package B).
abstract interface class ChangeLog {
  Future<void> load();

  /// Append-only, keeps the newest 200.
  Future<void> append(LogEntry e);

  /// Newest first.
  List<LogEntry> get entries;

  /// "PIN reset by email" within 30 days.
  List<LogEntry> get pinned;
}
