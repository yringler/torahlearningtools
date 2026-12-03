// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B(c)). The class name and constructor are fixed
// (§2.8).

import 'package:http/http.dart' as http;

import '../core/parent_auth.dart';

/// FamilyApi over HTTPS: JSON, `Authorization: Bearer`, a 10 s timeout, no cookies. Mirrors the FAMILY section of
/// apps/baalpeh/shared/api.ts by hand. Errors map per docs/family-app/02-technical.md §5.4.
class HttpFamilyApi implements FamilyApi {
  HttpFamilyApi(this.client, this.base);

  final http.Client client;

  /// e.g. https://byheart.torahlearningtools.com/api/family/v1 (config.familyApiBase).
  final Uri base;

  @override
  Future<CodeSent> linkStart({
    required String email,
    required String installId,
    required String platform,
    required String label,
  }) => throw UnimplementedError('HttpFamilyApi.linkStart (step-0 stub)');

  @override
  Future<({String deviceId, String token})> linkConfirm({
    required String email,
    required String installId,
    required String code,
  }) => throw UnimplementedError('HttpFamilyApi.linkConfirm (step-0 stub)');

  @override
  Future<CodeSent> recoverStart(String token, {String? tz}) =>
      throw UnimplementedError('HttpFamilyApi.recoverStart (step-0 stub)');

  @override
  Future<void> recoverConfirm(String token, String code, {String? tz}) =>
      throw UnimplementedError('HttpFamilyApi.recoverConfirm (step-0 stub)');

  @override
  Future<void> notice(String token, String kind, {String? tz, Map<String, Object?>? detail}) =>
      throw UnimplementedError('HttpFamilyApi.notice (step-0 stub)');

  @override
  Future<({String sentTo, String label, DateTime linkedAt})> device(String token) =>
      throw UnimplementedError('HttpFamilyApi.device (step-0 stub)');

  @override
  Future<void> deleteDevice(String token) => throw UnimplementedError('HttpFamilyApi.deleteDevice (step-0 stub)');
}
