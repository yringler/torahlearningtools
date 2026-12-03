import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/reports.dart';
import 'package:tlt_family/reports/prefs_tool_reports.dart';

import '../auth/fakes.dart';

void main() {
  var now = DateTime(2026, 12, 3, 10);

  test('ready, activity and children persist and reload', () async {
    final prefs = MemPrefs();
    final r = PrefsToolReports(prefs, now: () => now);
    await r.load();
    expect(r.supportedKeys(ToolId.byheart), isNull);
    r.recordReady(ToolId.byheart, 1, {'guestAllowed', 'libraryShown'});
    r.recordActivity(ActivityEntry(tool: ToolId.flashcards, kind: 'test', text: 'List 3 test, 11/12', at: now));
    r.recordActivity(
      ActivityEntry(tool: ToolId.flashcards, kind: 'lesson', text: 'older', at: now.subtract(const Duration(hours: 1))),
    );
    r.recordByHeartChildren(const [ReportedChild(id: 'c1', name: 'Rivka')]);
    await r.flushed;

    final again = PrefsToolReports(prefs, now: () => now);
    await again.load();
    expect(again.supportedKeys(ToolId.byheart), {'guestAllowed', 'libraryShown'});
    expect(again.recent(ToolId.flashcards).map((e) => e.text), ['List 3 test, 11/12', 'older']);
    expect(again.recent(ToolId.byheart), isEmpty);
    expect(again.byHeartChildren, const [ReportedChild(id: 'c1', name: 'Rivka')]);
  });

  test('activity is kept 7 days', () async {
    final r = PrefsToolReports(MemPrefs(), now: () => now);
    await r.load();
    r.recordActivity(ActivityEntry(tool: ToolId.byheart, kind: 'test', text: 'a', at: now));
    now = now.add(const Duration(days: 7, minutes: 1));
    expect(r.recent(ToolId.byheart), isEmpty);
    r.recordActivity(ActivityEntry(tool: ToolId.byheart, kind: 'test', text: 'b', at: now));
    expect(r.recent(ToolId.byheart).single.text, 'b');
  });

  test('at most $activityCapPerTool entries per tool', () async {
    final r = PrefsToolReports(MemPrefs(), now: () => now);
    for (var i = 0; i < 60; i++) {
      r.recordActivity(
        ActivityEntry(
          tool: ToolId.byheart,
          kind: 'lesson',
          text: '$i',
          at: now.add(Duration(seconds: i)),
        ),
      );
    }
    expect(r.recent(ToolId.byheart), hasLength(activityCapPerTool));
    expect(r.recent(ToolId.byheart).first.text, '59');
  });
}
