// The shell with native audio (docs/family-app/02-technical.md §3.6): background listening and its time, the
// Downloads screen, and offline.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tlt_family/audio/audio_controller.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/contract.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/shell/app.dart';

import '../audio/audio_fakes.dart';
import 'fakes.dart';

const _tool = ToolId.shiurim;

class _Setup {
  _Setup({bool background = true, ToolId tool = _tool}) {
    var s = settingsWith({tool, ToolId.flashcards}, minutes: {tool: 30});
    s = s.withTool(tool, s.tool(tool).copyWith(prefs: AudioPrefs(backgroundAudio: background).toPrefs()));
    h = Harness(settings: s);
    h.audio = AudioController(player: player, downloads: downloads, settings: h.settings);
    h.time.states[tool] = FakeTimeEngine.left(20 * 60);
  }

  late final Harness h;
  final player = FakeNativePlayer();
  final downloads = MemoryDownloadStore();
}

Future<_Setup> _open(WidgetTester tester, {bool background = true}) async {
  final x = _Setup(background: background);
  await tester.pumpWidget(FamilyApp(services: x.h.services, deps: x.h.deps));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('tile-shiurim')));
  await tester.pumpAndSettle();
  return x;
}

AudioLoad _load(String id) {
  final t = track(id);
  return AudioLoad(session: 'p1', track: t, url: t.sources.first, start: 0, rate: 1, autoplay: true);
}

Future<void> _home(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('toolbar-home')));
  await tester.pumpAndSettle();
}

Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  testWidgets('the page gets the downloads when it attaches; audio messages reach the player', (tester) async {
    final x = await _open(tester);
    final page = x.h.host.last;
    expect(page.sentTypes, contains('audio.downloads'));
    page.listener.onMessage(_load('1'));
    await tester.pump();
    expect(x.player.calls, ['open:https://chassidus.torahlearningtools.com/a/1.mp3']);
    expect(page.sentTypes, contains('audio.player'));
    await _end(tester);
  });

  testWidgets('a tool without native audio gets no audio messages and no Downloads button', (tester) async {
    final x = _Setup();
    await tester.pumpWidget(FamilyApp(services: x.h.services, deps: x.h.deps));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
    await tester.pumpAndSettle();
    expect(x.h.host.last.sentTypes, isNot(contains('audio.downloads')));
    expect(find.byKey(const ValueKey('toolbar-downloads')), findsNothing);
    x.h.host.last.listener.onMessage(_load('1'));
    await tester.pump();
    expect(x.player.calls, isEmpty);
    await _end(tester);
  });

  testWidgets('with background audio, listening on Home keeps counting the tool', (tester) async {
    final x = await _open(tester);
    x.h.host.last.listener.onMessage(_load('1'));
    await tester.pump();
    await _home(tester);
    expect(x.player.calls.last, isNot('pause'));
    expect(x.h.time.counting, _tool);

    // Paused from the lock screen: the count stops.
    await x.player.pause();
    await tester.pump();
    expect(x.h.time.counting, isNull);

    // In the background, playing again counts again.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await x.player.play();
    await tester.pump();
    expect(x.h.time.counting, _tool);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await _end(tester);
  });

  testWidgets('time running out while listening on Home pauses the player', (tester) async {
    final x = await _open(tester);
    x.h.host.last.listener.onMessage(_load('1'));
    await tester.pump();
    await _home(tester);
    x.h.time.states[_tool] = FakeTimeEngine.left(0);
    x.h.time.emit(const TimeExpired(_tool));
    await tester.pumpAndSettle();
    expect(x.player.calls.last, 'pause');
    expect(x.h.time.counting, isNull);
    await _end(tester);
  });

  testWidgets('without background audio, leaving the tool pauses the player', (tester) async {
    final x = await _open(tester, background: false);
    x.h.host.last.listener.onMessage(_load('1'));
    await tester.pump();
    await _home(tester);
    expect(x.player.calls.last, 'pause');
    expect(x.h.time.counting, isNull);
    await _end(tester);
  });

  testWidgets('opening another tool stops the audio', (tester) async {
    final x = await _open(tester);
    x.h.host.last.listener.onMessage(_load('1'));
    await tester.pump();
    await _home(tester);
    await tester.tap(find.byKey(const ValueKey('tile-flashcards')));
    await tester.pumpAndSettle();
    expect(x.player.calls.last, 'stop');
    await _end(tester);
  });

  testWidgets('the Downloads screen lists downloads, plays one and counts as the tool', (tester) async {
    final x = await _open(tester);
    x.downloads.addDone(_tool, track('7'));
    await tester.tap(find.byKey(const ValueKey('toolbar-downloads')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('downloads-screen')), findsOneWidget);
    expect(find.text('Class 7'), findsWidgets);
    expect(x.h.time.counting, _tool);

    await tester.tap(find.byKey(const ValueKey('download-play-7')));
    await tester.pumpAndSettle();
    expect(x.player.item?.local, isTrue);

    await tester.tap(find.byKey(const ValueKey('downloads-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('downloads-screen')), findsNothing);
    await _end(tester);
  });

  testWidgets('offline with downloads: the offline screen offers them first', (tester) async {
    final x = await _open(tester);
    x.downloads.addDone(_tool, track('7'));
    x.h.host.last.listener.onMainFrameError();
    await tester.pumpAndSettle();
    expect(find.text('Your downloaded recordings still play.'), findsOneWidget);
    await tester.tap(find.text('Downloads'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('downloads-screen')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('downloads-close')));
    await tester.pumpAndSettle();
    expect(find.text('Your downloaded recordings still play.'), findsOneWidget);
    await _end(tester);
  });

  testWidgets('a time\'s-up screen answers a page that keeps loading audio with idle, and plays nothing', (
    tester,
  ) async {
    final x = await _open(tester);
    x.h.time.states[_tool] = FakeTimeEngine.left(0);
    x.h.time.emit(const TimeExpired(_tool));
    await tester.pumpAndSettle();
    x.h.host.last.listener.onMessage(_load('1'));
    await tester.pump();
    expect(x.player.calls, isEmpty);
    final answer = x.h.host.last.sent.lastWhere((m) => m['type'] == 'audio.player');
    expect(answer, containsPair('session', 'p1'));
    expect(answer, containsPair('state', 'idle'));
    expect(find.byKey(const ValueKey('toolbar-downloads')), findsNothing);
    await _end(tester);
  });

  testWidgets('the lock screen cannot play past time\'s up', (tester) async {
    final x = await _open(tester);
    x.h.host.last.listener.onMessage(_load('1'));
    await tester.pump();
    x.h.time.states[_tool] = FakeTimeEngine.left(0);
    x.h.time.emit(const TimeExpired(_tool));
    await tester.pumpAndSettle();
    expect(x.player.calls.last, 'pause');
    // Play from the lock screen goes straight to the player; the shell pauses it again.
    await x.player.play();
    await tester.pump();
    expect(x.player.calls.last, 'pause');
    expect(x.player.snapshot.active, isFalse);
    expect(x.h.time.counting, isNull);
    await _end(tester);
  });

  testWidgets('without background audio, the lock screen cannot play on Home', (tester) async {
    final x = await _open(tester, background: false);
    x.h.host.last.listener.onMessage(_load('1'));
    await tester.pump();
    await _home(tester);
    await x.player.play();
    await tester.pump();
    expect(x.player.calls.last, 'pause');
    expect(x.player.snapshot.active, isFalse);
    await _end(tester);
  });

  group('a story tool (native audio, a page that may not have the adapter yet)', () {
    const story = ToolId.kidsstories;

    Future<_Setup> openStory(WidgetTester tester, {bool background = true}) async {
      final x = _Setup(background: background, tool: story);
      await tester.pumpWidget(FamilyApp(services: x.h.services, deps: x.h.deps));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tile-kidsstories')));
      await tester.pumpAndSettle();
      return x;
    }

    testWidgets('the page gets the native audio, and its own media is paused when hidden', (tester) async {
      final x = await openStory(tester);
      expect(x.h.host.last.sentTypes, contains('audio.downloads'));
      x.h.host.last.listener.onMessage(_load('1'));
      await tester.pump();
      expect(x.player.calls, ['open:https://chassidus.torahlearningtools.com/a/1.mp3']);
      final pauses = x.h.host.last.pauses;
      await _home(tester);
      // The page's WebView media is paused on every hide; the native player keeps going (background audio on).
      expect(x.h.host.last.pauses, greaterThan(pauses));
      expect(x.player.calls.last, isNot('pause'));
      expect(x.h.time.counting, story);
      await _end(tester);
    });

    testWidgets('without background audio the native player is paused too, and counting stops', (tester) async {
      final x = await openStory(tester, background: false);
      x.h.host.last.listener.onMessage(_load('1'));
      await tester.pump();
      await _home(tester);
      expect(x.player.calls.last, 'pause');
      expect(x.h.time.counting, isNull);
      await _end(tester);
    });

    testWidgets('time running out on Home pauses the native player', (tester) async {
      final x = await openStory(tester);
      x.h.host.last.listener.onMessage(_load('1'));
      await tester.pump();
      await _home(tester);
      x.h.time.states[story] = FakeTimeEngine.left(0);
      x.h.time.emit(const TimeExpired(story));
      await tester.pumpAndSettle();
      expect(x.player.calls.last, 'pause');
      expect(x.h.time.counting, isNull);
      await _end(tester);
    });
  });
}
