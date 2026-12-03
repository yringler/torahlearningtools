import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tlt_family/config.dart';
import 'package:tlt_family/time/server_clock.dart';
import 'package:tlt_family/time/system_time_source.dart';

void main() {
  test('HEAD our server and parse Date', () async {
    final reqs = <http.Request>[];
    final clock = ServerClock(
      MockClient((r) async {
        reqs.add(r);
        return http.Response('', 200, headers: {'date': 'Thu, 03 Dec 2026 10:00:00 GMT'});
      }),
    );
    expect(await clock.serverNow(), DateTime.utc(2026, 12, 3, 10));
    expect(reqs.single.method, 'HEAD');
    expect(reqs.single.url.toString(), serverClockUrl);
  });

  test('null without Date, on a bad Date, or on a network error', () async {
    expect(await ServerClock(MockClient((_) async => http.Response('', 200))).serverNow(), isNull);
    expect(
      await ServerClock(MockClient((_) async => http.Response('', 200, headers: {'date': 'yesterday'}))).serverNow(),
      isNull,
    );
    expect(await ServerClock(MockClient((_) async => throw const SocketException('x'))).serverNow(), isNull);
  });

  test('SystemTimeSource: monotonic moves forward', () async {
    final s = SystemTimeSource();
    final a = s.monotonic();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(s.monotonic(), greaterThan(a));
    expect(s.wallNow().difference(DateTime.now()).inSeconds.abs(), lessThan(2));
  });
}
