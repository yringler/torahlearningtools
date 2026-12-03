// A widget-test harness for the parent screens: real B implementations on in-memory storage, with fakes for the
// TimeEngine, the FamilyApi and the server clock.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tlt_family/auth/local_parent_auth.dart';
import 'package:tlt_family/auth/pin_hash.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/log/prefs_change_log.dart';
import 'package:tlt_family/parent/parent_session_impl.dart';
import 'package:tlt_family/parent/pin_pad_gate.dart';
import 'package:tlt_family/reports/prefs_tool_reports.dart';
import 'package:tlt_family/services.dart';
import 'package:tlt_family/settings/prefs_settings_store.dart';
import 'package:tlt_family/time/server_clock.dart';

import '../auth/fakes.dart';

class FakeTimeEngine implements TimeEngine {
  final Map<ToolId, int> seconds = {};
  final List<(ToolId, Duration)> bonuses = [];

  @override
  Future<void> load() async {}
  @override
  void startCounting(ToolId tool) {}
  @override
  void stopCounting() {}
  @override
  TimeState stateFor(ToolId tool) => TimeState.unlimited;
  @override
  Stream<TimeEvent> get events => const Stream.empty();
  @override
  Stream<void> get ticks => const Stream.empty();
  @override
  Future<void> addBonus(ToolId tool, Duration extra) async => bonuses.add((tool, extra));
  @override
  DayUsage today() =>
      DayUsage(day: '2026-12-03', seconds: Map.of(seconds), totalSeconds: seconds.values.fold(0, (a, b) => a + b));
  @override
  List<DayUsage> lastDays(int n) => [
    today(),
    for (var i = 1; i < n; i++) const DayUsage(day: '2026-12-02', seconds: {}, totalSeconds: 0),
  ];
  @override
  void applyServerTime(DateTime serverNow) {}
}

class Harness {
  Harness._();

  final prefs = MemPrefs();
  final secure = MemSecure();
  final api = FakeFamilyApi();
  final clock = FakeTimeSource(DateTime(2026, 12, 3, 10));
  final time = FakeTimeEngine();
  bool online = true;
  late LocalParentAuth auth;
  late Services services;

  static const pin = '2580';

  static Future<Harness> create({bool email = true, bool withPin = false, bool linked = false}) async {
    final h = Harness._();
    h.auth = await LocalParentAuth.open(
      secure: h.secure,
      prefs: h.prefs,
      api: h.api,
      emailFeaturesEnabled: email,
      clock: h.clock,
      hasher: PinHasher.inline,
      iterations: 1,
      platform: 'android',
    );
    final log = PrefsChangeLog(h.prefs, now: () => h.clock.wallNow());
    await log.load();
    h.auth.events.listen((e) => log.append(LogEntry.fromAuthEvent(e)));
    final settings = PrefsSettingsStore(h.prefs, log, now: () => h.clock.wallNow());
    await settings.load();
    final reports = PrefsToolReports(h.prefs);
    await reports.load();
    final session = ParentSessionImpl();
    h.services = Services(
      settings: settings,
      time: h.time,
      auth: h.auth,
      session: session,
      gate: PinPadGate(h.auth, session),
      log: log,
      reports: reports,
      timeSource: h.clock,
      serverClock: ServerClock(
        MockClient((_) async {
          if (!h.online) throw const SocketException('offline');
          return http.Response('', 200, headers: {'date': 'Thu, 03 Dec 2026 10:00:00 GMT'});
        }),
      ),
    );
    if (withPin) await h.auth.setInitialPin(pin);
    if (linked) {
      await h.auth.startEmailVerification('parent@example.com');
      await h.auth.confirmEmailCode('123456');
    }
    return h;
  }
}

/// Wraps [child] in an app.
Widget app(Widget child) => MaterialApp(home: child);

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.byKey(ValueKey('pin-key-$d')));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// A screen with one button that runs the gate and keeps its result.
class GateLauncher extends StatefulWidget {
  const GateLauncher({super.key, required this.services});
  final Services services;

  @override
  State<GateLauncher> createState() => GateLauncherState();
}

class GateLauncherState extends State<GateLauncher> {
  bool? result;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('result: $result'),
          ElevatedButton(
            onPressed: () async {
              final ok = await widget.services.gate.unlock(context, reason: 'Add 15 minutes');
              setState(() => result = ok);
            },
            child: const Text('open gate'),
          ),
        ],
      ),
    ),
  );
}

/// Scrolls [finder] into view, then taps it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}
