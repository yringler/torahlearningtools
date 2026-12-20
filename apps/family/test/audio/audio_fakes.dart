// Fakes for the native audio tests: a player that does what it is told at once, and a download store in memory.

import 'dart:async';
import 'dart:io';

import 'package:tlt_family/audio/download_store.dart';
import 'package:tlt_family/audio/native_player.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/contract.dart';

class FakeNativePlayer implements NativePlayer {
  final List<String> calls = [];
  PlayerItem? item;
  double? openedAt;

  /// The state open() reports (default: playing with autoplay, else paused); [openThrows] makes open() throw.
  AudioPlayerState? openState;
  Object? openThrows;

  /// When set, open() waits for it (a slow redirect or source) before it reports anything.
  Completer<void>? openGate;

  /// When set, stop() waits for it before it reports idle (the platform player releasing slowly).
  Completer<void>? stopGate;
  final _snapshots = StreamController<PlayerSnapshot>.broadcast(sync: true);
  PlayerSnapshot _s = PlayerSnapshot.idle;

  void emit(PlayerSnapshot s) {
    _s = s;
    _snapshots.add(s);
  }

  void emitState(AudioPlayerState state, {double position = 0}) =>
      emit(_s.copyWith(state: state, position: position, duration: 3600));

  @override
  PlayerSnapshot get snapshot => _s;

  @override
  Stream<PlayerSnapshot> get snapshots => _snapshots.stream;

  @override
  Future<void> open(PlayerItem item, {required double start, required double rate, required bool autoplay}) async {
    this.item = item;
    openedAt = start;
    calls.add('open:${item.uri}');
    final gate = openGate;
    if (gate != null) {
      await gate.future;
      calls.add('opened');
    }
    final e = openThrows;
    if (e != null) throw e;
    emit(
      PlayerSnapshot(
        state: openState ?? (autoplay ? AudioPlayerState.playing : AudioPlayerState.paused),
        position: start,
        rate: rate,
      ),
    );
  }

  @override
  Future<void> play() async {
    calls.add('play');
    emitState(AudioPlayerState.playing, position: _s.position);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    emitState(AudioPlayerState.paused, position: _s.position);
  }

  @override
  Future<void> seek(double seconds) async {
    calls.add('seek:$seconds');
    emit(_s.copyWith(position: seconds));
  }

  @override
  Future<void> setRate(double rate) async {
    calls.add('rate:$rate');
    emit(_s.copyWith(rate: rate));
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    item = null;
    final gate = stopGate;
    if (gate != null) {
      await gate.future;
      calls.add('stopped');
    }
    emit(PlayerSnapshot.idle);
  }
}

class MemoryDownloadStore implements DownloadStore {
  final Map<String, DownloadEntry> byId = {};
  final _changes = StreamController<void>.broadcast(sync: true);
  final List<String> calls = [];
  @override
  int? storageLimit = defaultStorageLimit;

  /// Adds a finished download.
  void addDone(ToolId tool, AudioTrack track) {
    byId[track.id] = DownloadEntry(
      track: track,
      tool: tool,
      status: DownloadStatus.done,
      bytes: 1000,
      total: 1000,
      file: fileNameFor(track.id),
      added: DateTime(2026, 12, 16),
    );
    _changes.add(null);
  }

  @override
  List<DownloadEntry> get entries => byId.values.toList();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  int get usedBytes => byId.values.fold(0, (s, e) => s + e.bytes);

  @override
  Future<void> setStorageLimit(int? bytes) async => storageLimit = bytes;

  @override
  Future<void> load() async {}

  @override
  Future<void> enqueue(ToolId tool, AudioTrack track) async {
    calls.add('enqueue:${tool.name}:${track.id}:${track.page}');
    byId[track.id] = DownloadEntry(
      track: track,
      tool: tool,
      status: DownloadStatus.queued,
      bytes: 0,
      file: fileNameFor(track.id),
      added: DateTime(2026, 12, 16),
    );
    _changes.add(null);
  }

  @override
  Future<void> remove(String id) async {
    calls.add('remove:$id');
    byId.remove(id);
    _changes.add(null);
  }

  @override
  Future<void> removeAll() async {
    byId.clear();
    _changes.add(null);
  }

  @override
  File? fileFor(String id) => byId[id]?.status == DownloadStatus.done ? File('/downloads/${byId[id]!.file}') : null;
}

AudioTrack track(String id, {String host = 'chassidus.torahlearningtools.com', String? page}) => AudioTrack(
  id: id,
  title: 'Class $id',
  artist: 'Rabbi A',
  album: 'Tanya',
  duration: 3600,
  sources: [Uri.parse('https://$host/a/$id.mp3')],
  page: page == null ? null : Uri.parse(page),
);
