import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/audio/audio_controller.dart';
import 'package:tlt_family/audio/native_player.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/contract.dart';
import 'package:tlt_family/core/settings.dart';

import '../shell/fakes.dart';
import 'audio_fakes.dart';

const _tool = ToolId.shiurim;

class _Page {
  final List<Map<String, Object?>> got = [];
  Future<void> send(Map<String, Object?> m) async => got.add(m);
  List<Map<String, Object?>> of(String type) => [
    for (final m in got)
      if (m['type'] == type) m,
  ];
  Map<String, Object?> get lastPlayer => of('audio.player').last;
}

AudioLoad _load(String session, String id, {String host = 'chassidus.torahlearningtools.com', bool autoplay = true}) {
  final t = track(id, host: host);
  return AudioLoad(session: session, track: t, url: t.sources.first, start: 30, rate: 1.5, autoplay: autoplay);
}

void main() {
  late FakeNativePlayer player;
  late MemoryDownloadStore downloads;
  late FakeSettingsStore settings;
  late AudioController audio;
  late _Page page;

  setUp(() {
    player = FakeNativePlayer();
    downloads = MemoryDownloadStore();
    settings = FakeSettingsStore(settingsWith({ToolId.shiurim, ToolId.shiurimexplore}));
    audio = AudioController(player: player, downloads: downloads, settings: settings);
    page = _Page();
    audio.attach(_tool, page.send);
  });

  test('attach sends the downloads at once', () {
    expect(page.got.single, {'type': 'audio.downloads', 'items': <Object?>[]});
  });

  test('a page of a tool without native audio is never attached', () async {
    final other = _Page();
    audio.attach(ToolId.flashcards, other.send);
    expect(other.got, isEmpty);
    await audio.handle(ToolId.flashcards, _load('p1', '1'));
    expect(player.calls, isEmpty);
  });

  test('audio.load streams an allowed URL and reports the state to its session', () async {
    await audio.handle(_tool, _load('p1', '5411'));
    expect(player.calls, ['open:https://chassidus.torahlearningtools.com/a/5411.mp3']);
    expect(player.openedAt, 30);
    expect(audio.owner?.session, 'p1');
    expect(audio.isActiveFor(_tool), isTrue);
    expect(page.lastPlayer, {
      'type': 'audio.player',
      'session': 'p1',
      'id': '5411',
      'state': 'playing',
      'position': 30.0,
      'duration': 3600.0,
      'rate': 1.5,
      'local': false,
    });
  });

  test('a URL on a host the app does not fetch from is an error, and nothing plays', () async {
    await audio.handle(_tool, _load('p1', '9', host: 'evil.example'));
    expect(player.calls, isEmpty);
    expect(page.lastPlayer['state'], 'error');
    expect(audio.owner, isNull);
  });

  test('a downloaded recording plays from its file, whatever URL the page named', () async {
    downloads.addDone(_tool, track('5411'));
    await audio.handle(_tool, _load('p1', '5411'));
    expect(player.item!.uri.scheme, 'file');
    expect(player.item!.local, isTrue);
    expect(page.lastPlayer['local'], isTrue);
  });

  test('a load from another session replaces the first, which is told idle', () async {
    await audio.handle(_tool, _load('p1', '1'));
    await audio.handle(_tool, _load('p2', '2'));
    final idle = page.of('audio.player').where((m) => m['session'] == 'p1').last;
    expect(idle['state'], 'idle');
    expect(audio.owner?.session, 'p2');
  });

  test('controls act only for the owning session', () async {
    await audio.handle(_tool, _load('p1', '1'));
    player.calls.clear();
    await audio.handle(_tool, const AudioControl(session: 'p1', action: 'seek', value: 90));
    await audio.handle(_tool, const AudioControl(session: 'p1', action: 'rate', value: 2));
    await audio.handle(_tool, const AudioControl(session: 'p1', action: 'pause'));
    await audio.handle(_tool, const AudioControl(session: 'p1', action: 'play'));
    expect(player.calls, ['seek:90.0', 'rate:2.0', 'pause', 'play']);

    player.calls.clear();
    await audio.handle(_tool, const AudioControl(session: 'other', action: 'play'));
    expect(player.calls, isEmpty);
    expect(page.lastPlayer, containsPair('session', 'other'));
    expect(page.lastPlayer, containsPair('state', 'idle'));

    await audio.handle(_tool, const AudioControl(session: 'p1', action: 'stop'));
    expect(player.calls, ['stop']);
    expect(audio.owner, isNull);
  });

  test('a switched-off tool plays nothing, and its page is told idle (never left showing Pause)', () async {
    final s = settings.current;
    await settings.save(s.withTool(_tool, s.tool(_tool).copyWith(enabled: false)));
    await audio.handle(_tool, _load('p1', '1'));
    expect(player.calls, isEmpty);
    expect(page.lastPlayer, containsPair('session', 'p1'));
    expect(page.lastPlayer, containsPair('state', 'idle'));
    await audio.handle(_tool, const AudioControl(session: 'p1', action: 'play'));
    expect(player.calls, isEmpty);
    expect(page.lastPlayer, containsPair('state', 'idle'));
  });

  test('open mode: a tool stored off (Story Library by default) plays', () async {
    // The owner's bug: in open mode Story Library is allowed but stored off, and every audio message was dropped.
    final lib = AudioController(
      player: player,
      downloads: downloads,
      settings: FakeSettingsStore(settingsWith({}, mode: FamilyMode.open)),
    );
    final libPage = _Page();
    lib.attach(ToolId.storylibrary, libPage.send);
    await lib.handle(ToolId.storylibrary, _load('p1', 'de684a1a44', host: 'storiesmedia.torahlearningtools.com'));
    expect(player.calls, ['open:https://storiesmedia.torahlearningtools.com/a/de684a1a44.mp3']);
    expect(libPage.lastPlayer, containsPair('state', 'playing'));
  });

  test('decline: a load is answered idle; a play of the loaded recording, paused', () async {
    await audio.handle(_tool, _load('p1', '1'));
    audio.decline(_tool, const AudioControl(session: 'p1', action: 'play'));
    expect(page.lastPlayer, containsPair('state', 'paused'));
    expect(page.lastPlayer, containsPair('session', 'p1'));
    audio.decline(_tool, _load('p2', '2'));
    expect(page.lastPlayer, containsPair('session', 'p2'));
    expect(page.lastPlayer, containsPair('state', 'idle'));
    expect(audio.owner?.session, 'p1');
  });

  test('a player error is reported to the page, and the player is released', () async {
    await audio.handle(_tool, _load('p1', '1'));
    player.calls.clear();
    player.emitState(AudioPlayerState.error, position: 42);
    expect(page.lastPlayer, containsPair('state', 'error'));
    expect(page.lastPlayer, containsPair('session', 'p1'));
    expect(page.lastPlayer, containsPair('position', 42.0));
    expect(player.calls, ['stop']);
    expect(audio.owner, isNull);
  });

  test('open() throwing is an error for the page', () async {
    player.openThrows = Exception('refused redirect');
    await audio.handle(_tool, _load('p1', '1'));
    expect(page.lastPlayer, containsPair('state', 'error'));
    expect(audio.owner, isNull);
  });

  test('the player stopping or being released by itself tells the page idle', () async {
    await audio.handle(_tool, _load('p1', '1'));
    player.emit(PlayerSnapshot.idle);
    expect(page.lastPlayer, containsPair('state', 'idle'));
    expect(page.lastPlayer, containsPair('session', 'p1'));
    expect(audio.owner, isNull);
    // The page's next play is a new load, and plays.
    await audio.handle(_tool, _load('p1', '1'));
    expect(page.lastPlayer, containsPair('state', 'playing'));
  });

  test('a load that never gets past loading is an error after the load timeout', () async {
    final quick = AudioController(
      player: player,
      downloads: downloads,
      settings: settings,
      loadTimeout: const Duration(milliseconds: 30),
    );
    final p = _Page();
    quick.attach(_tool, p.send);
    player.openState = AudioPlayerState.loading;
    await quick.handle(_tool, _load('p1', '1'));
    expect(p.lastPlayer, containsPair('state', 'loading'));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(p.lastPlayer, containsPair('state', 'error'));
    expect(quick.owner, isNull);
    expect(player.calls.last, 'stop');
  });

  test('a seek or pause sent while the recording opens is applied after it opens, in order', () async {
    // Bedtime's Continue: audio.load at the story's start, then a seek to the saved position at once.
    player.openGate = Completer<void>();
    final loading = audio.handle(_tool, _load('p1', '1'));
    final seek = audio.handle(_tool, const AudioControl(session: 'p1', action: 'seek', value: 1422));
    final pause = audio.handle(_tool, const AudioControl(session: 'p1', action: 'pause'));
    await Future<void>.delayed(Duration.zero);
    expect(player.calls, ['open:https://chassidus.torahlearningtools.com/a/1.mp3']);
    player.openGate!.complete();
    await Future.wait([loading, seek, pause]);
    expect(player.calls, ['open:https://chassidus.torahlearningtools.com/a/1.mp3', 'opened', 'seek:1422.0', 'pause']);
    expect(page.lastPlayer, containsPair('state', 'paused'));
    expect(page.lastPlayer, containsPair('position', 1422.0));
  });

  test('a control waiting for an open that is replaced by another session is dropped', () async {
    player.openGate = Completer<void>();
    final first = audio.handle(_tool, _load('p1', '1'));
    final seek = audio.handle(_tool, const AudioControl(session: 'p1', action: 'seek', value: 50));
    player.openGate!.complete();
    player.openGate = null;
    await audio.handle(_tool, _load('p2', '2'));
    await Future.wait([first, seek]);
    expect(player.calls.where((c) => c.startsWith('seek')), isEmpty);
    expect(audio.owner?.session, 'p2');
  });

  test('stop then load of the same session (the next story): the late release does not stop the new one', () async {
    await audio.handle(_tool, _load('p1', '1'));
    player.stopGate = Completer<void>();
    final stop = audio.handle(_tool, const AudioControl(session: 'p1', action: 'stop'));
    final next = audio.handle(_tool, _load('p1', '2'));
    await Future<void>.delayed(Duration.zero);
    expect(player.calls.last, 'stop');
    player.stopGate!.complete();
    player.stopGate = null;
    await Future.wait([stop, next]);
    expect(player.calls.sublist(player.calls.length - 3), [
      'stop',
      'stopped',
      'open:https://chassidus.torahlearningtools.com/a/2.mp3',
    ]);
    expect(page.lastPlayer, containsPair('id', '2'));
    expect(page.lastPlayer, containsPair('state', 'playing'));
    expect(audio.owner?.track.id, '2');
    // The page asked for the stop itself: no "idle" comes back (it would read as a pause of the next story).
    expect(page.of('audio.player').where((m) => m['state'] == 'idle'), isEmpty);
  });

  test('a stop by the app (time is up, the tool closed) tells the page idle', () async {
    await audio.handle(_tool, _load('p1', '1'));
    await audio.stopFor(_tool);
    expect(page.lastPlayer, containsPair('state', 'idle'));
    expect(page.lastPlayer, containsPair('session', 'p1'));
  });

  test('while a recording opens, the previous file\'s position is not reported as its own', () async {
    // Bedtime: story 2 (51-290 s of its file) opened while the player still read 796 s from story 1's file; the
    // page took that as past story 2's end and skipped to story 3.
    await audio.handle(_tool, _load('p1', '1'));
    player.openGate = Completer<void>();
    final next = audio.handle(_tool, _load('p1', '2'));
    await Future<void>.delayed(Duration.zero);
    player.emit(const PlayerSnapshot(state: AudioPlayerState.loading, position: 796, duration: 1730));
    expect(page.lastPlayer, containsPair('id', '2'));
    expect(page.lastPlayer, containsPair('position', 30.0));
    // The source loading, not yet playing: "loading", never "paused" (that reads as the listener pausing).
    player.emit(const PlayerSnapshot(state: AudioPlayerState.paused, position: 796, duration: 1730));
    expect(page.lastPlayer, containsPair('state', 'loading'));
    player.openGate!.complete();
    await next;
    expect(page.lastPlayer, containsPair('state', 'playing'));
    expect(page.lastPlayer, containsPair('position', 30.0));
  });

  test('a load that starts in time is not timed out', () async {
    final quick = AudioController(
      player: player,
      downloads: downloads,
      settings: settings,
      loadTimeout: const Duration(milliseconds: 30),
    );
    final p = _Page();
    quick.attach(_tool, p.send);
    player.openState = AudioPlayerState.loading;
    await quick.handle(_tool, _load('p1', '1'));
    player.emitState(AudioPlayerState.playing, position: 1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(p.lastPlayer, containsPair('state', 'playing'));
    expect(quick.owner?.session, 'p1');
  });

  test('downloads follow the parent setting; a page off the tool is dropped', () async {
    await audio.handle(
      _tool,
      AudioDownloadRequest(track: track('1', page: 'https://archive.shiurim.torahlearningtools.com/r/1/')),
    );
    await audio.handle(_tool, AudioDownloadRequest(track: track('2', page: 'https://evil.example/2')));
    expect(downloads.calls, [
      'enqueue:shiurim:1:https://archive.shiurim.torahlearningtools.com/r/1/',
      'enqueue:shiurim:2:null',
    ]);
    // Every attached page hears about the change.
    expect(page.of('audio.downloads').last['items'], hasLength(2));

    final s = settings.current;
    await settings.save(s.withTool(_tool, s.tool(_tool).copyWith(prefs: const AudioPrefs(downloads: false).toPrefs())));
    await audio.handle(_tool, AudioDownloadRequest(track: track('3')));
    expect(downloads.calls, hasLength(2));
  });

  test('removing the download that is playing stops it', () async {
    downloads.addDone(_tool, track('1'));
    await audio.handle(_tool, _load('p1', '1'));
    await audio.handle(_tool, const AudioRemove(id: '1'));
    expect(player.calls.last, 'stop');
    expect(downloads.calls, ['remove:1']);
  });

  test('pageLoaded resends the downloads and, for the owning tool, the player state', () async {
    await audio.handle(_tool, _load('p1', '1'));
    page.got.clear();
    audio.pageLoaded(_tool);
    expect(page.got.map((m) => m['type']), ['audio.downloads', 'audio.player']);
  });

  test('pauseFor and stopFor act only on the owning tool', () async {
    await audio.handle(_tool, _load('p1', '1'));
    await audio.pauseFor(ToolId.shiurimexplore);
    await audio.stopFor(ToolId.shiurimexplore);
    expect(player.calls, hasLength(1));
    await audio.pauseFor(_tool);
    expect(player.calls.last, 'pause');
    expect(audio.isActiveFor(_tool), isFalse);
    await audio.stopFor(_tool);
    expect(player.calls.last, 'stop');
    expect(page.lastPlayer['state'], 'idle');
  });

  test('playDownload plays a downloaded file as the tool\'s audio, then toggles it', () async {
    downloads.addDone(_tool, track('7'));
    final e = downloads.entries.single;
    await audio.playDownload(_tool, e);
    expect(audio.owner?.session, appSession);
    expect(player.item!.local, isTrue);
    await audio.playDownload(_tool, e);
    expect(player.calls.last, 'pause');
    await audio.playDownload(_tool, e);
    expect(player.calls.last, 'play');
  });
}
