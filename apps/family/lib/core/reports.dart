// FROZEN in step 0 (docs/family-app/03-plan.md §2.6). Ask the integrator to change it.
// What tools told the shell; display only (docs/family-app/02-technical.md §3.3).

import 'package:flutter/foundation.dart';

import 'catalog.dart';

/// shared_preferences key of the reports JSON.
const String reportsPrefsKey = 'family.v1.reports';

/// Activity entries are kept this long.
const Duration activityKeptFor = Duration(days: 7);

@immutable
class ActivityEntry {
  const ActivityEntry({required this.tool, required this.kind, required this.text, required this.at});

  final ToolId tool;

  /// "lesson" | "test" | "waiting" (contract ToShell activity kind).
  final String kind;
  final String text;
  final DateTime at;

  @override
  bool operator ==(Object other) =>
      other is ActivityEntry &&
      other.tool == tool &&
      other.kind == kind &&
      other.text == text &&
      other.at.isAtSameMomentAs(at);

  @override
  int get hashCode => Object.hash(tool, kind, text, at.millisecondsSinceEpoch);

  @override
  String toString() => 'ActivityEntry($tool, $kind, $text, $at)';
}

/// A By Heart child, as the page reported it (for the fixed-child picker).
@immutable
class ReportedChild {
  const ReportedChild({required this.id, required this.name});

  final String id;
  final String name;

  @override
  bool operator ==(Object other) => other is ReportedChild && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'ReportedChild($id, $name)';
}

/// Implemented by PrefsToolReports (package B).
abstract interface class ToolReports {
  Future<void> load();

  /// From a `ready` message.
  void recordReady(ToolId tool, int contract, Set<String> supports);

  /// null = never said ready.
  Set<String>? supportedKeys(ToolId tool);

  /// Keeps 7 days.
  void recordActivity(ActivityEntry e);

  /// Newest first.
  List<ActivityEntry> recent(ToolId tool);

  /// From a By Heart `children` message (replaces the list).
  void recordByHeartChildren(List<ReportedChild> children);
  List<ReportedChild> get byHeartChildren;
}
