// The real HttpFamilyApi against a local `wrangler dev` of apps/baalpeh (docs/family-app/03-plan.md §6 step 4b).
// Runs only with TLT_FAMILY_API (the base URL, e.g. http://localhost:8787/api/family/v1) and TLT_FAMILY_LOG (the
// file wrangler's output goes to: with no RESEND_API_KEY the Worker prints every email there, codes included).
// A normal `flutter test` skips it. See README.md.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tlt_family/auth/http_family_api.dart';
import 'package:tlt_family/auth/local_parent_auth.dart' show tzForOffset;
import 'package:tlt_family/core/parent_auth.dart';

void main() {
  final base = Platform.environment['TLT_FAMILY_API'];
  final logPath = Platform.environment['TLT_FAMILY_LOG'];
  final skip = base == null || logPath == null ? 'set TLT_FAMILY_API and TLT_FAMILY_LOG' : false;

  /// The log from byte [from] on.
  String logSince(int from) => utf8.decode(File(logPath!).readAsBytesSync().sublist(from), allowMalformed: true);

  /// The newest 6-digit code in an email to [email] since [from] bytes into the log.
  Future<String> codeFor(String email, int from) async {
    for (var i = 0; i < 50; i++) {
      final log = logSince(from);
      final at = log.lastIndexOf('to=$email ');
      if (at >= 0) {
        final m = RegExp(r'\b(\d{6})\b').firstMatch(log.substring(at));
        if (m != null) return m[1]!;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('no code for $email in the log');
  }

  int logSize() => File(logPath!).lengthSync();

  test('link → confirm → device → recover → notices → delete → 401', () async {
    final client = http.Client();
    final api = HttpFamilyApi(client, Uri.parse(base!));
    final rnd = Random();
    final email = 'family-e2e-${rnd.nextInt(1 << 30)}@example.com';
    final installId = _uuid(rnd);
    final tz = tzForOffset(const Duration(hours: 2));

    var mark = logSize();
    final sent = await api.linkStart(email: email, installId: installId, platform: 'android', label: 'E2E tablet');
    expect(sent.sentTo, startsWith('f'));
    expect(sent.sentTo, endsWith('@example.com'));
    expect(sent.expiresIn, const Duration(minutes: 15));
    final code = await codeFor(email, mark);

    // A wrong code first.
    final wrong = code == '000000' ? '111111' : '000000';
    await expectLater(
      api.linkConfirm(email: email, installId: installId, code: wrong),
      throwsA(isA<InvalidCode>().having((e) => e.attemptsLeft, 'attemptsLeft', 4)),
    );
    final link = await api.linkConfirm(email: email, installId: installId, code: code);
    expect(link.token, isNotEmpty);
    expect(link.deviceId, isNotEmpty);

    final device = await api.device(link.token);
    expect(device.label, 'E2E tablet');
    expect(device.sentTo, sent.sentTo);
    expect(DateTime.now().difference(device.linkedAt).inMinutes.abs(), lessThan(5));

    mark = logSize();
    final rec = await api.recoverStart(link.token, tz: tz);
    expect(rec.sentTo, sent.sentTo);
    final rcode = await codeFor(email, mark);
    await api.recoverConfirm(link.token, rcode, tz: tz);
    await expectLater(api.recoverConfirm(link.token, rcode, tz: tz), throwsA(isA<CodeExpired>()));

    mark = logSize();
    await api.notice(link.token, 'pin_changed', tz: tz);
    await api.notice(link.token, 'pin_guessing', tz: tz, detail: {'wrongTries': 5});
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final notices = logSince(mark);
    expect(notices, contains('Your parent PIN was changed'));
    expect(notices, contains('(UTC+2)'));

    await api.deleteDevice(link.token);
    await expectLater(api.device(link.token), throwsA(isA<NotLinked>()));
    await expectLater(api.notice(link.token, 'pin_changed'), throwsA(isA<NotLinked>()));
    client.close();
  }, skip: skip);
}

String _uuid(Random r) {
  String hex(int n) => List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
}
