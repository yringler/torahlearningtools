// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B). The class name and constructor are fixed
// (§2.8; the third parameter is a step-0 decision, see "Step 0 notes" in 03-plan.md).

import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/catalog.dart';
import '../core/settings.dart';
import '../core/time.dart';

/// TimeEngine per docs/family-app/02-technical.md §4. Usage in shared_preferences key `family.v1.usage`; limits
/// from [settings].current.
class TimeEngineImpl implements TimeEngine {
  TimeEngineImpl(this.clock, this.prefs, this.settings);

  final TimeSource clock;
  final SharedPreferencesAsync prefs;
  final SettingsStore settings;

  @override
  Future<void> load() => throw UnimplementedError('TimeEngineImpl.load (step-0 stub)');

  @override
  void startCounting(ToolId tool) => throw UnimplementedError('TimeEngineImpl.startCounting (step-0 stub)');

  @override
  void stopCounting() => throw UnimplementedError('TimeEngineImpl.stopCounting (step-0 stub)');

  @override
  TimeState stateFor(ToolId tool) => throw UnimplementedError('TimeEngineImpl.stateFor (step-0 stub)');

  @override
  Stream<TimeEvent> get events => throw UnimplementedError('TimeEngineImpl.events (step-0 stub)');

  @override
  Stream<void> get ticks => throw UnimplementedError('TimeEngineImpl.ticks (step-0 stub)');

  @override
  Future<void> addBonus(ToolId tool, Duration extra) =>
      throw UnimplementedError('TimeEngineImpl.addBonus (step-0 stub)');

  @override
  DayUsage today() => throw UnimplementedError('TimeEngineImpl.today (step-0 stub)');

  @override
  List<DayUsage> lastDays(int n) => throw UnimplementedError('TimeEngineImpl.lastDays (step-0 stub)');

  @override
  void applyServerTime(DateTime serverNow) => throw UnimplementedError('TimeEngineImpl.applyServerTime (step-0 stub)');
}
