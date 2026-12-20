// FROZEN in step 0 (docs/family-app/03-plan.md §2.2). Ask the integrator to change it.
//
// The settings model, stored as JSON under the shared_preferences key `family.v1.settings`
// (docs/family-app/02-technical.md §5.1):
//
// { "schema": 1, "catalogVersion": 1, "setupDone": true,
//   "profiles": { "default": {
//     "dailyTotalMinutes": null,
//     "tools": { "flashcards": { "enabled": true, "dailyMinutes": 20, "prefs": { "listsOpenUpTo": 3, "lockMix": true } } } } },
//   "newToolsNotice": [] }
//
// `prefs` holds only the Tier-1 keys of ToolInfo.settingKeys; a missing key means the default. By Heart's
// `deviceChild` is stored as the fixed child's id (a string), or null / absent for "ask".

import 'package:flutter/foundation.dart';

import 'catalog.dart';

/// shared_preferences key of the settings JSON.
const String settingsPrefsKey = 'family.v1.settings';

/// Current schema of the settings JSON.
const int settingsSchema = 1;

/// catalog.dart's catalogVersion (the field of the same name shadows it inside FamilySettings).
const int _currentCatalogVersion = catalogVersion;

/// The only profile in v1.
const String defaultProfileKey = 'default';

/// By Heart's Tier-1 settings. Defaults: null (the child picker), true, true.
@immutable
class ByHeartPrefs {
  const ByHeartPrefs({this.fixedChildId, this.guestAllowed = true, this.libraryShown = true});

  /// null: the normal child picker ("ask"). Otherwise the By Heart child id that learns on this device.
  final String? fixedChildId;
  final bool guestAllowed;
  final bool libraryShown;

  factory ByHeartPrefs.fromPrefs(Map<String, Object?> p) {
    final child = p[SettingKey.deviceChild];
    final guest = p[SettingKey.guestAllowed];
    final library = p[SettingKey.libraryShown];
    return ByHeartPrefs(
      fixedChildId: child is String && child.isNotEmpty ? child : null,
      guestAllowed: guest is bool ? guest : true,
      libraryShown: library is bool ? library : true,
    );
  }

  /// The `ToolSettings.prefs` map for these values.
  Map<String, Object?> toPrefs() => {
    SettingKey.deviceChild: fixedChildId,
    SettingKey.guestAllowed: guestAllowed,
    SettingKey.libraryShown: libraryShown,
  };

  ByHeartPrefs copyWith({ValueGetter<String?>? fixedChildId, bool? guestAllowed, bool? libraryShown}) => ByHeartPrefs(
    fixedChildId: fixedChildId != null ? fixedChildId() : this.fixedChildId,
    guestAllowed: guestAllowed ?? this.guestAllowed,
    libraryShown: libraryShown ?? this.libraryShown,
  );

  @override
  bool operator ==(Object other) =>
      other is ByHeartPrefs &&
      other.fixedChildId == fixedChildId &&
      other.guestAllowed == guestAllowed &&
      other.libraryShown == libraryShown;

  @override
  int get hashCode => Object.hash(fixedChildId, guestAllowed, libraryShown);

  @override
  String toString() =>
      'ByHeartPrefs(fixedChildId: $fixedChildId, guestAllowed: $guestAllowed, libraryShown: $libraryShown)';
}

/// Cheder Flashcards' Tier-1 settings. Defaults: null (all lists open), false.
@immutable
class FlashcardsPrefs {
  const FlashcardsPrefs({this.listsOpenUpTo, this.lockMix = false});

  /// Highest Word List number that is open; null = all open. Always >= 1 when set.
  final int? listsOpenUpTo;

  /// Hide "New mix" on list tests.
  final bool lockMix;

  factory FlashcardsPrefs.fromPrefs(Map<String, Object?> p) {
    final upTo = p[SettingKey.listsOpenUpTo];
    final lock = p[SettingKey.lockMix];
    return FlashcardsPrefs(
      listsOpenUpTo: upTo is num && upTo >= 1 && upTo.toInt() == upTo ? upTo.toInt() : null,
      lockMix: lock is bool ? lock : false,
    );
  }

  Map<String, Object?> toPrefs() => {SettingKey.listsOpenUpTo: listsOpenUpTo, SettingKey.lockMix: lockMix};

  FlashcardsPrefs copyWith({ValueGetter<int?>? listsOpenUpTo, bool? lockMix}) => FlashcardsPrefs(
    listsOpenUpTo: listsOpenUpTo != null ? listsOpenUpTo() : this.listsOpenUpTo,
    lockMix: lockMix ?? this.lockMix,
  );

  @override
  bool operator ==(Object other) =>
      other is FlashcardsPrefs && other.listsOpenUpTo == listsOpenUpTo && other.lockMix == lockMix;

  @override
  int get hashCode => Object.hash(listsOpenUpTo, lockMix);

  @override
  String toString() => 'FlashcardsPrefs(listsOpenUpTo: $listsOpenUpTo, lockMix: $lockMix)';
}

/// The audio settings of a tool with ToolInfo.nativeAudio (the shiurim and story tools). Defaults: true, true.
@immutable
class AudioPrefs {
  const AudioPrefs({this.downloads = true, this.backgroundAudio = true});

  /// Recordings may be downloaded for offline listening.
  final bool downloads;

  /// The native player keeps playing on Home, with the screen off or in the background; that time counts as the
  /// tool's time. Off: leaving the tool pauses it, as with every other tool.
  final bool backgroundAudio;

  factory AudioPrefs.fromPrefs(Map<String, Object?> p) {
    final d = p[SettingKey.downloads];
    final b = p[SettingKey.backgroundAudio];
    return AudioPrefs(downloads: d is bool ? d : true, backgroundAudio: b is bool ? b : true);
  }

  Map<String, Object?> toPrefs() => {SettingKey.downloads: downloads, SettingKey.backgroundAudio: backgroundAudio};

  AudioPrefs copyWith({bool? downloads, bool? backgroundAudio}) =>
      AudioPrefs(downloads: downloads ?? this.downloads, backgroundAudio: backgroundAudio ?? this.backgroundAudio);

  @override
  bool operator ==(Object other) =>
      other is AudioPrefs && other.downloads == downloads && other.backgroundAudio == backgroundAudio;

  @override
  int get hashCode => Object.hash(downloads, backgroundAudio);

  @override
  String toString() => 'AudioPrefs(downloads: $downloads, backgroundAudio: $backgroundAudio)';
}

/// One tool's settings in a profile.
@immutable
class ToolSettings {
  const ToolSettings({required this.enabled, this.dailyMinutes, this.prefs = const {}});

  final bool enabled;

  /// null = no per-tool limit. Always >= 1 when set.
  final int? dailyMinutes;

  /// Tier-1 values by setting key (ToolInfo.settingKeys). Missing key = default. Unmodifiable.
  final Map<String, Object?> prefs;

  /// The catalog default for [id]: on/off as the catalog says, no limit, default prefs.
  factory ToolSettings.catalogDefault(ToolId id) => ToolSettings(enabled: toolInfo(id).defaultEnabled);

  ToolSettings copyWith({bool? enabled, ValueGetter<int?>? dailyMinutes, Map<String, Object?>? prefs}) => ToolSettings(
    enabled: enabled ?? this.enabled,
    dailyMinutes: dailyMinutes != null ? dailyMinutes() : this.dailyMinutes,
    prefs: prefs != null ? Map.unmodifiable(prefs) : this.prefs,
  );

  Map<String, Object?> toJson() => {'enabled': enabled, 'dailyMinutes': dailyMinutes, 'prefs': Map.of(prefs)};

  /// Lenient: wrong types fall back to [fallback]'s values (or the defaults). Only keys of [id]'s
  /// ToolInfo.settingKeys are kept in prefs.
  factory ToolSettings.fromJson(ToolId id, Object? j) {
    final fallback = ToolSettings.catalogDefault(id);
    if (j is! Map) return fallback;
    final enabled = j['enabled'];
    final minutes = j['dailyMinutes'];
    final rawPrefs = j['prefs'];
    final keys = toolInfo(id).settingKeys;
    return ToolSettings(
      enabled: enabled is bool ? enabled : fallback.enabled,
      dailyMinutes: _positiveInt(minutes),
      prefs: Map.unmodifiable(<String, Object?>{
        if (rawPrefs is Map)
          for (final e in rawPrefs.entries)
            if (e.key is String && keys.contains(e.key)) e.key as String: e.value,
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ToolSettings &&
      other.enabled == enabled &&
      other.dailyMinutes == dailyMinutes &&
      mapEquals(other.prefs, prefs);

  @override
  int get hashCode =>
      Object.hash(enabled, dailyMinutes, Object.hashAllUnordered(prefs.entries.map((e) => (e.key, e.value))));

  @override
  String toString() => 'ToolSettings(enabled: $enabled, dailyMinutes: $dailyMinutes, prefs: $prefs)';
}

/// One child profile. v1 has only `profiles.default`.
@immutable
class ProfileSettings {
  const ProfileSettings({this.dailyTotalMinutes, required this.tools});

  /// null = no daily total. Always >= 1 when set.
  final int? dailyTotalMinutes;

  /// Every catalog tool, after FamilySettings.withCatalogUpgrade. Unmodifiable.
  final Map<ToolId, ToolSettings> tools;

  /// The settings of [id]; the catalog default when it is missing.
  ToolSettings tool(ToolId id) => tools[id] ?? ToolSettings.catalogDefault(id);

  ProfileSettings copyWith({ValueGetter<int?>? dailyTotalMinutes, Map<ToolId, ToolSettings>? tools}) => ProfileSettings(
    dailyTotalMinutes: dailyTotalMinutes != null ? dailyTotalMinutes() : this.dailyTotalMinutes,
    tools: tools != null ? Map.unmodifiable(tools) : this.tools,
  );

  ProfileSettings withTool(ToolId id, ToolSettings t) => copyWith(tools: {...tools, id: t});

  Map<String, Object?> toJson() => {
    'dailyTotalMinutes': dailyTotalMinutes,
    'tools': {
      for (final id in ToolId.values)
        if (tools[id] != null) toolKey(id): tools[id]!.toJson(),
    },
  };

  /// Unknown tool keys (from a newer app) are dropped.
  factory ProfileSettings.fromJson(Object? j) {
    if (j is! Map) return const ProfileSettings(tools: {});
    final rawTools = j['tools'];
    final tools = <ToolId, ToolSettings>{};
    if (rawTools is Map) {
      for (final e in rawTools.entries) {
        final id = e.key is String ? toolIdFromKey(e.key as String) : null;
        if (id != null) tools[id] = ToolSettings.fromJson(id, e.value);
      }
    }
    return ProfileSettings(dailyTotalMinutes: _positiveInt(j['dailyTotalMinutes']), tools: Map.unmodifiable(tools));
  }

  @override
  bool operator ==(Object other) =>
      other is ProfileSettings && other.dailyTotalMinutes == dailyTotalMinutes && mapEquals(other.tools, tools);

  @override
  int get hashCode =>
      Object.hash(dailyTotalMinutes, Object.hashAllUnordered(tools.entries.map((e) => (e.key, e.value))));

  @override
  String toString() => 'ProfileSettings(dailyTotalMinutes: $dailyTotalMinutes, tools: $tools)';
}

/// The app's mode, stored as `FamilySettings.mode` (docs/family-app/05-open-mode.md §0, §6).
///
/// - [unchosen]: a fresh install, before the first-launch choice (Screen A).
/// - [open]: the default after the choice. Every catalog tool is usable; no limits, no PIN, no time counting.
/// - [child]: parental controls on. Stored tool choices and limits apply; the PIN guards the parent area.
///
/// JSON value: the enum name.
enum FamilyMode { unchosen, open, child }

/// Everything the parent sets. Immutable; SettingsStore.save replaces it as a whole.
@immutable
class FamilySettings {
  const FamilySettings({
    this.schema = settingsSchema,
    this.catalogVersion = 0,
    this.setupDone = false,
    this.mode = FamilyMode.unchosen,
    this.setupPromptDismissed = false,
    required this.profile,
    this.newToolsNotice = const [],
  });

  final int schema;

  /// The catalogVersion these settings were last upgraded to (0 = never).
  final int catalogVersion;
  final bool setupDone;

  /// The app's mode. See [FamilyMode]. Never changed by a tool-settings edit.
  final FamilyMode mode;

  /// The Home card "Using this with children?" was closed once. It is never shown again on its own.
  final bool setupPromptDismissed;

  /// Stored under profiles.default.
  final ProfileSettings profile;

  /// Tools that arrived (switched off) with an app update after setup; the parent area shows them once and
  /// clears the list.
  final List<ToolId> newToolsNotice;

  /// A fresh install: every catalog tool at its catalog default, no limits, setup not done.
  factory FamilySettings.initial() => FamilySettings(
    catalogVersion: _currentCatalogVersion,
    profile: ProfileSettings(
      tools: Map.unmodifiable({for (final t in catalog) t.id: ToolSettings.catalogDefault(t.id)}),
    ),
  );

  /// Adds every catalog tool missing from [profile]. How the new tool is stored depends on [mode]:
  /// - [FamilyMode.child] with [setupDone]: switched off and added to [newToolsNotice] (the parent sees it once).
  /// - [FamilyMode.open]: switched on, no notice (open mode has no parental blocks).
  /// - [FamilyMode.unchosen]: its catalog default, no notice (the same as a fresh device's child setup).
  /// Also sets [catalogVersion] to the current one. Returns `this` when nothing changes.
  FamilySettings withCatalogUpgrade() {
    final missing = [
      for (final t in catalog)
        if (!profile.tools.containsKey(t.id)) t.id,
    ];
    if (missing.isEmpty && catalogVersion == _currentCatalogVersion) return this;
    final childMode = mode == FamilyMode.child && setupDone;
    final openMode = mode == FamilyMode.open;
    final tools = {...profile.tools};
    for (final id in missing) {
      tools[id] = childMode
          ? const ToolSettings(enabled: false)
          : openMode
          ? const ToolSettings(enabled: true)
          : ToolSettings.catalogDefault(id);
    }
    return copyWith(
      catalogVersion: _currentCatalogVersion,
      profile: profile.copyWith(tools: tools),
      newToolsNotice: childMode ? [...newToolsNotice, ...missing.where((id) => !newToolsNotice.contains(id))] : null,
    );
  }

  ByHeartPrefs get byHeart => ByHeartPrefs.fromPrefs(profile.tool(ToolId.byheart).prefs);
  FlashcardsPrefs get flashcards => FlashcardsPrefs.fromPrefs(profile.tool(ToolId.flashcards).prefs);

  /// The audio settings of [id] (meaningful for tools with ToolInfo.nativeAudio).
  AudioPrefs audio(ToolId id) => AudioPrefs.fromPrefs(profile.tool(id).prefs);

  /// Shorthands for the default profile.
  ToolSettings tool(ToolId id) => profile.tool(id);
  bool isEnabled(ToolId id) => profile.tool(id).enabled;

  /// Whether [id] may be used now: every catalog tool in [FamilyMode.open], otherwise the stored choice
  /// ([isEnabled]). Use this for "is this tool allowed?". [enabledTools] keeps its child-mode meaning.
  bool effectiveEnabled(ToolId id) => mode == FamilyMode.open || isEnabled(id);
  List<ToolId> get enabledTools => [
    for (final t in catalog)
      if (isEnabled(t.id)) t.id,
  ];

  FamilySettings copyWith({
    int? catalogVersion,
    bool? setupDone,
    FamilyMode? mode,
    bool? setupPromptDismissed,
    ProfileSettings? profile,
    List<ToolId>? newToolsNotice,
  }) => FamilySettings(
    schema: schema,
    catalogVersion: catalogVersion ?? this.catalogVersion,
    setupDone: setupDone ?? this.setupDone,
    mode: mode ?? this.mode,
    setupPromptDismissed: setupPromptDismissed ?? this.setupPromptDismissed,
    profile: profile ?? this.profile,
    newToolsNotice: newToolsNotice != null ? List.unmodifiable(newToolsNotice) : this.newToolsNotice,
  );

  /// Replaces one tool's settings in the default profile.
  FamilySettings withTool(ToolId id, ToolSettings t) => copyWith(profile: profile.withTool(id, t));

  Map<String, Object?> toJson() => {
    'schema': schema,
    'catalogVersion': catalogVersion,
    'setupDone': setupDone,
    'mode': mode.name,
    'setupPromptDismissed': setupPromptDismissed,
    'profiles': {defaultProfileKey: profile.toJson()},
    'newToolsNotice': [for (final id in newToolsNotice) toolKey(id)],
  };

  /// Lenient: wrong or missing fields fall back to defaults, unknown tools are dropped. Does NOT add missing
  /// catalog tools: call [withCatalogUpgrade] after loading.
  ///
  /// A missing or unknown `mode` migrates: `setupDone` true → [FamilyMode.child] (every existing install, which
  /// had a PIN and setup done), otherwise [FamilyMode.unchosen].
  factory FamilySettings.fromJson(Map<String, Object?> j) {
    final schema = j['schema'];
    final version = j['catalogVersion'];
    final setupDone = j['setupDone'];
    final profiles = j['profiles'];
    final notice = j['newToolsNotice'];
    final done = setupDone is bool && setupDone;
    return FamilySettings(
      schema: schema is int ? schema : settingsSchema,
      catalogVersion: version is int ? version : 0,
      setupDone: done,
      mode: _modeFromJson(j['mode'], setupDone: done),
      setupPromptDismissed: j['setupPromptDismissed'] == true,
      profile: ProfileSettings.fromJson(profiles is Map ? profiles[defaultProfileKey] : null),
      newToolsNotice: List.unmodifiable(<ToolId>{
        if (notice is List)
          for (final k in notice)
            if (k is String && toolIdFromKey(k) != null) toolIdFromKey(k)!,
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FamilySettings &&
      other.schema == schema &&
      other.catalogVersion == catalogVersion &&
      other.setupDone == setupDone &&
      other.mode == mode &&
      other.setupPromptDismissed == setupPromptDismissed &&
      other.profile == profile &&
      listEquals(other.newToolsNotice, newToolsNotice);

  @override
  int get hashCode => Object.hash(
    schema,
    catalogVersion,
    setupDone,
    mode,
    setupPromptDismissed,
    profile,
    Object.hashAll(newToolsNotice),
  );

  @override
  String toString() =>
      'FamilySettings(schema: $schema, catalogVersion: $catalogVersion, setupDone: $setupDone, mode: $mode, '
      'setupPromptDismissed: $setupPromptDismissed, profile: $profile, newToolsNotice: $newToolsNotice)';
}

/// The settings store. Implemented by PrefsSettingsStore (package B).
abstract interface class SettingsStore {
  /// The loaded settings (FamilySettings.initial() before [load]).
  FamilySettings get current;

  /// Emits each saved value.
  Stream<FamilySettings> get changes;

  /// Reads `family.v1.settings` (initial when absent or unreadable) and applies withCatalogUpgrade.
  Future<void> load();

  /// Persists [next], emits it on [changes], and appends a settings-change entry to the ChangeLog.
  Future<void> save(FamilySettings next);
}

/// The stored mode, or the migration for installs from before modes ([FamilySettings.fromJson]).
FamilyMode _modeFromJson(Object? v, {required bool setupDone}) {
  for (final m in FamilyMode.values) {
    if (v == m.name) return m;
  }
  return setupDone ? FamilyMode.child : FamilyMode.unchosen;
}

int? _positiveInt(Object? v) => v is num && v >= 1 && v.toInt() == v ? v.toInt() : null;
