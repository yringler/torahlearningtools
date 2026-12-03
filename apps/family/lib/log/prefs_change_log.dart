// Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed (§2.8).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/change_log.dart';

/// ChangeLog on shared_preferences key `family.v1.log` (core/change_log.dart changeLogPrefsKey): a JSON list of
/// LogEntry.toJson, newest first, at most [changeLogCap] entries. Append-only: nothing here removes an entry
/// except the cap.
class PrefsChangeLog extends ChangeNotifier implements ChangeLog {
  PrefsChangeLog(this.prefs, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SharedPreferencesAsync prefs;
  final DateTime Function() _now;

  List<LogEntry> _entries = const [];
  Future<void> _tail = Future.value();

  @override
  Future<void> load() async {
    final raw = await prefs.getString(changeLogPrefsKey);
    final loaded = <LogEntry>[];
    if (raw != null) {
      try {
        final j = jsonDecode(raw);
        if (j is List) {
          for (final e in j) {
            final entry = LogEntry.fromJson(e);
            if (entry != null) loaded.add(entry);
          }
        }
      } on FormatException {
        // Unreadable: start a new log.
      }
    }
    loaded.sort((a, b) => b.at.compareTo(a.at));
    // Entries appended before load() finished stay in front.
    _entries = List.unmodifiable([..._entries, ...loaded].take(changeLogCap));
    notifyListeners();
  }

  @override
  Future<void> append(LogEntry e) {
    // Newest first by time; an entry with an older time (e.g. a streak dated at its last wrong try) slots in.
    final list = [..._entries];
    var i = 0;
    while (i < list.length && list[i].at.isAfter(e.at)) {
      i++;
    }
    list.insert(i, e);
    _entries = List.unmodifiable(list.take(changeLogCap));
    notifyListeners();
    final snapshot = _entries;
    // Writes in order, each with the state at its append.
    final write = _tail.then(
      (_) => prefs.setString(changeLogPrefsKey, jsonEncode([for (final x in snapshot) x.toJson()])),
    );
    _tail = write.catchError((Object _) {});
    return write;
  }

  @override
  List<LogEntry> get entries => _entries;

  @override
  List<LogEntry> get pinned {
    final now = _now();
    return [
      for (final e in _entries)
        if (e.isPinnedAt(now)) e,
    ];
  }
}
