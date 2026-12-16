// The seam between the audio controller and the platform player (just_audio_player.dart), so tests use a fake.

import 'package:flutter/foundation.dart';

import '../core/contract.dart';

/// What to play: a downloaded file or a stream, with the lock-screen text.
@immutable
class PlayerItem {
  const PlayerItem({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.duration,
    required this.uri,
    required this.local,
  });

  /// The recording id (AudioTrack.id).
  final String id;
  final String title;
  final String? artist;
  final String? album;

  /// Seconds, from the data, until the file says.
  final double? duration;

  /// `https:` (streamed) or `file:` (downloaded).
  final Uri uri;
  final bool local;

  @override
  bool operator ==(Object other) => other is PlayerItem && other.id == id && other.uri == uri;

  @override
  int get hashCode => Object.hash(id, uri);
}

/// The player's state now. Positions are seconds.
@immutable
class PlayerSnapshot {
  const PlayerSnapshot({required this.state, required this.position, this.duration, this.rate = 1});

  static const PlayerSnapshot idle = PlayerSnapshot(state: AudioPlayerState.idle, position: 0);

  final AudioPlayerState state;
  final double position;
  final double? duration;
  final double rate;

  bool get active => state == AudioPlayerState.playing || state == AudioPlayerState.loading;

  PlayerSnapshot copyWith({AudioPlayerState? state, double? position, double? duration, double? rate}) =>
      PlayerSnapshot(
        state: state ?? this.state,
        position: position ?? this.position,
        duration: duration ?? this.duration,
        rate: rate ?? this.rate,
      );

  @override
  bool operator ==(Object other) =>
      other is PlayerSnapshot &&
      other.state == state &&
      other.position == position &&
      other.duration == duration &&
      other.rate == rate;

  @override
  int get hashCode => Object.hash(state, position, duration, rate);

  @override
  String toString() => 'PlayerSnapshot(${state.name}, $position/$duration, ×$rate)';
}

/// One native player for the whole app: one recording at a time, with lock-screen and notification controls.
abstract interface class NativePlayer {
  PlayerSnapshot get snapshot;

  /// Every change of state, and the position about once a second while playing.
  Stream<PlayerSnapshot> get snapshots;

  /// Opens [item] at [start] seconds. With [autoplay], starts playing.
  Future<void> open(PlayerItem item, {required double start, required double rate, required bool autoplay});

  Future<void> play();
  Future<void> pause();
  Future<void> seek(double seconds);
  Future<void> setRate(double rate);

  /// Stops and releases the file (the notification goes away). The snapshot becomes [PlayerSnapshot.idle].
  Future<void> stop();
}
