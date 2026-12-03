// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B(a)). The class name and the open(...) signature
// are fixed (§2.8).

import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/parent_auth.dart';
import '../core/time.dart';

/// ParentAuth per docs/family-app/04-parent-auth.md §5 and §7: the PIN (PBKDF2 in Isolate.run), the throttle, the
/// email link, recovery and notices, on top of [FamilyApi].
class LocalParentAuth implements ParentAuth {
  LocalParentAuth._({
    required this.secure,
    required this.prefs,
    required this.api,
    required this.emailFeaturesEnabled,
    required this.clock,
  });

  /// Opens the store. Does the fresh-install wipe first: when the prefs flag `family.v1.installed` is missing,
  /// deletes every secure-storage key, makes a new installId, then sets the flag. Nothing may read secure storage
  /// before this returns.
  static Future<LocalParentAuth> open({
    required FlutterSecureStorage secure,
    required SharedPreferencesAsync prefs,
    required FamilyApi api,
    required bool emailFeaturesEnabled,
    required TimeSource clock,
  }) async {
    // Step-0 stub: no wipe yet.
    return LocalParentAuth._(
      secure: secure,
      prefs: prefs,
      api: api,
      emailFeaturesEnabled: emailFeaturesEnabled,
      clock: clock,
    );
  }

  final FlutterSecureStorage secure;
  final SharedPreferencesAsync prefs;
  final FamilyApi api;
  final TimeSource clock;

  @override
  final bool emailFeaturesEnabled;

  static Never _stub(String name) => throw UnimplementedError('LocalParentAuth.$name (step-0 stub)');

  @override
  Future<bool> isPinSet() => _stub('isPinSet');

  @override
  Future<PinCheck> verifyPin(String pin) => _stub('verifyPin');

  @override
  Future<void> setInitialPin(String pin) => _stub('setInitialPin');

  @override
  Future<void> changePin({required String currentPin, required String newPin}) => _stub('changePin');

  @override
  bool isWeakPin(String pin) => _stub('isWeakPin');

  @override
  Future<LinkedEmail?> linkedEmail() => _stub('linkedEmail');

  @override
  Future<void> refreshLink() => _stub('refreshLink');

  @override
  Future<CodeSent> startEmailVerification(String email, {String? deviceLabel}) => _stub('startEmailVerification');

  @override
  Future<LinkedEmail> confirmEmailCode(String code) => _stub('confirmEmailCode');

  @override
  Future<void> unlinkEmail({required String currentPin}) => _stub('unlinkEmail');

  @override
  Future<void> setRecoveryAllowed(bool allowed, {required String currentPin}) => _stub('setRecoveryAllowed');

  @override
  Future<bool> canRecoverByEmail() => _stub('canRecoverByEmail');

  @override
  Future<CodeSent> startRecovery() => _stub('startRecovery');

  @override
  Future<RecoveryGrant> confirmRecoveryCode(String code) => _stub('confirmRecoveryCode');

  @override
  Future<RecoveryGrant?> pendingRecoveryGrant() => _stub('pendingRecoveryGrant');

  @override
  Future<void> setPinWithGrant(RecoveryGrant grant, String newPin) => _stub('setPinWithGrant');

  @override
  Stream<ParentAuthEvent> get events => _stub('events');
}
