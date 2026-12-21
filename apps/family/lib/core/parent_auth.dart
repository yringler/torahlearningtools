// FROZEN in step 0 (docs/family-app/03-plan.md §2.4): the interfaces of docs/family-app/04-parent-auth.md §7.4,
// plus ParentAuthEvent, ParentSession and ParentGate. Ask the integrator to change it.

import 'package:flutter/widgets.dart';

/// Outcome of a PIN check.
sealed class PinCheck {
  const PinCheck();
}

class PinOk extends PinCheck {
  const PinOk();
}

class PinWrong extends PinCheck {
  const PinWrong({required this.wrongInARow, this.waitBeforeNext});
  final int wrongInARow;

  /// null: the next try may come at once (tries 1–4).
  final Duration? waitBeforeNext;
}

class PinThrottled extends PinCheck {
  const PinThrottled({required this.retryAfter});
  final Duration retryAfter;
}

/// Errors from the email/server part.
sealed class ParentAuthError implements Exception {
  const ParentAuthError();

  @override
  String toString() => runtimeType.toString();
}

/// Offline, server down, or email features off.
class Unavailable extends ParentAuthError {
  const Unavailable();
}

/// 502 email_failed: nothing was changed.
class EmailNotSent extends ParentAuthError {
  const EmailNotSent();
}

class InvalidCode extends ParentAuthError {
  const InvalidCode({this.attemptsLeft});
  final int? attemptsLeft;
}

/// Expired, superseded or too many tries: ask again.
class CodeExpired extends ParentAuthError {
  const CodeExpired();
}

class RateLimited extends ParentAuthError {
  const RateLimited({this.retryAfter});
  final Duration? retryAfter;
}

/// No email, or the server no longer knows this device.
class NotLinked extends ParentAuthError {
  const NotLinked();
}

/// Switch off, or no email.
class RecoveryNotAllowed extends ParentAuthError {
  const RecoveryNotAllowed();
}

class LinkedEmail {
  const LinkedEmail({required this.masked, required this.label, required this.recoveryAllowed});

  /// e.g. "y•••@gmail.com".
  final String masked;
  final String label;
  final bool recoveryAllowed;
}

class CodeSent {
  const CodeSent({required this.sentTo, required this.expiresIn});

  /// Masked address.
  final String sentTo;
  final Duration expiresIn;
}

/// An emailed code that is still waiting to be typed. Kept in storage so the code step comes back after the parent
/// left the app to read the email and the system closed it.
class PendingCode {
  const PendingCode({required this.sentTo, required this.expiresAt});

  /// Masked address.
  final String sentTo;
  final DateTime expiresAt;
}

/// Opaque to callers; valid 15 min.
class RecoveryGrant {
  const RecoveryGrant({required this.grantedAt});
  final DateTime grantedAt;
}

abstract class ParentAuth {
  /// Local PIN. All of these work offline.
  Future<bool> isPinSet();

  /// Also cancels a pending recovery on PinOk.
  Future<PinCheck> verifyPin(String pin);

  /// Only when !isPinSet(); throws StateError otherwise.
  Future<void> setInitialPin(String pin);

  /// Re-checks currentPin; when an email is linked, sends the notice first (needs a connection).
  /// Throws EmailNotSent / Unavailable and leaves the old PIN in place.
  Future<void> changePin({required String currentPin, required String newPin});
  bool isWeakPin(String pin);

  /// Email link.
  bool get emailFeaturesEnabled;

  /// Local; cheap.
  Future<LinkedEmail?> linkedEmail();

  /// GET /device; on 401 clears the link (NotLinked).
  Future<void> refreshLink();
  Future<CodeSent> startEmailVerification(String email, {String? deviceLabel});
  Future<LinkedEmail> confirmEmailCode(String code);

  /// The link started by startEmailVerification while its code can still be typed (survives an app restart);
  /// null once confirmed, cancelled, refused as expired, or past its expiry.
  Future<PendingCode?> pendingEmailLink();

  /// Forgets the pending link (the parent wants another address or a new code).
  Future<void> cancelEmailVerification();

  /// Works offline (pending server delete).
  Future<void> unlinkEmail({required String currentPin});
  Future<void> setRecoveryAllowed(bool allowed, {required String currentPin});

  /// Forgot PIN. linked && recoveryAllowed && emailFeaturesEnabled.
  Future<bool> canRecoverByEmail();
  Future<CodeSent> startRecovery();
  Future<RecoveryGrant> confirmRecoveryCode(String code);

  /// Resume after the app was killed: a code was asked for and confirmRecoveryCode would still take one.
  Future<PendingCode?> pendingRecoveryCode();

  /// Resume after the app was killed.
  Future<RecoveryGrant?> pendingRecoveryGrant();
  Future<void> setPinWithGrant(RecoveryGrant grant, String newPin);

  /// Wrong-guess notices are sent by the implementation itself from verifyPin.
  /// For the local log.
  Stream<ParentAuthEvent> get events;
}

/// Server half, mirrored from apps/baalpeh/shared/api.ts (FAMILY section).
abstract class FamilyApi {
  Future<CodeSent> linkStart({
    required String email,
    required String installId,
    required String platform,
    required String label,
  });
  Future<({String deviceId, String token})> linkConfirm({
    required String email,
    required String installId,
    required String code,
  });
  Future<CodeSent> recoverStart(String token, {String? tz});
  Future<void> recoverConfirm(String token, String code, {String? tz});
  Future<void> notice(String token, String kind, {String? tz, Map<String, Object?>? detail});
  Future<({String sentTo, String label, DateTime linkedAt})> device(String token);
  Future<void> deleteDevice(String token);
}

/// Events for the change log (04 §7.3). Emitted by ParentAuth.events.
sealed class ParentAuthEvent {
  const ParentAuthEvent(this.at);
  final DateTime at;
}

final class PinSet extends ParentAuthEvent {
  const PinSet(super.at);
}

final class PinChanged extends ParentAuthEvent {
  const PinChanged(super.at);
}

final class PinResetByEmail extends ParentAuthEvent {
  const PinResetByEmail(super.at);
}

final class EmailLinked extends ParentAuthEvent {
  const EmailLinked(super.at, {required this.masked});
  final String masked;
}

final class EmailRemoved extends ParentAuthEvent {
  const EmailRemoved(super.at, {required this.pendingServerDelete});
  final bool pendingServerDelete;
}

final class RecoverySwitched extends ParentAuthEvent {
  const RecoverySwitched(super.at, {required this.allowed});
  final bool allowed;
}

final class WrongPinStreak extends ParentAuthEvent {
  const WrongPinStreak(super.at, {required this.wrongInARow});
  final int wrongInARow;
}

/// Unlocked state of the parent area (04 §7.4 last paragraph). Re-locks on leave, background, 5 min idle.
abstract interface class ParentSession {
  bool get unlocked;
  Stream<bool> get changes;

  /// After PinOk.
  void unlockedNow();
  void lock();

  /// User input; resets the idle timer.
  void touch();
}

/// Shows the PIN pad (with Forgot PIN) over the current screen; true when PinOk. Used by the shell for
/// links out, "add 15 minutes" and parentNeeded. Does NOT open the parent area.
abstract interface class ParentGate {
  Future<bool> unlock(BuildContext context, {required String reason});
}
