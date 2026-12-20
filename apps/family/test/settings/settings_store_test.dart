import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/log/prefs_change_log.dart';
import 'package:tlt_family/settings/prefs_settings_store.dart';

import '../auth/fakes.dart';

void main() {
  late MemPrefs prefs;
  late PrefsChangeLog log;
  late PrefsSettingsStore store;

  setUp(() async {
    prefs = MemPrefs();
    log = PrefsChangeLog(prefs);
    await log.load();
    store = PrefsSettingsStore(prefs, log, now: () => DateTime(2026, 12, 3, 10));
  });

  test('a fresh install loads the initial settings and writes them', () async {
    await store.load();
    expect(store.current, FamilySettings.initial());
    expect(prefs.values[settingsPrefsKey], isNotNull);
    expect(log.entries, isEmpty);
  });

  test('save persists, emits, and logs each visible change', () async {
    await store.load();
    final emitted = <FamilySettings>[];
    store.changes.listen(emitted.add);
    var s = store.current;
    s = s.withTool(ToolId.flashcards, s.tool(ToolId.flashcards).copyWith(enabled: false, dailyMinutes: () => 20));
    s = s.withTool(
      ToolId.byheart,
      s.tool(ToolId.byheart).copyWith(prefs: const ByHeartPrefs(fixedChildId: 'c1', guestAllowed: false).toPrefs()),
    );
    s = s.copyWith(setupDone: true, profile: s.profile.copyWith(dailyTotalMinutes: () => 60));
    await store.save(s);
    await Future<void>.delayed(Duration.zero);
    expect(emitted.single, s);
    expect(log.entries.map((e) => e.text).toSet(), {
      'Setup finished',
      'Cheder Flashcards turned off',
      'Cheder Flashcards: daily limit 20 minutes',
      'By Heart: this device is for one child',
      'By Heart: guest mode hidden',
      'Daily total: 60 minutes',
    });
    expect(log.entries.every((e) => e.kind == LogKind.settings), isTrue);

    final reloaded = PrefsSettingsStore(prefs, log);
    await reloaded.load();
    expect(reloaded.current, s);
  });

  test('a save with no visible change logs nothing', () async {
    await store.load();
    await store.save(store.current.copyWith(newToolsNotice: const []));
    expect(log.entries, isEmpty);
  });

  test('flashcards lines', () async {
    await store.load();
    final s = store.current;
    await store.save(
      s.withTool(
        ToolId.flashcards,
        s.tool(ToolId.flashcards).copyWith(prefs: const FlashcardsPrefs(listsOpenUpTo: 3, lockMix: true).toPrefs()),
      ),
    );
    expect(log.entries.map((e) => e.text).toSet(), {
      'Cheder Flashcards: lists open up to List 3',
      'Cheder Flashcards: “New mix” locked',
    });
  });

  test('load applies the catalog upgrade: a tool missing after setup arrives off with a notice', () async {
    final old = FamilySettings.initial().copyWith(setupDone: true, mode: FamilyMode.child);
    final json = old.toJson();
    ((json['profiles']! as Map)['default'] as Map)['tools'] = {
      for (final e in (((json['profiles']! as Map)['default'] as Map)['tools'] as Map).entries)
        if (e.key != 'storylibrary' && e.key != 'bedtimestories') e.key: e.value,
    };
    json['catalogVersion'] = 0;
    prefs.values[settingsPrefsKey] = jsonEncode(json);
    await store.load();
    expect(store.current.isEnabled(ToolId.bedtimestories), isFalse);
    expect(store.current.newToolsNotice, [ToolId.bedtimestories, ToolId.storylibrary]);
    expect(store.current.catalogVersion, catalogVersion);
    expect(jsonDecode(prefs.values[settingsPrefsKey]! as String)['catalogVersion'], catalogVersion);
  });

  test('unreadable JSON falls back to the defaults', () async {
    prefs.values[settingsPrefsKey] = '{oops';
    await store.load();
    expect(store.current, FamilySettings.initial());
  });
}
