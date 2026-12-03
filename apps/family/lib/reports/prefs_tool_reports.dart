// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed
// (§2.8).

import 'package:shared_preferences/shared_preferences.dart';

import '../core/catalog.dart';
import '../core/reports.dart';

/// ToolReports on shared_preferences key `family.v1.reports` (core/reports.dart reportsPrefsKey).
class PrefsToolReports implements ToolReports {
  PrefsToolReports(this.prefs);

  final SharedPreferencesAsync prefs;

  @override
  Future<void> load() => throw UnimplementedError('PrefsToolReports.load (step-0 stub)');

  @override
  void recordReady(ToolId tool, int contract, Set<String> supports) =>
      throw UnimplementedError('PrefsToolReports.recordReady (step-0 stub)');

  @override
  Set<String>? supportedKeys(ToolId tool) => throw UnimplementedError('PrefsToolReports.supportedKeys (step-0 stub)');

  @override
  void recordActivity(ActivityEntry e) => throw UnimplementedError('PrefsToolReports.recordActivity (step-0 stub)');

  @override
  List<ActivityEntry> recent(ToolId tool) => throw UnimplementedError('PrefsToolReports.recent (step-0 stub)');

  @override
  void recordByHeartChildren(List<ReportedChild> children) =>
      throw UnimplementedError('PrefsToolReports.recordByHeartChildren (step-0 stub)');

  @override
  List<ReportedChild> get byHeartChildren => throw UnimplementedError('PrefsToolReports.byHeartChildren (step-0 stub)');
}
