import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/parent_auth.dart';
import 'package:tlt_family/log/prefs_change_log.dart';

import '../auth/fakes.dart';

void main() {
  final t0 = DateTime(2026, 12, 3, 10);

  test('append-only, newest first, persisted and reloaded', () async {
    final prefs = MemPrefs();
    final log = PrefsChangeLog(prefs, now: () => t0);
    await log.load();
    expect(log.entries, isEmpty);
    await log.append(LogEntry(at: t0, kind: LogKind.settings, text: 'A'));
    await log.append(LogEntry(at: t0.add(const Duration(minutes: 1)), kind: LogKind.settings, text: 'B'));
    expect(log.entries.map((e) => e.text), ['B', 'A']);
    final again = PrefsChangeLog(prefs);
    await again.load();
    expect(again.entries, log.entries);
  });

  test('an older entry slots in by time', () async {
    final log = PrefsChangeLog(MemPrefs());
    await log.load();
    await log.append(LogEntry(at: t0, kind: LogKind.settings, text: 'now'));
    await log.append(LogEntry(at: t0.subtract(const Duration(hours: 1)), kind: LogKind.wrongPinStreak, text: 'old'));
    expect(log.entries.map((e) => e.text), ['now', 'old']);
  });

  test('keeps the newest 200', () async {
    final prefs = MemPrefs();
    final log = PrefsChangeLog(prefs);
    await log.load();
    for (var i = 0; i < 205; i++) {
      await log.append(
        LogEntry(
          at: t0.add(Duration(seconds: i)),
          kind: LogKind.settings,
          text: '$i',
        ),
      );
    }
    expect(log.entries, hasLength(changeLogCap));
    expect(log.entries.first.text, '204');
    expect(log.entries.last.text, '5');
    expect((jsonDecode(prefs.values[changeLogPrefsKey]! as String) as List), hasLength(200));
  });

  test('a "PIN reset by email" entry is pinned for 30 days', () async {
    var now = t0;
    final log = PrefsChangeLog(MemPrefs(), now: () => now);
    await log.load();
    await log.append(LogEntry.fromAuthEvent(PinResetByEmail(t0)));
    await log.append(LogEntry.fromAuthEvent(PinChanged(t0)));
    expect(log.pinned.map((e) => e.kind), [LogKind.pinResetByEmail]);
    now = t0.add(const Duration(days: 29, hours: 23));
    expect(log.pinned, hasLength(1));
    now = t0.add(const Duration(days: 30));
    expect(log.pinned, isEmpty);
    expect(log.entries, hasLength(2), reason: 'still in the log');
  });

  test('unreadable or malformed storage', () async {
    final prefs = MemPrefs()..values[changeLogPrefsKey] = '[{"at":"x"},{"at":1,"kind":"settings","text":"ok"}]';
    final log = PrefsChangeLog(prefs);
    await log.load();
    expect(log.entries.single.text, 'ok');
    prefs.values[changeLogPrefsKey] = 'nope';
    final log2 = PrefsChangeLog(prefs);
    await log2.load();
    expect(log2.entries, isEmpty);
  });

  test('notifies listeners', () async {
    final log = PrefsChangeLog(MemPrefs());
    var n = 0;
    log.addListener(() => n++);
    await log.append(LogEntry(at: t0, kind: LogKind.settings, text: 'x'));
    expect(n, 1);
  });
}
