// What the shell needs besides Services: the platform pieces, each replaceable in widget tests.

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tlt_webview_bridge/tlt_webview_bridge.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/catalog.dart';
import '../parent/parent_area.dart';
import '../parent/setup_flow.dart';
import '../services.dart';
import 'tool_host.dart';
import 'tool_view.dart';

/// Which tools have loaded successfully at least once (02 §5.3), persisted.
abstract interface class EverLoadedStore {
  Future<Set<ToolId>> load();
  Future<void> add(ToolId tool);
}

/// shared_preferences key of the everLoaded list.
const String everLoadedPrefsKey = 'family.v1.everLoaded';

class PrefsEverLoadedStore implements EverLoadedStore {
  PrefsEverLoadedStore(this.prefs);

  final SharedPreferencesAsync prefs;
  final Set<ToolId> _loaded = {};

  @override
  Future<Set<ToolId>> load() async {
    try {
      final raw = await prefs.getString(everLoadedPrefsKey);
      final list = raw == null ? null : jsonDecode(raw);
      if (list is List) {
        for (final k in list) {
          final id = k is String ? toolIdFromKey(k) : null;
          if (id != null) _loaded.add(id);
        }
      }
    } catch (_) {
      // Unreadable: start empty (the tools then need the network once more).
    }
    return Set.of(_loaded);
  }

  @override
  Future<void> add(ToolId tool) async {
    if (!_loaded.add(tool)) return;
    await prefs.setString(everLoadedPrefsKey, jsonEncode([for (final t in _loaded) toolKey(t)]));
  }
}

class MemoryEverLoadedStore implements EverLoadedStore {
  MemoryEverLoadedStore([Set<ToolId>? initial]) : loaded = {...?initial};
  final Set<ToolId> loaded;

  @override
  Future<Set<ToolId>> load() async => Set.of(loaded);

  @override
  Future<void> add(ToolId tool) async => loaded.add(tool);
}

typedef SetupBuilder = Widget Function(BuildContext context, Services services, VoidCallback onDone);
typedef ParentAreaBuilder = Widget Function(
  BuildContext context,
  Services services,
  VoidCallback onExit,
  void Function(ToolId) onOpenTool,
);

/// The shell's platform pieces. [FamilyApp] uses [ShellDeps.production] unless a test passes its own.
class ShellDeps {
  const ShellDeps({
    required this.toolHost,
    required this.everLoaded,
    required this.openExternal,
    required this.keepScreenOn,
    this.setupBuilder = defaultSetup,
    this.parentAreaBuilder = defaultParentArea,
  });

  factory ShellDeps.production() => ShellDeps(
    toolHost: const WebViewToolHost(),
    everLoaded: PrefsEverLoadedStore(SharedPreferencesAsync()),
    openExternal: (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
    keepScreenOn: TltWebViewBridge.setKeepScreenOn,
  );

  final ToolHost toolHost;
  final EverLoadedStore everLoaded;

  /// Opens a link outside the app (after the parent gate).
  final Future<bool> Function(Uri uri) openExternal;

  /// Keep the screen awake while media plays in the visible tool.
  final Future<void> Function(bool on) keepScreenOn;

  final SetupBuilder setupBuilder;
  final ParentAreaBuilder parentAreaBuilder;

  static Widget defaultSetup(BuildContext context, Services services, VoidCallback onDone) =>
      SetupFlow(services: services, onDone: onDone);

  static Widget defaultParentArea(
    BuildContext context,
    Services services,
    VoidCallback onExit,
    void Function(ToolId) onOpenTool,
  ) => ParentArea(services: services, onExit: onExit, onOpenTool: onOpenTool);
}
