// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed
// (§2.8).

import 'package:flutter/widgets.dart';

import '../core/parent_auth.dart';

/// The PIN pad over the current screen (big digits, the throttle countdown, Forgot PIN).
class PinPadGate implements ParentGate {
  PinPadGate(this.auth, this.session);

  final ParentAuth auth;
  final ParentSession session;

  @override
  Future<bool> unlock(BuildContext context, {required String reason}) =>
      throw UnimplementedError('PinPadGate.unlock (step-0 stub)');
}
