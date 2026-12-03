// Owner: package B (docs/family-app/03-plan.md §4.B). The class name and constructor are fixed (§2.8):
// services.dart constructs it.

import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/catalog.dart';
import '../core/change_log.dart';
import '../core/settings.dart';

/// SettingsStore on shared_preferences key `family.v1.settings`; every save appends one `settings` entry per
/// parent-visible change to [log] (a save that changes nothing visible, such as clearing newToolsNotice, logs
/// nothing).
class PrefsSettingsStore implements SettingsStore {
  PrefsSettingsStore(this.prefs, this.log, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SharedPreferencesAsync prefs;
  final ChangeLog log;
  final DateTime Function() _now;

  FamilySettings _current = FamilySettings.initial();
  final StreamController<FamilySettings> _changes = StreamController.broadcast();

  @override
  FamilySettings get current => _current;

  @override
  Stream<FamilySettings> get changes => _changes.stream;

  @override
  Future<void> load() async {
    FamilySettings loaded = FamilySettings.initial();
    final raw = await prefs.getString(settingsPrefsKey);
    if (raw != null) {
      try {
        final j = jsonDecode(raw);
        if (j is Map<String, Object?>) loaded = FamilySettings.fromJson(j);
      } on FormatException {
        // Unreadable: start from the defaults (setup runs again).
      }
    }
    final upgraded = loaded.withCatalogUpgrade();
    _current = upgraded;
    if (raw == null || !identical(upgraded, loaded)) {
      await prefs.setString(settingsPrefsKey, jsonEncode(upgraded.toJson()));
    }
  }

  @override
  Future<void> save(FamilySettings next) async {
    final prev = _current;
    _current = next;
    await prefs.setString(settingsPrefsKey, jsonEncode(next.toJson()));
    if (!_changes.isClosed) _changes.add(next);
    final at = _now();
    for (final text in describeSettingsChange(prev, next)) {
      await log.append(LogEntry(at: at, kind: LogKind.settings, text: text));
    }
  }
}

/// The log lines for going from [a] to [b], in catalog order.
List<String> describeSettingsChange(FamilySettings a, FamilySettings b) {
  final out = <String>[];
  if (!a.setupDone && b.setupDone) out.add('Setup finished');
  for (final t in catalog) {
    final x = a.tool(t.id);
    final y = b.tool(t.id);
    if (x.enabled != y.enabled) out.add('${t.name} turned ${y.enabled ? 'on' : 'off'}');
    if (x.dailyMinutes != y.dailyMinutes) {
      out.add(
        y.dailyMinutes == null ? '${t.name}: no daily limit' : '${t.name}: daily limit ${y.dailyMinutes} minutes',
      );
    }
    if (t.id == ToolId.byheart) {
      final p = ByHeartPrefs.fromPrefs(x.prefs);
      final q = ByHeartPrefs.fromPrefs(y.prefs);
      if (p.fixedChildId != q.fixedChildId) {
        out.add(q.fixedChildId == null ? 'By Heart: ask who’s learning' : 'By Heart: this device is for one child');
      }
      if (p.guestAllowed != q.guestAllowed) out.add('By Heart: guest mode ${q.guestAllowed ? 'allowed' : 'hidden'}');
      if (p.libraryShown != q.libraryShown) out.add('By Heart: library ${q.libraryShown ? 'shown' : 'hidden'}');
    } else if (t.id == ToolId.flashcards) {
      final p = FlashcardsPrefs.fromPrefs(x.prefs);
      final q = FlashcardsPrefs.fromPrefs(y.prefs);
      if (p.listsOpenUpTo != q.listsOpenUpTo) {
        out.add(
          q.listsOpenUpTo == null ? '${t.name}: all lists open' : '${t.name}: lists open up to List ${q.listsOpenUpTo}',
        );
      }
      if (p.lockMix != q.lockMix) out.add('${t.name}: “New mix” ${q.lockMix ? 'locked' : 'allowed'}');
    }
  }
  final ta = a.profile.dailyTotalMinutes;
  final tb = b.profile.dailyTotalMinutes;
  if (ta != tb) out.add(tb == null ? 'No daily total' : 'Daily total: $tb minutes');
  return out;
}
