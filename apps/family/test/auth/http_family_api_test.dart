import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tlt_family/auth/http_family_api.dart';
import 'package:tlt_family/core/parent_auth.dart';

final _base = Uri.parse('https://byheart.torahlearningtools.com/api/family/v1');

/// Records each request and answers with [respond].
class _Server {
  _Server(this.respond);
  final Future<http.Response> Function(http.Request) respond;
  final List<http.Request> requests = [];

  HttpFamilyApi api() => HttpFamilyApi(
    MockClient((req) {
      requests.add(req);
      return respond(req);
    }),
    _base,
  );
}

http.Response _json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

Map<String, Object?> _body(http.Request r) => jsonDecode(r.body) as Map<String, Object?>;

void main() {
  group('request shapes (apps/baalpeh/shared/api.ts FAMILY)', () {
    test('POST /link/start: FamilyLinkStartBody → FamilyCodeSentResponse, no auth', () async {
      final s = _Server((_) async => _json({'ok': true, 'sentTo': 'p•••@example.com', 'expiresInSec': 900}));
      final sent = await s.api().linkStart(email: 'p@example.com', installId: 'iid', platform: 'ios', label: 'Tablet');
      final r = s.requests.single;
      expect(r.method, 'POST');
      expect(r.url.toString(), '$_base/link/start');
      expect(r.headers['content-type'], startsWith('application/json'));
      expect(r.headers['accept'], 'application/json');
      expect(r.headers.containsKey('authorization'), isFalse);
      expect(_body(r), {'email': 'p@example.com', 'installId': 'iid', 'platform': 'ios', 'label': 'Tablet'});
      expect(sent.sentTo, 'p•••@example.com');
      expect(sent.expiresIn, const Duration(minutes: 15));
    });

    test('POST /link/confirm: FamilyLinkConfirmBody → FamilyLinkConfirmResponse', () async {
      final s = _Server((_) async => _json({'deviceId': 'd1', 'token': 'secret', 'email': 'p@example.com'}));
      final r = await s.api().linkConfirm(email: 'p@example.com', installId: 'iid', code: '123456');
      expect(s.requests.single.url.path, '/api/family/v1/link/confirm');
      expect(_body(s.requests.single), {'email': 'p@example.com', 'installId': 'iid', 'code': '123456'});
      expect(r.deviceId, 'd1');
      expect(r.token, 'secret');
    });

    test('POST /recover/start with bearer and tz; tz left out when null', () async {
      final s = _Server((_) async => _json({'ok': true, 'sentTo': 'p•••@example.com', 'expiresInSec': 600}));
      final api = s.api();
      final sent = await api.recoverStart('tok', tz: 'Etc/GMT-2');
      await api.recoverStart('tok');
      expect(s.requests[0].url.path, '/api/family/v1/recover/start');
      expect(s.requests[0].headers['authorization'], 'Bearer tok');
      expect(_body(s.requests[0]), {'tz': 'Etc/GMT-2'});
      expect(_body(s.requests[1]), <String, Object?>{});
      expect(sent.expiresIn, const Duration(minutes: 10));
    });

    test('POST /recover/confirm', () async {
      final s = _Server((_) async => _json({'ok': true}));
      await s.api().recoverConfirm('tok', '654321', tz: 'UTC');
      expect(s.requests.single.url.path, '/api/family/v1/recover/confirm');
      expect(s.requests.single.headers['authorization'], 'Bearer tok');
      expect(_body(s.requests.single), {'code': '654321', 'tz': 'UTC'});
    });

    test('POST /notices', () async {
      final s = _Server((_) async => _json({'ok': true}));
      final api = s.api();
      await api.notice('tok', 'pin_changed', tz: 'UTC');
      await api.notice('tok', 'pin_guessing', detail: {'wrongTries': 10});
      expect(s.requests[0].url.path, '/api/family/v1/notices');
      expect(_body(s.requests[0]), {'kind': 'pin_changed', 'tz': 'UTC'});
      expect(_body(s.requests[1]), {
        'kind': 'pin_guessing',
        'detail': {'wrongTries': 10},
      });
    });

    test('GET /device', () async {
      final s = _Server(
        (_) async =>
            _json({'deviceId': 'd1', 'sentTo': 'p•••@example.com', 'label': 'Tablet', 'linkedAt': 1700000000000}),
      );
      final d = await s.api().device('tok');
      final r = s.requests.single;
      expect(r.method, 'GET');
      expect(r.url.path, '/api/family/v1/device');
      expect(r.headers['authorization'], 'Bearer tok');
      expect(r.body, isEmpty);
      expect(d.sentTo, 'p•••@example.com');
      expect(d.label, 'Tablet');
      expect(d.linkedAt.millisecondsSinceEpoch, 1700000000000);
    });

    test('DELETE /device → 204', () async {
      final s = _Server((_) async => http.Response('', 204));
      await s.api().deleteDevice('tok');
      expect(s.requests.single.method, 'DELETE');
      expect(s.requests.single.url.path, '/api/family/v1/device');
      expect(s.requests.single.headers['authorization'], 'Bearer tok');
    });

    test('a base with a trailing slash', () async {
      final reqs = <http.Request>[];
      final api = HttpFamilyApi(
        MockClient((r) async {
          reqs.add(r);
          return http.Response('', 204);
        }),
        Uri.parse('$_base/'),
      );
      await api.deleteDevice('t');
      expect(reqs.single.url.path, '/api/family/v1/device');
    });

    test('never sends a cookie', () async {
      final s = _Server(
        (r) async => r.url.path.endsWith('/device') && r.method == 'GET'
            ? _json({'deviceId': 'd', 'sentTo': 's', 'label': 'l', 'linkedAt': 0}, 200, {'set-cookie': 'a=b'})
            : _json({'ok': true, 'sentTo': 's', 'expiresInSec': 900, 'deviceId': 'd', 'token': 't'}),
      );
      final api = s.api();
      await api.device('tok');
      await api.linkStart(email: 'e@x.co', installId: 'i', platform: 'android', label: 'l');
      await api.linkConfirm(email: 'e@x.co', installId: 'i', code: '1');
      await api.recoverStart('tok');
      await api.recoverConfirm('tok', '1');
      await api.notice('tok', 'pin_changed');
      for (final r in s.requests) {
        expect(r.headers.keys.map((k) => k.toLowerCase()), isNot(contains('cookie')));
      }
    });
  });

  group('error mapping (02 §5.4)', () {
    Future<Object> errorFor(http.Response res, {String route = 'notice'}) async {
      final api = _Server((_) async => res).api();
      try {
        switch (route) {
          case 'notice':
            await api.notice('tok', 'pin_changed');
          case 'confirm':
            await api.recoverConfirm('tok', '1');
        }
      } catch (e) {
        return e;
      }
      fail('no error');
    }

    test('401 → NotLinked', () async {
      expect(await errorFor(_json({'error': 'unauthorized', 'message': 'x'}, 401)), isA<NotLinked>());
    });

    test('429 → RateLimited with retryAfterSec', () async {
      final e = await errorFor(_json({'error': 'rate_limited', 'message': 'x', 'retryAfterSec': 120}, 429));
      expect(e, isA<RateLimited>().having((e) => e.retryAfter, 'retryAfter', const Duration(minutes: 2)));
      final e2 = await errorFor(http.Response('', 429, headers: {'retry-after': '30'}));
      expect(e2, isA<RateLimited>().having((e) => e.retryAfter, 'retryAfter', const Duration(seconds: 30)));
    });

    test('502 email_failed → EmailNotSent; other 5xx → Unavailable', () async {
      expect(await errorFor(_json({'error': 'email_failed', 'message': 'x'}, 502)), isA<EmailNotSent>());
      expect(await errorFor(http.Response('Bad gateway', 502)), isA<Unavailable>());
      expect(await errorFor(_json({'error': 'server_error', 'message': 'x'}, 500)), isA<Unavailable>());
    });

    test('400 invalid_code / code_expired / bad_request', () async {
      expect(
        await errorFor(_json({'error': 'invalid_code', 'message': 'x', 'attemptsLeft': 2}, 400), route: 'confirm'),
        isA<InvalidCode>().having((e) => e.attemptsLeft, 'attemptsLeft', 2),
      );
      expect(
        await errorFor(_json({'error': 'code_expired', 'message': 'x'}, 400), route: 'confirm'),
        isA<CodeExpired>(),
      );
      expect(
        await errorFor(_json({'error': 'bad_request', 'message': 'x'}, 400)),
        isA<FamilyApiException>().having((e) => e.code, 'code', 'bad_request'),
      );
    });

    test('404 (routes not deployed) → Unavailable', () async {
      expect(await errorFor(http.Response('Not found', 404)), isA<Unavailable>());
    });

    test('network error and timeout → Unavailable', () async {
      final api = HttpFamilyApi(MockClient((_) async => throw const SocketException('down')), _base);
      await expectLater(api.notice('t', 'pin_changed'), throwsA(isA<Unavailable>()));
      final api2 = HttpFamilyApi(MockClient((_) async => throw http.ClientException('x')), _base);
      await expectLater(api2.deleteDevice('t'), throwsA(isA<Unavailable>()));
    });

    test('the 10 s timeout', () {
      fakeAsync((async) {
        final api = HttpFamilyApi(MockClient((_) => Completer<http.Response>().future), _base);
        Object? error;
        api.deleteDevice('t').catchError((Object e) => error = e);
        async.elapse(const Duration(seconds: 9));
        expect(error, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(error, isA<Unavailable>());
      });
    });

    test('an unreadable 200 (captive portal) → Unavailable', () async {
      final api = _Server((_) async => http.Response('<html>Sign in to Wi-Fi</html>', 200)).api();
      await expectLater(api.device('t'), throwsA(isA<Unavailable>()));
      await expectLater(
        api.linkStart(email: 'e', installId: 'i', platform: 'ios', label: 'l'),
        throwsA(isA<Unavailable>()),
      );
    });
  });
}
