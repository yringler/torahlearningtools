// Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed (§2.8).

import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/catalog.dart';
import '../core/reports.dart';

/// At most this many activity entries per tool are kept (inside the 7 days).
const int activityCapPerTool = 50;

/// ToolReports on shared_preferences key `family.v1.reports` (core/reports.dart reportsPrefsKey):
/// `{ready: {tool: {contract, supports: [..]}}, activity: [{tool, kind, text, at}], children: [{id, name}]}`.
/// The record methods are synchronous for the shell; each one queues a write.
class PrefsToolReports implements ToolReports {
  PrefsToolReports(this.prefs, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final SharedPreferencesAsync prefs;
  final DateTime Function() _now;

  final Map<ToolId, ({int contract, Set<String> supports})> _ready = {};
  final Map<ToolId, List<ActivityEntry>> _activity = {};
  List<ReportedChild> _children = const [];
  Future<void> _tail = Future.value();

  /// The last queued write (tests await it).
  Future<void> get flushed => _tail;

  @override
  Future<void> load() async {
    final raw = await prefs.getString(reportsPrefsKey);
    if (raw == null) return;
    Object? j;
    try {
      j = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (j is! Map) return;
    final ready = j['ready'];
    if (ready is Map) {
      for (final e in ready.entries) {
        final id = e.key is String ? toolIdFromKey(e.key as String) : null;
        final v = e.value;
        if (id == null || v is! Map) continue;
        final c = v['contract'];
        final s = v['supports'];
        _ready[id] = (contract: c is int ? c : 0, supports: {if (s is List) ...s.whereType<String>()});
      }
    }
    final activity = j['activity'];
    if (activity is List) {
      for (final a in activity) {
        if (a is! Map) continue;
        final id = a['tool'] is String ? toolIdFromKey(a['tool'] as String) : null;
        final kind = a['kind'];
        final text = a['text'];
        final at = a['at'];
        if (id == null || kind is! String || text is! String || at is! int) continue;
        (_activity[id] ??= []).add(
          ActivityEntry(
            tool: id,
            kind: kind,
            text: text,
            at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toLocal(),
          ),
        );
      }
      for (final list in _activity.values) {
        list.sort((a, b) => b.at.compareTo(a.at));
      }
      _prune();
    }
    final children = j['children'];
    if (children is List) {
      _children = List.unmodifiable([
        for (final c in children)
          if (c is Map && c['id'] is String && c['name'] is String)
            ReportedChild(id: c['id'] as String, name: c['name'] as String),
      ]);
    }
  }

  void _prune() {
    final cutoff = _now().subtract(activityKeptFor);
    for (final id in _activity.keys) {
      final list = _activity[id]!..removeWhere((e) => e.at.isBefore(cutoff));
      if (list.length > activityCapPerTool) list.removeRange(activityCapPerTool, list.length);
    }
  }

  void _persist() {
    final json = jsonEncode({
      'ready': {
        for (final e in _ready.entries)
          toolKey(e.key): {
            'contract': e.value.contract,
            'supports': [...e.value.supports],
          },
      },
      'activity': [
        for (final list in _activity.values)
          for (final a in list)
            {'tool': toolKey(a.tool), 'kind': a.kind, 'text': a.text, 'at': a.at.toUtc().millisecondsSinceEpoch},
      ],
      'children': [
        for (final c in _children) {'id': c.id, 'name': c.name},
      ],
    });
    _tail = _tail.then((_) => prefs.setString(reportsPrefsKey, json)).catchError((Object _) {});
  }

  @override
  void recordReady(ToolId tool, int contract, Set<String> supports) {
    _ready[tool] = (contract: contract, supports: Set.unmodifiable(supports));
    _persist();
  }

  @override
  Set<String>? supportedKeys(ToolId tool) => _ready[tool]?.supports;

  @override
  void recordActivity(ActivityEntry e) {
    final list = _activity[e.tool] ??= [];
    var i = 0;
    while (i < list.length && list[i].at.isAfter(e.at)) {
      i++;
    }
    list.insert(i, e);
    _prune();
    _persist();
  }

  @override
  List<ActivityEntry> recent(ToolId tool) {
    final cutoff = _now().subtract(activityKeptFor);
    return List.unmodifiable((_activity[tool] ?? const <ActivityEntry>[]).where((e) => !e.at.isBefore(cutoff)));
  }

  @override
  void recordByHeartChildren(List<ReportedChild> children) {
    _children = List.unmodifiable(children);
    _persist();
  }

  @override
  List<ReportedChild> get byHeartChildren => _children;
}
