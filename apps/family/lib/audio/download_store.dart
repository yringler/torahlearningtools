// Downloads for offline listening (docs/family-app/02-technical.md §3.6): one file per recording in the app's
// support folder (kept out of backups), an index next to them, and one download at a time over plain HTTP with
// Range resume. Downloads continue while the app runs (also in the background while audio plays); one cut off
// by the system resumes at the next launch.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/allowed_hosts.dart';
import '../core/catalog.dart';
import '../core/contract.dart';
import 'audio_redirects.dart';

/// No single file over this is kept (the largest WAV shiurim are about 600 MB).
const int maxDownloadBytes = 1024 * 1024 * 1024;

/// The storage limits a parent can choose, in bytes; null = no limit.
const List<int?> storageLimitChoices = [1 << 30, 2 << 30, 5 << 30, 10 << 30, 20 << 30, null];

/// The default storage limit: 5 GB.
const int defaultStorageLimit = 5 << 30;

/// Why a download was refused or failed.
enum DownloadProblem { none, full, tooLarge, network, notAudio, host }

@immutable
class DownloadEntry {
  const DownloadEntry({
    required this.track,
    required this.tool,
    required this.status,
    required this.bytes,
    this.total,
    required this.file,
    required this.added,
    this.problem = DownloadProblem.none,
    this.source,
  });

  final AudioTrack track;

  /// The tool that asked for it (its page reopens from the Downloads screen).
  final ToolId tool;
  final DownloadStatus status;

  /// Bytes on disk (the whole file once done).
  final int bytes;

  /// Expected size, when the server said.
  final int? total;

  /// File name inside the store's folder (no path).
  final String file;
  final DateTime added;
  final DownloadProblem problem;

  /// The URL the partial or finished file came from (a part is only resumed from the same URL).
  final String? source;

  String get id => track.id;

  double? get progress => switch (status) {
    DownloadStatus.done => 1,
    DownloadStatus.downloading when total != null && total! > 0 => (bytes / total!).clamp(0, 1).toDouble(),
    _ => null,
  };

  DownloadEntry copyWith({
    DownloadStatus? status,
    int? bytes,
    int? total,
    String? file,
    DownloadProblem? problem,
    String? source,
  }) => DownloadEntry(
    track: track,
    tool: tool,
    status: status ?? this.status,
    bytes: bytes ?? this.bytes,
    total: total ?? this.total,
    file: file ?? this.file,
    added: added,
    problem: problem ?? this.problem,
    source: source ?? this.source,
  );

  Map<String, Object?> toJson() => {
    'track': track.toJson(),
    'tool': toolKey(tool),
    'status': status.name,
    'bytes': bytes,
    'total': total,
    'file': file,
    'added': added.toUtc().toIso8601String(),
    'problem': problem.name,
    'source': source,
  };

  static DownloadEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final track = AudioTrack.fromJson(j['track']);
    final tool = j['tool'] is String ? toolIdFromKey(j['tool'] as String) : null;
    final status = DownloadStatus.values.asNameMap()[j['status']];
    final bytes = j['bytes'];
    final total = j['total'];
    final file = j['file'];
    final added = j['added'] is String ? DateTime.tryParse(j['added'] as String) : null;
    if (track == null || tool == null || status == null || bytes is! int || file is! String || added == null) {
      return null;
    }
    return DownloadEntry(
      track: track,
      tool: tool,
      status: status,
      bytes: bytes,
      total: total is int ? total : null,
      file: file,
      added: added,
      problem: DownloadProblem.values.asNameMap()[j['problem']] ?? DownloadProblem.none,
      source: j['source'] is String ? j['source'] as String : null,
    );
  }
}

abstract interface class DownloadStore {
  /// Every download, newest first.
  List<DownloadEntry> get entries;

  /// After every change (progress at most twice a second).
  Stream<void> get changes;

  /// Bytes the finished and partial files take.
  int get usedBytes;

  /// null = no limit.
  int? get storageLimit;
  Future<void> setStorageLimit(int? bytes);

  Future<void> load();

  /// Queues [track] for [tool]. Queuing one that is done or already queued does nothing; a failed one is retried.
  Future<void> enqueue(ToolId tool, AudioTrack track);

  Future<void> remove(String id);
  Future<void> removeAll();

  /// The finished file of [id], or null.
  File? fileFor(String id);
}

/// The real store, in `<support>/downloads/`.
class FileDownloadStore implements DownloadStore {
  FileDownloadStore(
    this.dir, {
    http.Client? client,
    this.excludeFromBackup,
    this.connectTimeout = const Duration(seconds: 30),
    this.idleTimeout = const Duration(seconds: 60),
  }) : _client = client ?? http.Client();

  final Directory dir;
  final http.Client _client;

  /// How long to wait for response headers, and for the next chunk of a download. A stalled
  /// connection counts as a network problem, so the queue moves on and the next attempt resumes.
  final Duration connectTimeout;
  final Duration idleTimeout;

  /// Marks the folder as not backed up (the plugin's excludeFromBackup).
  final Future<void> Function(String path)? excludeFromBackup;
  final StreamController<void> _changes = StreamController.broadcast();
  final Map<String, DownloadEntry> _entries = {};
  int? _limit = defaultStorageLimit;
  bool _pumping = false;
  String? _current;

  /// Bumped whenever an entry is removed or queued again, so a fetch that was started for an
  /// earlier version of the entry stops instead of bringing it back.
  final Map<String, int> _epoch = {};
  int _nextEpoch = 0;
  void _bump(String id) => _epoch[id] = ++_nextEpoch;
  Timer? _progressTimer;
  bool _progressDirty = false;

  File get _index => File('${dir.path}/index.json');

  @override
  List<DownloadEntry> get entries => _entries.values.toList()..sort((a, b) => b.added.compareTo(a.added));

  @override
  Stream<void> get changes => _changes.stream;

  @override
  int get usedBytes => _entries.values.fold(0, (sum, e) => sum + e.bytes);

  @override
  int? get storageLimit => _limit;

  @override
  Future<void> setStorageLimit(int? bytes) async {
    _limit = bytes;
    await _save();
    _changed();
  }

  @override
  Future<void> load() async {
    await dir.create(recursive: true);
    try {
      await excludeFromBackup?.call(dir.path);
    } catch (e) {
      debugPrint('Could not exclude downloads from backup: $e');
    }
    try {
      final j = jsonDecode(await _index.readAsString());
      if (j is Map) {
        final limit = j['limit'];
        _limit = j.containsKey('limit') ? (limit is int && limit > 0 ? limit : null) : defaultStorageLimit;
        final list = j['entries'];
        if (list is List) {
          for (final raw in list) {
            final e = DownloadEntry.fromJson(raw);
            if (e != null) _entries[e.id] = e;
          }
        }
      }
    } on FileSystemException {
      // No index yet.
    } on FormatException {
      debugPrint('Downloads index unreadable; starting empty.');
    }
    // Check the files against the index: a finished file that is gone is dropped; partial ones resume.
    for (final e in _entries.values.toList()) {
      final f = File('${dir.path}/${e.file}');
      final exists = await f.exists();
      if (e.status == DownloadStatus.done) {
        if (!exists) _entries.remove(e.id);
      } else if (e.status != DownloadStatus.failed) {
        final part = File('${f.path}.part');
        final size = await part.exists() ? await part.length() : 0;
        _entries[e.id] = e.copyWith(status: DownloadStatus.queued, bytes: size);
      }
    }
    await _save();
    _changed();
    unawaited(_pump());
  }

  @override
  Future<void> enqueue(ToolId tool, AudioTrack track) async {
    final had = _entries[track.id];
    if (had != null && had.status != DownloadStatus.failed) return;
    if (!track.sources.any(AllowedHosts.isAudioUrl)) {
      _entries[track.id] = _newEntry(
        tool,
        track,
      ).copyWith(status: DownloadStatus.failed, problem: DownloadProblem.host);
    } else if (_full(1)) {
      // Any new file would pass it.
      _entries[track.id] = _newEntry(
        tool,
        track,
      ).copyWith(status: DownloadStatus.failed, problem: DownloadProblem.full);
    } else {
      _entries[track.id] = _newEntry(tool, track, keepBytes: had?.bytes ?? 0, source: had?.source);
    }
    _bump(track.id);
    await _save();
    _changed();
    unawaited(_pump());
  }

  DownloadEntry _newEntry(ToolId tool, AudioTrack track, {int keepBytes = 0, String? source}) => DownloadEntry(
    track: track,
    tool: tool,
    status: DownloadStatus.queued,
    bytes: keepBytes,
    file: fileNameFor(track.id),
    added: DateTime.now(),
    source: source,
  );

  @override
  Future<void> remove(String id) async {
    final e = _entries.remove(id);
    if (e == null) return;
    _bump(id);
    await _deleteFiles(e);
    await _save();
    _changed();
  }

  @override
  Future<void> removeAll() async {
    final all = _entries.values.toList();
    _entries.clear();
    for (final e in all) {
      _bump(e.id);
    }
    for (final e in all) {
      await _deleteFiles(e);
    }
    await _save();
    _changed();
  }

  @override
  File? fileFor(String id) {
    final e = _entries[id];
    if (e == null || e.status != DownloadStatus.done) return null;
    return File('${dir.path}/${e.file}');
  }

  Future<void> _deleteFiles(DownloadEntry e) async {
    for (final f in [File('${dir.path}/${e.file}'), File('${dir.path}/${e.file}.part')]) {
      try {
        if (await f.exists()) await f.delete();
      } on FileSystemException catch (err) {
        debugPrint('Could not delete ${f.path}: $err');
      }
    }
  }

  /// Whether [more] bytes beyond what is used (and what queued downloads still expect) would pass the limit.
  bool _full(int more) {
    final limit = _limit;
    if (limit == null) return false;
    var expected = usedBytes + more;
    for (final e in _entries.values) {
      if (e.status != DownloadStatus.done && e.status != DownloadStatus.failed && e.total != null) {
        expected += e.total! - e.bytes;
      }
    }
    return expected > limit;
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (true) {
        final next = entries.reversed.where((e) => e.status == DownloadStatus.queued).firstOrNull;
        if (next == null) break;
        await _download(next);
      }
    } finally {
      _pumping = false;
    }
  }

  Future<void> _download(DownloadEntry start) async {
    final id = start.id;
    _current = id;
    final epoch = _epoch[id];
    var problem = DownloadProblem.network;
    try {
      for (final url in start.track.sources.where(AllowedHosts.isAudioUrl)) {
        problem = await _fetch(id, url, epoch);
        if (_epoch[id] != epoch) return; // Removed or queued again: that version is the one that counts.
        if (problem == DownloadProblem.none || problem == DownloadProblem.full || !_entries.containsKey(id)) break;
      }
      if (problem == DownloadProblem.none) return;
      final e = _entries[id];
      if (e != null) {
        _entries[id] = e.copyWith(status: DownloadStatus.failed, problem: problem);
        await _save();
        _changed();
      }
    } finally {
      _current = null;
    }
  }

  /// Fetches [url] into the entry's file. Returns [DownloadProblem.none] when the file is complete, or when
  /// the entry was removed or queued again meanwhile ([epoch] no longer current): then nothing is written back.
  Future<DownloadProblem> _fetch(String id, Uri url, int? epoch, {bool fresh = false}) async {
    bool alive() => _epoch[id] == epoch && _entries.containsKey(id);
    final e0 = _entries[id];
    if (e0 == null) return DownloadProblem.none;
    final finalFile = File('${dir.path}/${e0.file}');
    final part = File('${finalFile.path}.part');
    if ((fresh || e0.source != url.toString()) && await part.exists()) await part.delete();
    var have = await part.exists() ? await part.length() : 0;
    final headers = {if (have > 0) 'Range': 'bytes=$have-'};
    final http.StreamedResponse res;
    try {
      // Every redirect hop is checked against the audio hosts (audio_redirects.dart).
      final got = await sendAudioRequest(_client, url, headers: headers).timeout(connectTimeout);
      res = got.response;
    } on AudioRedirectException catch (err) {
      debugPrint('Download of $id refused: $err');
      return DownloadProblem.host;
    } catch (err) {
      debugPrint('Download of $id failed to start: $err');
      return DownloadProblem.network;
    }
    Future<void> drain() => res.stream.drain<void>().catchError((_) {});
    if (!alive()) {
      unawaited(drain());
      return DownloadProblem.none;
    }
    if (res.statusCode == 416 && have > 0 && !fresh) {
      // The range is past the end (a complete part that was never renamed, or a changed file): start over.
      unawaited(drain());
      return _fetch(id, url, epoch, fresh: true);
    }
    if (res.statusCode == 200) {
      have = 0; // The server ignored the range: start over.
    } else if (res.statusCode != 206) {
      await drain();
      return DownloadProblem.network;
    }
    final type = (res.headers['content-type'] ?? '').toLowerCase();
    if (type.isNotEmpty && !_audioType(type)) {
      await drain();
      return DownloadProblem.notAudio;
    }
    final total = _total(res, have);
    if (total != null && total > maxDownloadBytes) {
      await drain();
      return DownloadProblem.tooLarge;
    }
    if (!alive()) {
      unawaited(drain());
      return DownloadProblem.none;
    }
    _entries[id] = _entries[id]!.copyWith(
      status: DownloadStatus.downloading,
      bytes: have,
      total: total,
      source: url.toString(),
    );
    // The storage limit, now that the size is known (with an unknown size it is checked as bytes arrive).
    if (_full(0)) {
      unawaited(drain());
      await _dropPart(id, part);
      return DownloadProblem.full;
    }
    await _save();
    _changed();
    final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    var bytes = have;
    var stop = DownloadProblem.none;
    try {
      await for (final chunk in res.stream.timeout(idleTimeout)) {
        if (!alive()) break; // Removed (or queued again) while downloading.
        sink.add(chunk);
        bytes += chunk.length;
        _entries[id] = _entries[id]!.copyWith(bytes: bytes);
        if (bytes > maxDownloadBytes) {
          stop = DownloadProblem.tooLarge;
          break;
        }
        if (total == null && _full(0)) {
          stop = DownloadProblem.full;
          break;
        }
        _progress();
      }
    } catch (err) {
      debugPrint('Download of $id cut off: $err');
      // Keep the part: the next attempt (or launch) resumes from it.
      return DownloadProblem.network;
    } finally {
      await sink.flush();
      await sink.close();
    }
    if (!alive()) return DownloadProblem.none;
    if (stop != DownloadProblem.none) {
      await _dropPart(id, part);
      return stop;
    }
    if (total != null && bytes < total) return DownloadProblem.network;
    await part.rename(finalFile.path);
    _entries[id] = _entries[id]!.copyWith(
      status: DownloadStatus.done,
      bytes: bytes,
      total: bytes,
      problem: DownloadProblem.none,
    );
    await _save();
    _changed();
    return DownloadProblem.none;
  }

  /// Deletes a part that will not be resumed, and counts its bytes as gone.
  Future<void> _dropPart(String id, File part) async {
    if (await part.exists()) await part.delete();
    final e = _entries[id];
    if (e != null) _entries[id] = e.copyWith(bytes: 0);
  }

  static bool _audioType(String type) =>
      type.startsWith('audio/') ||
      type.startsWith('application/octet-stream') ||
      type.startsWith('binary/octet-stream') ||
      type.startsWith('video/mp4'); // some hosts label M4A this way

  /// The whole file's size from Content-Range (206) or Content-Length (200).
  static int? _total(http.StreamedResponse res, int have) {
    final range = res.headers['content-range'];
    if (res.statusCode == 206 && range != null) {
      final slash = range.lastIndexOf('/');
      final n = slash < 0 ? null : int.tryParse(range.substring(slash + 1));
      if (n != null) return n;
    }
    final len = res.contentLength;
    return len == null ? null : len + (res.statusCode == 206 ? have : 0);
  }

  /// Progress is announced at most twice a second, and saved with it.
  void _progress() {
    _progressDirty = true;
    _progressTimer ??= Timer(const Duration(milliseconds: 500), () {
      _progressTimer = null;
      if (!_progressDirty) return;
      _progressDirty = false;
      _changed();
    });
  }

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> _saving = Future.value();

  /// Writes the index; writes are queued one after another (each replaces the file through a rename).
  Future<void> _save() => _saving = _saving.then((_) => _write()).catchError((Object e) {
    debugPrint('Could not save the downloads index: $e');
  });

  Future<void> _write() async {
    final tmp = File('${_index.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'limit': _limit ?? 0,
        'entries': [for (final e in _entries.values) e.toJson()],
      }),
    );
    await tmp.rename(_index.path);
  }

  @visibleForTesting
  String? get downloadingNow => _current;

  @visibleForTesting
  Future<void> idle() async {
    while (_pumping) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }
}

/// A file name for a recording id: its UTF-8 bytes in hex (ids are at most 100 characters).
String fileNameFor(String id) => utf8.encode(id).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
