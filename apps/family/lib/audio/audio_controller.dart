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

class AudioController {
  AudioController({required this.player, required this.downloads, required this.settings}) {
    _subs.add(player.snapshots.listen(_onSnapshot));
    _subs.add(downloads.changes.listen((_) => _pushDownloads()));
  }

  final NativePlayer player;
  final DownloadStore downloads;
  final SettingsStore settings;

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
  Future<void> handle(ToolId tool, ToShell message) async {
    if (!toolInfo(tool).nativeAudio || !settings.current.isEnabled(tool)) return;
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
            await _stop();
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
    if (_owner?.tool == tool && player.snapshot.active) await player.pause();
  }

  /// Stops and releases [tool]'s audio (time's up, the tool closed or switched off).
  Future<void> stopFor(ToolId tool) async {
    if (_owner?.tool == tool) await _stop();
  }

  Future<void> dispose() async {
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
    _owner = AudioOwner(tool: tool, session: session, track: track, local: local);
    _changes.add(null);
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
  }

  Future<void> _stop() async {
    final o = _owner;
    _owner = null;
    await player.stop();
    if (o != null) _send(o.tool, _idlePayload(o.session, o.track.id));
    _changes.add(null);
  }

  PlayerSnapshot? _lastSnapshot;

  void _onSnapshot(PlayerSnapshot s) {
    final o = _owner;
    final stateChanged = _lastSnapshot?.state != s.state;
    _lastSnapshot = s;
    if (o != null) _send(o.tool, _playerPayload(o, s));
    if (stateChanged && !_changes.isClosed) _changes.add(null);
  }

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
