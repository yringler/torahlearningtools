// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed
// (§2.8).

import 'package:shared_preferences/shared_preferences.dart';

import '../core/change_log.dart';

/// ChangeLog on shared_preferences key `family.v1.log` (core/change_log.dart changeLogPrefsKey).
class PrefsChangeLog implements ChangeLog {
  PrefsChangeLog(this.prefs);

  final SharedPreferencesAsync prefs;

  @override
  Future<void> load() => throw UnimplementedError('PrefsChangeLog.load (step-0 stub)');

  @override
  Future<void> append(LogEntry e) => throw UnimplementedError('PrefsChangeLog.append (step-0 stub)');

  @override
  List<LogEntry> get entries => throw UnimplementedError('PrefsChangeLog.entries (step-0 stub)');

  @override
  List<LogEntry> get pinned => throw UnimplementedError('PrefsChangeLog.pinned (step-0 stub)');
}
