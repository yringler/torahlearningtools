// Owner: package B (docs/family-app/03-plan.md §4.B). The class name and constructor are fixed (§2.8).
// Implemented in step 0 because it is trivial: used when emailFeaturesEnabled is false.

import '../core/parent_auth.dart';

/// A FamilyApi that always throws [Unavailable].
class OfflineFamilyApi implements FamilyApi {
  const OfflineFamilyApi();

  @override
  Future<CodeSent> linkStart({
    required String email,
    required String installId,
    required String platform,
    required String label,
  }) async => throw const Unavailable();

  @override
  Future<({String deviceId, String token})> linkConfirm({
    required String email,
    required String installId,
    required String code,
  }) async => throw const Unavailable();

  @override
  Future<CodeSent> recoverStart(String token, {String? tz}) async => throw const Unavailable();

  @override
  Future<void> recoverConfirm(String token, String code, {String? tz}) async => throw const Unavailable();

  @override
  Future<void> notice(String token, String kind, {String? tz, Map<String, Object?>? detail}) async =>
      throw const Unavailable();

  @override
  Future<({String sentTo, String label, DateTime linkedAt})> device(String token) async => throw const Unavailable();

  @override
  Future<void> deleteDevice(String token) async => throw const Unavailable();
}
