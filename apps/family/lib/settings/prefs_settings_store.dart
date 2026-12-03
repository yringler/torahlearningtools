// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B). The class name and constructor are fixed
// (§2.8): services.dart constructs it.

import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/change_log.dart';
import '../core/settings.dart';

/// SettingsStore on shared_preferences key `family.v1.settings`; every save appends a settings-change entry to
/// [log].
class PrefsSettingsStore implements SettingsStore {
  PrefsSettingsStore(this.prefs, this.log);

  final SharedPreferencesAsync prefs;
  final ChangeLog log;

  @override
  FamilySettings get current => throw UnimplementedError('PrefsSettingsStore.current (step-0 stub)');

  @override
  Stream<FamilySettings> get changes => throw UnimplementedError('PrefsSettingsStore.changes (step-0 stub)');

  @override
  Future<void> load() => throw UnimplementedError('PrefsSettingsStore.load (step-0 stub)');

  @override
  Future<void> save(FamilySettings next) => throw UnimplementedError('PrefsSettingsStore.save (step-0 stub)');
}
