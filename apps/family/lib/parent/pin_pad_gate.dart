// Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed (§2.8).

import 'package:material_ui/material_ui.dart';

import '../core/parent_auth.dart';
import 'ui/pin_screens.dart';

/// The PIN pad over the current screen (big digits, the throttle countdown, Forgot PIN). True on PinOk, or after
/// the PIN was reset by email. It does not unlock the parent area: the shell calls [ParentSession.unlockedNow]
/// itself when the gate was for the Parents button.
class PinPadGate implements ParentGate {
  PinPadGate(this.auth, this.session);

  final ParentAuth auth;
  final ParentSession session;

  @override
  Future<bool> unlock(BuildContext context, {required String reason}) async {
    final ok = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PinGateScreen(auth: auth, reason: reason),
      ),
    );
    return ok ?? false;
  }
}
