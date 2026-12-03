// Owner: package B (docs/family-app/03-plan.md §4.B(c)). The class name and constructor are fixed (§2.8).

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/parent_auth.dart';

/// A response the app can't act on: a 400 `bad_request` (validation), a 413, or another unexpected status. Not a
/// [ParentAuthError] (that hierarchy is sealed in core and has no "bad request"); the UI shows a generic message.
class FamilyApiException implements Exception {
  const FamilyApiException(this.status, this.code);
  final int status;
  final String? code;

  @override
  String toString() => 'FamilyApiException($status, $code)';
}

/// FamilyApi over HTTPS: JSON, `Authorization: Bearer`, a 10 s timeout, no cookies. Mirrors the FAMILY section of
/// apps/baalpeh/shared/api.ts by hand. Errors map per docs/family-app/02-technical.md §5.4:
/// network or timeout → [Unavailable]; 401 → [NotLinked]; 429 → [RateLimited]; 502 `email_failed` → [EmailNotSent];
/// 400 `invalid_code` → [InvalidCode]; 400 `code_expired` → [CodeExpired]; other 5xx, a 404 (routes not deployed)
/// or an unreadable 2xx body (a captive portal) → [Unavailable]; anything else → [FamilyApiException].
///
/// Cookies: package:http never stores or sends cookies, and no Cookie header is ever set here.
class HttpFamilyApi implements FamilyApi {
  HttpFamilyApi(this.client, this.base);

  final http.Client client;

  /// e.g. https://byheart.torahlearningtools.com/api/family/v1 (config.familyApiBase).
  final Uri base;

  static const Duration timeout = Duration(seconds: 10);

  Uri _url(String path) {
    final b = base.toString();
    return Uri.parse('${b.endsWith('/') ? b.substring(0, b.length - 1) : b}$path');
  }

  Map<String, String> _headers({String? token, bool body = false}) => {
    'Accept': 'application/json',
    if (body) 'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<http.Response> _send(String method, String path, {String? token, Map<String, Object?>? json}) async {
    final req = http.Request(method, _url(path));
    req.headers.addAll(_headers(token: token, body: json != null));
    if (json != null) req.body = jsonEncode(json);
    req.followRedirects = false;
    final http.Response res;
    try {
      res = await http.Response.fromStream(await client.send(req).timeout(timeout)).timeout(timeout);
    } on TimeoutException {
      throw const Unavailable();
    } on http.ClientException {
      throw const Unavailable();
    } on Exception {
      // SocketException, HandshakeException and the like.
      throw const Unavailable();
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return res;
    throw _error(res);
  }

  static Exception _error(http.Response res) {
    Map<String, Object?>? body;
    try {
      final j = jsonDecode(res.body);
      if (j is Map<String, Object?>) body = j;
    } catch (_) {}
    final code = body?['error'] is String ? body!['error'] as String : null;
    int? intField(String k) => body?[k] is num ? (body![k] as num).toInt() : null;
    final s = res.statusCode;
    if (s == 401) return const NotLinked();
    if (s == 429) {
      final sec = intField('retryAfterSec') ?? int.tryParse(res.headers['retry-after'] ?? '');
      return RateLimited(retryAfter: sec == null ? null : Duration(seconds: sec));
    }
    if (s == 502 && code == 'email_failed') return const EmailNotSent();
    if (s == 400 && code == 'invalid_code') return InvalidCode(attemptsLeft: intField('attemptsLeft'));
    if (s == 400 && code == 'code_expired') return const CodeExpired();
    if (s >= 500 || s == 404 || s == 408) return const Unavailable();
    return FamilyApiException(s, code);
  }

  static Map<String, Object?> _json(http.Response res) {
    try {
      final j = jsonDecode(res.body);
      if (j is Map<String, Object?>) return j;
    } catch (_) {}
    throw const Unavailable();
  }

  static String _str(Map<String, Object?> j, String k) {
    final v = j[k];
    if (v is String) return v;
    throw const Unavailable();
  }

  static CodeSent _codeSent(http.Response res) {
    final j = _json(res);
    final sec = j['expiresInSec'];
    return CodeSent(
      sentTo: _str(j, 'sentTo'),
      expiresIn: Duration(seconds: sec is num ? sec.toInt() : 15 * 60),
    );
  }

  @override
  Future<CodeSent> linkStart({
    required String email,
    required String installId,
    required String platform,
    required String label,
  }) async => _codeSent(
    await _send(
      'POST',
      '/link/start',
      json: {'email': email, 'installId': installId, 'platform': platform, 'label': label},
    ),
  );

  @override
  Future<({String deviceId, String token})> linkConfirm({
    required String email,
    required String installId,
    required String code,
  }) async {
    final j = _json(await _send('POST', '/link/confirm', json: {'email': email, 'installId': installId, 'code': code}));
    return (deviceId: _str(j, 'deviceId'), token: _str(j, 'token'));
  }

  @override
  Future<CodeSent> recoverStart(String token, {String? tz}) async =>
      _codeSent(await _send('POST', '/recover/start', token: token, json: {'tz': ?tz}));

  @override
  Future<void> recoverConfirm(String token, String code, {String? tz}) async {
    await _send('POST', '/recover/confirm', token: token, json: {'code': code, 'tz': ?tz});
  }

  @override
  Future<void> notice(String token, String kind, {String? tz, Map<String, Object?>? detail}) async {
    await _send('POST', '/notices', token: token, json: {'kind': kind, 'tz': ?tz, 'detail': ?detail});
  }

  @override
  Future<({String sentTo, String label, DateTime linkedAt})> device(String token) async {
    final j = _json(await _send('GET', '/device', token: token));
    final at = j['linkedAt'];
    if (at is! num) throw const Unavailable();
    return (
      sentTo: _str(j, 'sentTo'),
      label: _str(j, 'label'),
      linkedAt: DateTime.fromMillisecondsSinceEpoch(at.toInt(), isUtc: true).toLocal(),
    );
  }

  @override
  Future<void> deleteDevice(String token) async {
    await _send('DELETE', '/device', token: token);
  }
}
