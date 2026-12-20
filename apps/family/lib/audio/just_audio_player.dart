// The real NativePlayer: just_audio for playback, audio_service for the lock screen, the notification and media
// buttons, audio_session for the iOS `.playback` category (so audio continues with the screen off and in the
// background; Info.plist has UIBackgroundModes audio). docs/family-app/02-technical.md §3.6.

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import '../core/contract.dart';
import 'audio_redirects.dart';
import 'native_player.dart';

/// Lock-screen skip sizes, the same as the web player's (packages/ui player core: 15 back, 30 forward).
const Duration rewindInterval = Duration(seconds: 15);
const Duration fastForwardInterval = Duration(seconds: 30);

class JustAudioPlayer implements NativePlayer {
  JustAudioPlayer._(this._player, this._handler) {
    _player.playerStateStream.listen((_) => _emit());
    _player.durationStream.listen((_) => _emit());
    _player.speedStream.listen((_) => _emit());
    _player.positionDiscontinuityStream.listen((_) => _emit());
    _player.errorStream.listen((e) {
      debugPrint('Native player error: ${e.code} ${e.message}');
      _failed = true;
      _emit();
    });
    // The position while playing, about once a second.
    _player.createPositionStream(minPeriod: const Duration(seconds: 1), maxPeriod: const Duration(seconds: 1)).listen((
      _,
    ) {
      if (_player.playing) _emit();
    });
  }

  /// Sets up the audio session and the audio service. Call once, at launch.
  static Future<JustAudioPlayer> create() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    final player = AudioPlayer();
    final handler = await AudioService.init(
      builder: () => _Handler(player),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.torahlearningtools.family.audio',
        androidNotificationChannelName: 'Listening',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: true,
        rewindInterval: rewindInterval,
        fastForwardInterval: fastForwardInterval,
      ),
    );
    final p = JustAudioPlayer._(player, handler);
    handler.owner = p;
    return p;
  }

  final AudioPlayer _player;
  final _Handler _handler;

  /// Resolves the redirects of a streamed file before just_audio gets it (audio_redirects.dart).
  final http.Client _client = http.Client();
  final StreamController<PlayerSnapshot> _snapshots = StreamController.broadcast();
  PlayerSnapshot _last = PlayerSnapshot.idle;
  PlayerItem? _item;
  bool _failed = false;

  /// Between open() and its source being set: just_audio is idle then, which is not a release.
  bool _opening = false;
  bool _openAutoplay = false;

  /// Counts open() and stop() calls: a stop that finishes after a newer open must not report "idle" over it.
  int _generation = 0;

  /// The start of the recording being opened: until its source is set, just_audio still reports the previous
  /// file's position, which a page reads as this one's (Bedtime saw it past the story's end and skipped on).
  double _openStart = 0;

  @override
  PlayerSnapshot get snapshot => _last;

  @override
  Stream<PlayerSnapshot> get snapshots => _snapshots.stream;

  @override
  Future<void> open(PlayerItem item, {required double start, required double rate, required bool autoplay}) async {
    _generation++;
    _item = item;
    _failed = false;
    _opening = true;
    _openStart = start;
    _openAutoplay = autoplay;
    _handler.mediaItem.add(
      MediaItem(
        id: item.id,
        title: item.title,
        artist: item.artist,
        album: item.album,
        duration: item.duration == null ? null : _dur(item.duration!),
      ),
    );
    _emit(
      force: PlayerSnapshot(state: AudioPlayerState.loading, position: start, duration: item.duration, rate: rate),
    );
    try {
      await _player.setSpeed(rate);
      // A local file is played as it is. A stream is resolved hop by hop, each hop checked against the audio hosts:
      // just_audio would follow redirects on its own, unchecked.
      final uri = item.local ? item.uri : await _resolve(item.uri);
      // A newer open() or a stop() came while the redirects were resolved: setting this source now would interrupt
      // the newer one's load ("Loading interrupted") and leave this one loaded instead.
      if (!identical(_item, item)) return;
      await _player.setAudioSource(AudioSource.uri(uri), initialPosition: start > 0 ? _dur(start) : Duration.zero);
    } catch (e) {
      // A refused or missing file. A newer open() may have replaced this one: only report our own failure.
      if (!identical(_item, item)) return;
      debugPrint('Native player could not open ${item.uri}: $e');
      _opening = false;
      _failed = true;
      _emit();
      return;
    }
    if (!identical(_item, item)) return;
    _opening = false;
    if (autoplay) unawaited(_player.play());
    _emit();
  }

  /// The URL the stream finally comes from: a GET for its first byte, redirects followed by hand (audio_redirects.dart).
  Future<Uri> _resolve(Uri url) async {
    final got = await sendAudioRequest(
      _client,
      url,
      headers: {'Range': 'bytes=0-0'},
    ).timeout(const Duration(seconds: 20));
    unawaited(got.response.stream.drain<void>().catchError((_) {}));
    final status = got.response.statusCode;
    if (status != 200 && status != 206) throw AudioRedirectException('HTTP $status for ${url.host}');
    return got.url;
  }

  @override
  Future<void> play() async {
    if (_item == null) return;
    if (_player.processingState == ProcessingState.completed) await _player.seek(Duration.zero);
    // play() completes only when playback pauses again: don't wait for it.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(double seconds) => _player.seek(_dur(seconds < 0 ? 0 : seconds));

  @override
  Future<void> setRate(double rate) => _player.setSpeed(rate.clamp(0.5, 3).toDouble());

  @override
  Future<void> stop() async {
    final generation = ++_generation;
    _item = null;
    _failed = false;
    _opening = false;
    await _player.stop();
    if (generation != _generation) return;
    _handler.mediaItem.add(null);
    _emit(force: PlayerSnapshot.idle);
  }

  void _emit({PlayerSnapshot? force}) {
    final next = force ?? _read();
    _handler.broadcast(_player, next);
    if (next == _last) return;
    _last = next;
    _snapshots.add(next);
  }

  PlayerSnapshot _read() {
    if (_item == null) return PlayerSnapshot.idle;
    final ps = _player.playerState;
    final AudioPlayerState state;
    if (_failed) {
      state = AudioPlayerState.error;
    } else {
      state = switch (ps.processingState) {
        // Idle after the source was set: the platform player stopped or was released (the page is told "idle").
        ProcessingState.idle => _opening ? AudioPlayerState.loading : AudioPlayerState.idle,
        ProcessingState.loading ||
        ProcessingState.buffering => ps.playing ? AudioPlayerState.loading : AudioPlayerState.paused,
        ProcessingState.ready => ps.playing ? AudioPlayerState.playing : AudioPlayerState.paused,
        ProcessingState.completed => AudioPlayerState.ended,
      };
    }
    if (_opening) {
      // Not "paused" while the source loads to play: a page reads that as the listener pausing.
      return PlayerSnapshot(
        state: _failed ? AudioPlayerState.error : (_openAutoplay ? AudioPlayerState.loading : AudioPlayerState.paused),
        position: _openStart,
        duration: _item?.duration,
        rate: _player.speed,
      );
    }
    final d = _player.duration;
    return PlayerSnapshot(
      state: state,
      position: _player.position.inMilliseconds / 1000,
      duration: d == null ? _item?.duration : d.inMilliseconds / 1000,
      rate: _player.speed,
    );
  }

  static Duration _dur(double seconds) => Duration(milliseconds: (seconds * 1000).round());
}

/// The lock screen, notification and media buttons. They act on the player directly; the controller sees the
/// result through the snapshots like any other change.
class _Handler extends BaseAudioHandler with SeekHandler {
  _Handler(this._player);

  final AudioPlayer _player;
  JustAudioPlayer? owner;

  void broadcast(AudioPlayer p, PlayerSnapshot s) {
    final playing = s.state == AudioPlayerState.playing || s.state == AudioPlayerState.loading;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.rewind,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.fastForward,
        ],
        systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (s.state) {
          AudioPlayerState.idle => AudioProcessingState.idle,
          AudioPlayerState.loading => AudioProcessingState.loading,
          AudioPlayerState.playing || AudioPlayerState.paused => AudioProcessingState.ready,
          AudioPlayerState.ended => AudioProcessingState.completed,
          AudioPlayerState.error => AudioProcessingState.error,
        },
        playing: p.playing,
        updatePosition: p.position,
        bufferedPosition: p.bufferedPosition,
        speed: p.speed,
      ),
    );
  }

  @override
  Future<void> play() => owner?.play() ?? Future.value();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => owner?.stop() ?? Future.value();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> rewind() => _player.seek(_clamp(_player.position - rewindInterval));

  @override
  Future<void> fastForward() => _player.seek(_clamp(_player.position + fastForwardInterval));

  Duration _clamp(Duration d) {
    if (d < Duration.zero) return Duration.zero;
    final total = _player.duration;
    return total != null && d > total ? total : d;
  }
}
