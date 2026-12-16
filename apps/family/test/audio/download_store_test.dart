import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tlt_family/audio/download_store.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/contract.dart';

import 'audio_fakes.dart';

/// Serves [bodies] by URL, honouring `Range: bytes=N-` unless [ignoreRange].
class _Server extends http.BaseClient {
  _Server(this.bodies, {this.type = 'audio/mpeg', this.ignoreRange = false, this.cutAfter, this.lengths = true});

  final Map<String, List<int>> bodies;
  final String type;
  final bool ignoreRange;

  /// Whether to send Content-Length (and so let the store know the size up front).
  final bool lengths;

  /// When set, `send` waits for it before answering.
  Completer<void>? gate;

  /// When true, the body never arrives (a stalled connection).
  bool stall = false;

  /// Fail the stream after this many bytes (once).
  int? cutAfter;
  final List<String> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final range = request.headers['Range'];
    requests.add('${request.url}${range == null ? '' : ' $range'}');
    await gate?.future;
    final body = bodies[request.url.toString()];
    if (body == null) return http.StreamedResponse(const Stream.empty(), 404);
    var from = 0;
    if (range != null && !ignoreRange) from = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
    if (from >= body.length) return http.StreamedResponse(const Stream.empty(), 416);
    if (stall) return http.StreamedResponse(StreamController<List<int>>().stream, 200, headers: {'content-type': type});
    final rest = body.sublist(from);
    final cut = cutAfter;
    cutAfter = null;
    final stream = cut == null
        ? Stream.value(rest)
        : Stream<List<int>>.fromIterable([rest.sublist(0, cut)]).asyncExpand(
            (c) => Stream<List<int>>.multi((m) {
              m.add(c);
              m.addError(const SocketException('cut'));
              m.close();
            }),
          );
    return http.StreamedResponse(
      stream,
      from > 0 ? 206 : 200,
      contentLength: lengths ? rest.length : null,
      headers: {'content-type': type, if (from > 0) 'content-range': 'bytes $from-${body.length - 1}/${body.length}'},
    );
  }
}

const _url = 'https://chassidus.torahlearningtools.com/a/1.mp3';
final _body = List<int>.generate(5000, (i) => i % 251);

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('downloads_test'));
  tearDown(() async => dir.delete(recursive: true));

  Future<FileDownloadStore> open(http.Client client) async {
    final s = FileDownloadStore(dir, client: client, idleTimeout: const Duration(milliseconds: 200));
    await s.load();
    return s;
  }

  test('downloads a file, marks it done, and keeps it across a reload', () async {
    final server = _Server({_url: _body});
    final s = await open(server);
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    final e = s.entries.single;
    expect(e.status, DownloadStatus.done);
    expect(e.progress, 1);
    expect(await s.fileFor('1')!.readAsBytes(), _body);
    expect(s.usedBytes, 5000);

    final again = await open(server);
    expect(again.entries.single.status, DownloadStatus.done);
    expect(again.fileFor('1'), isNotNull);
  });

  test('enqueueing a done or queued recording again does nothing', () async {
    final server = _Server({_url: _body});
    final s = await open(server);
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    expect(server.requests, hasLength(1));
  });

  test('a cut-off download resumes with a Range request from the same URL', () async {
    final server = _Server({_url: _body}, cutAfter: 1200);
    final s = await open(server);
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    expect(s.entries.single.status, DownloadStatus.failed);
    expect(s.entries.single.bytes, 1200);

    await s.enqueue(ToolId.shiurim, track('1')); // "Try again"
    await s.idle();
    expect(server.requests.last, '$_url bytes=1200-');
    expect(s.entries.single.status, DownloadStatus.done);
    expect(await s.fileFor('1')!.readAsBytes(), _body);
  });

  test('a server that ignores the range starts over', () async {
    final server = _Server({_url: _body}, cutAfter: 1000, ignoreRange: true);
    final s = await open(server);
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    expect(await s.fileFor('1')!.readAsBytes(), _body);
  });

  test('a partial file from another URL is not resumed', () async {
    final other = 'https://media.heichalapp.com/1.mp3';
    final t = AudioTrack(id: '1', title: 't', sources: [Uri.parse(_url), Uri.parse(other)]);
    final server = _Server({_url: _body}, cutAfter: 1000);
    final s = await open(server);
    await s.enqueue(ToolId.shiurim, t);
    await s.idle();
    // The first URL was cut off, the second answered 404: failed, the part from the first kept.
    expect(s.entries.single.status, DownloadStatus.failed);
    expect(server.requests, [_url, other]);
  });

  test('the next source is tried when the first is not there', () async {
    final first = 'https://media.heichalapp.com/missing.mp3';
    final t = AudioTrack(id: '1', title: 't', sources: [Uri.parse(first), Uri.parse(_url)]);
    final s = await open(_Server({_url: _body}));
    await s.enqueue(ToolId.shiurim, t);
    await s.idle();
    expect(s.entries.single.status, DownloadStatus.done);
    expect(s.entries.single.source, _url);
  });

  test('refuses hosts the app does not fetch from, and non-audio answers', () async {
    final s = await open(
      _Server({
        'https://evil.example/a/1.mp3': _body,
        'https://chassidus.torahlearningtools.com/a/2.mp3': _body,
      }, type: 'text/html'),
    );
    await s.enqueue(ToolId.shiurim, track('1', host: 'evil.example'));
    await s.idle();
    expect(s.entries.single.problem, DownloadProblem.host);

    await s.enqueue(ToolId.shiurim, track('2'));
    await s.idle();
    expect(s.entries.firstWhere((e) => e.id == '2').problem, DownloadProblem.notAudio);
  });

  test('the storage limit refuses new downloads once reached', () async {
    final s = await open(_Server({_url: _body, 'https://chassidus.torahlearningtools.com/a/2.mp3': _body}));
    await s.setStorageLimit(6000);
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    expect(s.entries.single.status, DownloadStatus.done);
    // 5000 of 6000 used: the next one is refused once its size is known, and leaves nothing behind.
    await s.enqueue(ToolId.shiurim, track('2'));
    await s.idle();
    final two = s.entries.firstWhere((e) => e.id == '2');
    expect(two.problem, DownloadProblem.full);
    expect(s.usedBytes, 5000);
    // Now full: refused outright.
    await s.setStorageLimit(5000);
    await s.enqueue(ToolId.shiurim, track('3'));
    expect(s.entries.firstWhere((e) => e.id == '3').problem, DownloadProblem.full);

    final again = await open(_Server({}));
    expect(again.storageLimit, 5000);
    await again.setStorageLimit(null);
    expect((await open(_Server({}))).storageLimit, isNull);
  });

  test('the storage limit holds while a file of unknown size arrives', () async {
    final s = await open(_Server({_url: _body}, lengths: false));
    await s.setStorageLimit(4000);
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    expect(s.entries.single.problem, DownloadProblem.full);
    expect(s.usedBytes, 0);
    expect(dir.listSync().whereType<File>().where((f) => f.path.endsWith('.part')), isEmpty);
  });

  test('a download removed while its request starts does not come back', () async {
    final server = _Server({_url: _body})..gate = Completer<void>();
    final s = await open(server);
    await s.enqueue(ToolId.shiurim, track('1'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await s.remove('1');
    server.gate!.complete();
    await s.idle();
    expect(s.entries, isEmpty);
    expect(dir.listSync().whereType<File>().where((f) => !f.path.endsWith('index.json')), isEmpty);
  });

  test('a part that is already complete starts over instead of failing on 416', () async {
    final server = _Server({_url: _body}, cutAfter: 1000);
    final s = await open(server);
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    // Make the part whole, as if the app died before renaming it.
    final part = File('${dir.path}/${fileNameFor('1')}.part');
    await part.writeAsBytes(_body);
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    expect(s.entries.single.status, DownloadStatus.done);
    expect(await s.fileFor('1')!.readAsBytes(), _body);
    expect(server.requests.last, _url);
  });

  test('a stalled download fails as a network problem and the queue moves on', () async {
    final server = _Server({_url: _body, 'https://chassidus.torahlearningtools.com/a/2.mp3': _body})..stall = true;
    final s = await open(server);
    await s.enqueue(ToolId.shiurim, track('1'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    server.stall = false;
    await s.enqueue(ToolId.shiurim, track('2'));
    await s.idle();
    expect(s.entries.firstWhere((e) => e.id == '1').problem, DownloadProblem.network);
    expect(s.entries.firstWhere((e) => e.id == '2').status, DownloadStatus.done);
  });

  test('remove and removeAll delete the files', () async {
    final s = await open(_Server({_url: _body, 'https://chassidus.torahlearningtools.com/a/2.mp3': _body}));
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.enqueue(ToolId.shiurim, track('2'));
    await s.idle();
    final f1 = s.fileFor('1')!;
    await s.remove('1');
    expect(await f1.exists(), isFalse);
    expect(s.entries.map((e) => e.id), ['2']);
    await s.removeAll();
    expect(s.entries, isEmpty);
    expect(dir.listSync().whereType<File>().map((f) => f.uri.pathSegments.last), ['index.json']);
  });

  test('a finished file that disappeared is dropped on load', () async {
    final s = await open(_Server({_url: _body}));
    await s.enqueue(ToolId.shiurim, track('1'));
    await s.idle();
    await s.fileFor('1')!.delete();
    expect((await open(_Server({}))).entries, isEmpty);
  });

  test('an unreadable index starts empty', () async {
    await File('${dir.path}/index.json').writeAsString('{not json');
    expect((await open(_Server({}))).entries, isEmpty);
    expect(jsonDecode(await File('${dir.path}/index.json').readAsString()), isA<Map<String, Object?>>());
  });

  test('file names are the id in hex', () {
    expect(fileNameFor('h-7'), '682d37');
  });
}
