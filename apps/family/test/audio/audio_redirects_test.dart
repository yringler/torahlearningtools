import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tlt_family/audio/audio_redirects.dart';

/// Answers each URL from [routes] (a redirect or a file); anything else is a 404. Records every request.
class _Routes extends http.BaseClient {
  _Routes(this.routes);

  final Map<String, http.StreamedResponse> routes;
  final List<String> requests = [];
  final List<bool> followed = [];
  final List<String?> ranges = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request.url.toString());
    followed.add((request as http.Request).followRedirects);
    ranges.add(request.headers['Range']);
    return routes[request.url.toString()] ?? http.StreamedResponse(const Stream.empty(), 404);
  }
}

http.StreamedResponse _redirect(String location) =>
    http.StreamedResponse(const Stream.empty(), 302, headers: {'location': location});

http.StreamedResponse _file() => http.StreamedResponse(Stream.value([1, 2, 3]), 200);

void main() {
  test('a megaphone redirect to its CDN host is followed by hand, and the final URL is returned', () async {
    final client = _Routes({
      'https://traffic.megaphone.fm/A.mp3': _redirect('https://dcs-cached.megaphone.fm/A.mp3?x=1'),
      'https://dcs-cached.megaphone.fm/A.mp3?x=1': _file(),
    });
    final got = await sendAudioRequest(client, Uri.parse('https://traffic.megaphone.fm/A.mp3'));
    expect(got.url, Uri.parse('https://dcs-cached.megaphone.fm/A.mp3?x=1'));
    expect(got.response.statusCode, 200);
    expect(client.followed, everyElement(isFalse), reason: 'every hop is sent with redirects off');
    expect(client.requests, hasLength(2));
  });

  test('a relative Location is resolved against the hop it came from', () async {
    final client = _Routes({
      'https://anchor.fm/s/x.m4a': _redirect('/cdn/y.m4a'),
      'https://anchor.fm/cdn/y.m4a': _file(),
    });
    final got = await sendAudioRequest(client, Uri.parse('https://anchor.fm/s/x.m4a'));
    expect(got.url.toString(), 'https://anchor.fm/cdn/y.m4a');
  });

  test('a hop to a host off the list is refused before it is fetched', () async {
    final client = _Routes({'https://anchor.fm/x.m4a': _redirect('https://evil.example/x.m4a')});
    await expectLater(
      sendAudioRequest(client, Uri.parse('https://anchor.fm/x.m4a')),
      throwsA(isA<AudioRedirectException>()),
    );
    expect(client.requests, ['https://anchor.fm/x.m4a'], reason: 'evil.example is never requested');
  });

  test('a hop over http, or with user info, is refused', () async {
    for (final location in ['http://dcs-cached.megaphone.fm/x.mp3', 'https://u@dcs-cached.megaphone.fm/x.mp3']) {
      final client = _Routes({'https://traffic.megaphone.fm/x.mp3': _redirect(location)});
      await expectLater(
        sendAudioRequest(client, Uri.parse('https://traffic.megaphone.fm/x.mp3')),
        throwsA(isA<AudioRedirectException>()),
        reason: location,
      );
      expect(client.requests, hasLength(1), reason: location);
    }
  });

  test('more than five redirects are refused', () async {
    final client = _Routes({
      for (var i = 0; i < 8; i++) 'https://anchor.fm/hop$i': _redirect('https://anchor.fm/hop${i + 1}'),
    });
    await expectLater(
      sendAudioRequest(client, Uri.parse('https://anchor.fm/hop0')),
      throwsA(isA<AudioRedirectException>()),
    );
    expect(client.requests, hasLength(6), reason: 'the start and five redirects; the sixth hop is not sent');
  });

  test('a start URL that is not an audio host is never requested', () async {
    final client = _Routes({});
    await expectLater(
      sendAudioRequest(client, Uri.parse('https://example.com/x.mp3')),
      throwsA(isA<AudioRedirectException>()),
    );
    expect(client.requests, isEmpty);
  });

  test('the headers (a Range) are sent on every hop', () async {
    final client = _Routes({
      'https://anchor.fm/a': _redirect('https://dcs-cached.megaphone.fm/a'),
      'https://dcs-cached.megaphone.fm/a': _file(),
    });
    await sendAudioRequest(client, Uri.parse('https://anchor.fm/a'), headers: {'Range': 'bytes=5-'});
    expect(client.ranges, ['bytes=5-', 'bytes=5-']);
  });
}
