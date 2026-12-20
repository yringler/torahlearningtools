// The app side of native audio (docs/family-app/02-technical.md §3.6): turns the pages' `audio.*` messages into
// calls on the one NativePlayer and the DownloadStore, and pushes `audio.player` / `audio.downloads` back.
//
// One recording plays at a time. Its owner is the tool and page session that loaded it (or the Downloads screen,
// session [appSession]); a load from another session replaces it, and the old session is told "idle". Downloaded
// recordings play from their file, whatever URL the page named.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/catalog.dart';
import '../core/allowed_hosts.dart';
import '../core/contract.dart';
import '../core/settings.dart';
import 'download_store.dart';
import 'native_player.dart';

/// Delivers a FromShell message to one tool page.
typedef AudioPageSink = Future<void> Function(Map<String, Object?> fromShell);

/// The session of playback started from the native Downloads screen.
const String appSession = 'app';

@immutable
class AudioOwner {
  const AudioOwner({required this.tool, required this.session, required this.track, required this.local});
  final ToolId tool;
  final String session;
  final AudioTrack track;
  final bool local;
}

/// How long a load may take to reach its first sound (or pause) before the page is told it failed.
const Duration defaultAudioLoadTimeout = Duration(seconds: 45);

class AudioController {
  AudioController({
    required this.player,
    required this.downloads,
    required this.settings,
    this.loadTimeout = defaultAudioLoadTimeout,
  }) {
    _subs.add(player.snapshots.listen(_onSnapshot));
    _subs.add(downloads.changes.listen((_) => _pushDownloads()));
  }

  final NativePlayer player;
  final DownloadStore downloads;
  final SettingsStore settings;

  /// A load still loading after this is reported as an error (the page's element takes over) and released.
  final Duration loadTimeout;
  Timer? _loadTimer;

  /// While the player opens a recording (resolving redirects, setting the source): controls wait for it, or a seek
  /// or pause sent right after the load would be undone by the open (its start position, its autoplay).
  Future<void>? _opening;

  /// The open in [_opening] has reached the player: snapshots before that are the previous recording's.
  bool _openCalled = false;

  /// Where the recording in [_opening] starts: the position reported until it has opened (the player may still
  /// report the previous file's, which a page would read as past this one's end).
  double _openingStart = 0;
  bool _openingAutoplay = false;

  /// A stop that is still releasing the player: a load waits for it, or the stop's late "idle" would land on the new
  /// recording (Bedtime's next story is a stop and a load of the same session, back to back).
  Future<void>? _stopping;

  final Map<ToolId, Set<AudioPageSink>> _sinks = {};
  final List<StreamSubscription<Object?>> _subs = [];
  final StreamController<void> _changes = StreamController.broadcast();
  AudioOwner? _owner;

  /// What is loaded in the player, or null.
  AudioOwner? get owner => _owner;

  PlayerSnapshot get snapshot => player.snapshot;

  /// After every change of [owner] or of the player's state (not position).
  Stream<void> get changes => _changes.stream;

  /// The player is playing (or loading to play) a recording of [tool].
  bool isActiveFor(ToolId tool) => _owner?.tool == tool && player.snapshot.active;

  /// A page of [tool] can receive messages. Sends it the downloads.
  void attach(ToolId tool, AudioPageSink sink) {
    if (!toolInfo(tool).nativeAudio) return;
    (_sinks[tool] ??= {}).add(sink);
    unawaited(sink(_downloadsPayload()));
  }

  void detach(ToolId tool, AudioPageSink sink) {
    _sinks[tool]?.remove(sink);
  }

  /// A page of [tool] finished loading: give it the downloads and, when [tool] owns the player, its state (the
  /// page's player adopts the session when it shows the same recording).
  void pageLoaded(ToolId tool) {
    if (!toolInfo(tool).nativeAudio) return;
    _send(tool, _downloadsPayload());
    final o = _owner;
    if (o != null && o.tool == tool) _send(tool, _playerPayload(o, player.snapshot));
  }

  /// One `audio.*` message from a page of [tool] (other messages are ignored).
  /// Every load and play is answered: the page shows Pause as soon as it asks, so a message dropped without a
  /// reply would leave it "playing" with nothing playing.
  Future<void> handle(ToolId tool, ToShell message) async {
    if (!toolInfo(tool).nativeAudio) return;
    // effectiveEnabled, not isEnabled: in open mode every tool is allowed whatever its stored switch says
    // (Story Library is stored off by default, and every message from it was dropped).
    if (!settings.current.effectiveEnabled(tool)) {
      decline(tool, message);
      return;
    }
    switch (message) {
      case AudioLoad(:final session, :final track, :final url, :final start, :final rate, :final autoplay):
        await _load(tool, session, track, url, start: start, rate: rate, autoplay: autoplay);
      case AudioControl(:final session, :final action, :final value):
        final o = _owner;
        if (o == null || o.tool != tool || o.session != session) {
          // Not (or no longer) this session's player: tell it so.
          if (action != 'stop' && action != 'pause') {
            _send(tool, _idlePayload(session, ''));
          }
          return;
        }
        final opening = _opening;
        if (opening != null) {
          await opening;
          if (!identical(_owner, o)) return;
        }
        switch (action) {
          case 'play':
            await player.play();
          case 'pause':
            await player.pause();
          case 'seek':
            await player.seek(value ?? 0);
          case 'rate':
            await player.setRate(value ?? 1);
          case 'stop':
            // The page's own stop (a new source, a replay): it knows. An "idle" back would reach it after its next
            // load and read as a pause of the new recording (Bedtime then froze its sleep timer).
            await _stop(tell: false);
        }
      case AudioDownloadRequest(:final track):
        if (!settings.current.audio(tool).downloads) return;
        await downloads.enqueue(tool, _withOwnPage(tool, track));
      case AudioRemove(:final id):
        if (_owner?.track.id == id && _owner!.local) await _stop();
        await downloads.remove(id);
      case AudioQuery():
        _send(tool, _downloadsPayload());
      default:
        break;
    }
  }

  /// Answers a load or play that will not be carried out (the tool is not allowed, or time is up) so the page shows
  /// it is not playing: "idle" for a load or another session, "paused" for the page's own loaded recording. Other
  /// messages need no answer.
  void decline(ToolId tool, ToShell message) {
    if (!toolInfo(tool).nativeAudio) return;
    switch (message) {
      case AudioLoad(:final session, :final track):
        _send(tool, _idlePayload(session, track.id));
      case AudioControl(:final session, :final action) when action == 'play':
        final o = _owner;
        if (o != null && o.tool == tool && o.session == session) {
          _send(tool, _playerPayload(o, player.snapshot.copyWith(state: AudioPlayerState.paused)));
        } else {
          _send(tool, _idlePayload(session, ''));
        }
      default:
        break;
    }
  }

  /// Plays a downloaded recording from the native Downloads screen, as [tool]'s audio.
  Future<void> playDownload(ToolId tool, DownloadEntry entry) async {
    final file = downloads.fileFor(entry.id);
    if (file == null) return;
    final o = _owner;
    if (o != null && o.track.id == entry.id && o.tool == tool) {
      await (player.snapshot.active ? player.pause() : player.play());
      return;
    }
    await _load(tool, appSession, entry.track, entry.track.sources.first, start: 0, rate: 1, autoplay: true);
  }

  /// Pauses [tool]'s audio (leaving the tool without background audio, the app going to the background).
  Future<void> pauseFor(ToolId tool) async {
    final opening = _opening;
    if (opening != null && _owner?.tool == tool) await opening;
    if (_owner?.tool == tool && player.snapshot.active) await player.pause();
  }

  /// Stops and releases [tool]'s audio (time's up, the tool closed or switched off).
  Future<void> stopFor(ToolId tool) async {
    if (_owner?.tool == tool) await _stop();
  }

  Future<void> dispose() async {
    _loadTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await _changes.close();
  }

  // ---------------------------------------------------------------------------------------------------------------

  Future<void> _load(
    ToolId tool,
    String session,
    AudioTrack track,
    Uri url, {
    required double start,
    required double rate,
    required bool autoplay,
  }) async {
    final file = downloads.fileFor(track.id);
    final local = file != null;
    if (!local && !AllowedHosts.isAudioUrl(url)) {
      // Not a host the app fetches from: the page's player falls back to its next source.
      _send(tool, {
        ...fromShellAudioPlayer(
          session: session,
          id: track.id,
          state: AudioPlayerState.error,
          position: 0,
          duration: track.duration,
          rate: rate,
          local: false,
        ),
      });
      return;
    }
    final old = _owner;
    if (old != null && (old.tool != tool || old.session != session)) {
      _send(old.tool, _idlePayload(old.session, old.track.id));
    }
    final owner = AudioOwner(tool: tool, session: session, track: track, local: local);
    _owner = owner;
    _changes.add(null);
    _loadTimer?.cancel();
    _loadTimer = Timer(loadTimeout, () {
      if (identical(_owner, owner) && !_started(player.snapshot.state)) _fail(owner);
    });
    final opened = Completer<void>();
    _opening = opened.future;
    _openCalled = false;
    _openingStart = start;
    _openingAutoplay = autoplay;
    try {
      final stopping = _stopping;
      if (stopping != null) await stopping;
      if (!identical(_owner, owner)) return;
      _openCalled = true;
      await player.open(
        PlayerItem(
          id: track.id,
          title: track.title,
          artist: track.artist,
          album: track.album,
          duration: track.duration,
          uri: local ? Uri.file(file.path) : url,
          local: local,
        ),
        start: start,
        rate: rate,
        autoplay: autoplay,
      );
    } catch (e) {
      debugPrint('Native audio could not open ${track.id}: $e');
      if (identical(_owner, owner)) _fail(owner);
    } finally {
      if (identical(_opening, opened.future)) _opening = null;
      opened.complete();
    }
  }

  /// The load got as far as sound, a pause or an end (or failed): the load timer is done with it.
  static bool _started(AudioPlayerState s) =>
      s == AudioPlayerState.playing ||
      s == AudioPlayerState.paused ||
      s == AudioPlayerState.ended ||
      s == AudioPlayerState.error;

  /// [o]'s recording failed: its page is told "error" (its element takes over at the same position) and the player
  /// is released, so no lock-screen control is left for a recording that does not play.
  void _fail(AudioOwner o) {
    _loadTimer?.cancel();
    _send(o.tool, _playerPayload(o, player.snapshot.copyWith(state: AudioPlayerState.error)));
    if (identical(_owner, o)) _owner = null;
    unawaited(_release());
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Stops and releases the player; with [tell], the owning page is told "idle".
  Future<void> _stop({bool tell = true}) async {
    _loadTimer?.cancel();
    final o = _owner;
    _owner = null;
    // Told before the player is released: a load for the same session may follow at once, and its state must come
    // after this "idle".
    if (o != null && tell) _send(o.tool, _idlePayload(o.session, o.track.id));
    _changes.add(null);
    await _release();
  }

  /// Stops the player; [_stopping] until it has.
  Future<void> _release() async {
    final f = player.stop().catchError((Object _) {});
    _stopping = f;
    try {
      await f;
    } finally {
      if (identical(_stopping, f)) _stopping = null;
    }
  }

  PlayerSnapshot? _lastSnapshot;

  void _onSnapshot(PlayerSnapshot s) {
    final o = _owner;
    final stateChanged = _lastSnapshot?.state != s.state;
    _lastSnapshot = s;
    // While a load waits for the player, what the player reports is the previous recording's (or its release).
    final stale = _opening != null && (!_openCalled || s.state == AudioPlayerState.idle);
    if (o != null && !stale) {
      if (_started(s.state)) _loadTimer?.cancel();
      switch (s.state) {
        case AudioPlayerState.error:
          // The load failed, or the stream broke later.
          _fail(o);
          return;
        case AudioPlayerState.idle:
          // The player stopped or was released by itself (the notification's stop, the platform): nothing is
          // loaded for this session any more.
          _loadTimer?.cancel();
          _owner = null;
          _send(o.tool, _idlePayload(o.session, o.track.id));
          if (!_changes.isClosed) _changes.add(null);
          return;
        default:
          _send(o.tool, _playerPayload(o, _opening != null ? _whileOpening(s) : s));
      }
    }
    if (stateChanged && !_changes.isClosed) _changes.add(null);
  }

  /// A snapshot while a recording opens: at its start, and "loading" rather than "paused" when it is to play (a
  /// page reads "paused" as the listener pausing; Bedtime froze its sleep timer on it).
  PlayerSnapshot _whileOpening(PlayerSnapshot s) => s.copyWith(
    position: _openingStart,
    state: s.state == AudioPlayerState.paused && _openingAutoplay ? AudioPlayerState.loading : null,
  );

  void _pushDownloads() {
    final payload = _downloadsPayload();
    for (final tool in _sinks.keys) {
      _send(tool, payload);
    }
  }

  void _send(ToolId tool, Map<String, Object?> payload) {
    for (final sink in _sinks[tool]?.toList() ?? const <AudioPageSink>[]) {
      unawaited(sink(payload).catchError((Object _) {}));
    }
  }

  Map<String, Object?> _playerPayload(AudioOwner o, PlayerSnapshot s) => fromShellAudioPlayer(
    session: o.session,
    id: o.track.id,
    state: s.state,
    position: s.position,
    duration: s.duration ?? o.track.duration,
    rate: s.rate,
    local: o.local,
  );

  Map<String, Object?> _idlePayload(String session, String id) => fromShellAudioPlayer(
    session: session,
    id: id,
    state: AudioPlayerState.idle,
    position: 0,
    duration: null,
    rate: 1,
    local: false,
  );

  Map<String, Object?> _downloadsPayload() =>
      fromShellAudioDownloads([for (final e in downloads.entries) (id: e.id, status: e.status, progress: e.progress)]);

  /// [track] with its page dropped unless the page is on [tool]'s own hosts.
  static AudioTrack _withOwnPage(ToolId tool, AudioTrack track) {
    final page = track.page;
    if (page == null || toolInfo(tool).hosts.contains(page.host.toLowerCase())) return track;
    return AudioTrack(
      id: track.id,
      title: track.title,
      artist: track.artist,
      album: track.album,
      duration: track.duration,
      sources: track.sources,
    );
  }
}
