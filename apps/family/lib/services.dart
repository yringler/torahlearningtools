// FROZEN in step 0 (docs/family-app/03-plan.md §2.8): the complete wiring. No package edits this file; if the
// wiring has to change, the integrator changes it.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:tlt_webview_bridge/tlt_webview_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio/audio_controller.dart';
import 'audio/download_store.dart';
import 'audio/just_audio_player.dart';
import 'auth/http_family_api.dart';
import 'auth/local_parent_auth.dart';
import 'auth/offline_family_api.dart';
import 'config.dart';
import 'core/change_log.dart';
import 'core/parent_auth.dart';
import 'core/reports.dart';
import 'core/settings.dart';
import 'core/time.dart';
import 'log/prefs_change_log.dart';
import 'parent/parent_session_impl.dart';
import 'parent/pin_pad_gate.dart';
import 'reports/prefs_tool_reports.dart';
import 'settings/prefs_settings_store.dart';
import 'time/server_clock.dart';
import 'time/system_time_source.dart';
import 'time/time_engine_impl.dart';

/// Everything the UI needs, built once at launch. Widget tests build one with fakes through the constructor.
@immutable
class Services {
  const Services({
    required this.settings,
    required this.time,
    required this.auth,
    required this.session,
    required this.gate,
    required this.log,
    required this.reports,
    required this.timeSource,
    required this.serverClock,
    this.audio,
  });

  final SettingsStore settings;
  final TimeEngine time;
  final ParentAuth auth;
  final ParentSession session;
  final ParentGate gate;
  final ChangeLog log;
  final ToolReports reports;
  final TimeSource timeSource;

  /// The shell calls serverClock.serverNow() on launch and resume and passes a non-null result to
  /// time.applyServerTime.
  final ServerClock serverClock;

  /// Native audio and downloads for the tools with ToolInfo.nativeAudio (02-technical.md §3.6). null when the
  /// platform player could not start (and in tests that don't need it): those tools then play in the page.
  final AudioController? audio;

  /// Secure storage options: iOS Keychain `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (never synced or
  /// restored to another device; docs/family-app/04-parent-auth.md §7.1). Android: the plugin defaults.
  static const FlutterSecureStorage secureStorage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  static Future<Services> production() async {
    // Order matters: the fresh-install wipe happens inside LocalParentAuth.open() before anything reads secure
    // storage.
    final prefs = SharedPreferencesAsync();
    const secure = secureStorage;
    final client = http.Client();
    final timeSource = SystemTimeSource();
    final FamilyApi api = emailFeaturesEnabled
        ? HttpFamilyApi(client, Uri.parse(familyApiBase))
        : const OfflineFamilyApi();
    final auth = await LocalParentAuth.open(
      secure: secure,
      prefs: prefs,
      api: api,
      emailFeaturesEnabled: emailFeaturesEnabled,
      clock: timeSource,
    );

    final log = PrefsChangeLog(prefs);
    await log.load();
    // PIN and email events go to the local parent log (04 §7.3). Lives as long as the app.
    auth.events.listen((e) => log.append(LogEntry.fromAuthEvent(e)));

    final settings = PrefsSettingsStore(prefs, log);
    await settings.load();

    final time = TimeEngineImpl(timeSource, prefs, settings);
    await time.load();

    final reports = PrefsToolReports(prefs);
    await reports.load();

    final session = ParentSessionImpl();
    final gate = PinPadGate(auth, session);

    AudioController? audio;
    try {
      final downloads = FileDownloadStore(
        Directory('${(await getApplicationSupportDirectory()).path}/downloads'),
        client: client,
        excludeFromBackup: TltWebViewBridge.excludeFromBackup,
      );
      await downloads.load();
      audio = AudioController(player: await JustAudioPlayer.create(), downloads: downloads, settings: settings);
    } catch (e) {
      debugPrint('Native audio unavailable: $e');
    }

    return Services(
      settings: settings,
      time: time,
      auth: auth,
      session: session,
      gate: gate,
      log: log,
      reports: reports,
      timeSource: timeSource,
      serverClock: ServerClock(client),
      audio: audio,
    );
  }
}
