// Owner: package B. PIN screens built on PinPad: checking the PIN (with the throttle countdown and Forgot PIN),
// choosing a new PIN twice, and collecting the current PIN for a sensitive action.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/parent_auth.dart';
import 'forgot_pin.dart';
import 'format.dart';
import 'pin_pad.dart';

/// Checks the PIN with [ParentAuth.verifyPin]. Shows the wait after wrong tries as a countdown, and Forgot PIN
/// (when [showForgot]). Calls [onUnlocked] on PinOk, or after a PIN reset by email.
class PinCheckView extends StatefulWidget {
  const PinCheckView({
    super.key,
    required this.auth,
    required this.onUnlocked,
    this.title = 'Parent PIN',
    this.reason,
    this.showForgot = true,
  });

  final ParentAuth auth;
  final VoidCallback onUnlocked;
  final String title;

  /// Why the PIN is asked, shown until something else needs the space.
  final String? reason;
  final bool showForgot;

  @override
  State<PinCheckView> createState() => _PinCheckViewState();
}

class _PinCheckViewState extends State<PinCheckView> {
  String? _message;
  bool _isError = false;
  bool _busy = false;
  int _reset = 0;
  Duration? _waitLeft;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _message = widget.reason;
    unawaited(_resumeRecovery());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// 04 §5.4: if the app was killed after the code was confirmed, go straight to choosing the new PIN; if it was
  /// killed while the parent read the code email, go straight to typing the code.
  Future<void> _resumeRecovery() async {
    if (!widget.showForgot) return;
    final grant = await widget.auth.pendingRecoveryGrant();
    final code = grant == null ? await widget.auth.pendingRecoveryCode() : null;
    if ((grant == null && code == null) || !mounted) return;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ForgotPinScreen(auth: widget.auth, resumeGrant: grant, resumeCode: code),
      ),
    );
    if (ok == true && mounted) widget.onUnlocked();
  }

  /// Counted down by the timer itself (one step per second), so it also runs under a test's fake clock.
  void _startWait(Duration d) {
    _timer?.cancel();
    setState(() => _waitLeft = Duration(seconds: (d.inMilliseconds + 999) ~/ 1000));
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final left = (_waitLeft ?? Duration.zero) - const Duration(seconds: 1);
      if (left <= Duration.zero) {
        _timer?.cancel();
        setState(() {
          _waitLeft = null;
          _message = 'Try again.';
          _isError = false;
        });
      } else {
        setState(() => _waitLeft = left);
      }
    });
  }

  Future<void> _check(String pin) async {
    setState(() => _busy = true);
    final r = await widget.auth.verifyPin(pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _reset++;
    });
    switch (r) {
      case PinOk():
        widget.onUnlocked();
      case PinWrong(:final wrongInARow, :final waitBeforeNext):
        setState(() {
          _isError = true;
          _message = waitBeforeNext == null
              ? 'Wrong PIN.'
              : 'Wrong PIN ($wrongInARow times in a row). Wait ${formatWait(waitBeforeNext)}.';
        });
        if (waitBeforeNext != null) _startWait(waitBeforeNext);
      case PinThrottled(:final retryAfter):
        setState(() {
          _isError = true;
          _message = 'Too many wrong tries. Wait ${formatWait(retryAfter)}.';
        });
        _startWait(retryAfter);
    }
  }

  Future<void> _forgot() async {
    final ok = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => ForgotPinScreen(auth: widget.auth)));
    if (ok == true && mounted) widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) {
    final left = _waitLeft;
    final waiting = left != null;
    final msg = waiting ? '${_message ?? ''}\n${formatCountdown(left)}' : _message;
    return PinPad(
      title: widget.title,
      message: msg,
      messageIsError: _isError,
      enabled: !_busy && !waiting,
      resetKey: _reset,
      onCompleted: _check,
      footer: widget.showForgot
          ? TextButton(key: const ValueKey('forgot-pin'), onPressed: _forgot, child: const Text('Forgot PIN?'))
          : null,
    );
  }
}

/// The full-screen PIN check used by PinPadGate. Pops true on success, false on close.
class PinGateScreen extends StatelessWidget {
  const PinGateScreen({super.key, required this.auth, required this.reason});

  final ParentAuth auth;
  final String reason;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('pin-gate-close'),
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: SafeArea(
        child: PinCheckView(auth: auth, reason: reason, onUnlocked: () => Navigator.of(context).pop(true)),
      ),
    );
  }
}

/// Choosing a PIN: type it, then again. Weak PINs (04 §5.1) are refused. [onChosen] stores it; when it throws,
/// [errorText] says why and the parent starts again.
class NewPinFlow extends StatefulWidget {
  const NewPinFlow({
    super.key,
    required this.isWeak,
    required this.onChosen,
    this.title = 'Choose a 4-digit parent PIN',
    this.hint = 'Children shouldn’t be able to guess it.',
    this.errorText = describeAuthError,
  });

  final bool Function(String) isWeak;
  final Future<void> Function(String pin) onChosen;
  final String title;
  final String hint;
  final String Function(Object error) errorText;

  @override
  State<NewPinFlow> createState() => _NewPinFlowState();
}

class _NewPinFlowState extends State<NewPinFlow> {
  String? _first;
  String? _message;
  bool _isError = false;
  bool _busy = false;
  int _reset = 0;

  @override
  void initState() {
    super.initState();
    _message = widget.hint;
  }

  Future<void> _done(String pin) async {
    final first = _first;
    if (first == null) {
      if (widget.isWeak(pin)) {
        setState(() {
          _reset++;
          _isError = true;
          _message = 'That PIN is too easy to guess (like 1234 or 0000). Choose another.';
        });
        return;
      }
      setState(() {
        _first = pin;
        _reset++;
        _isError = false;
        _message = null;
      });
      return;
    }
    if (pin != first) {
      setState(() {
        _first = null;
        _reset++;
        _isError = true;
        _message = 'The two PINs didn’t match. Choose again.';
      });
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.onChosen(pin);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _first = null;
        _reset++;
        _isError = true;
        _message = widget.errorText(e);
      });
      return;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PinPad(
          title: _first == null ? widget.title : 'Type the same PIN again',
          message: _message,
          messageIsError: _isError,
          enabled: !_busy,
          resetKey: _reset,
          onCompleted: _done,
        ),
        if (_busy) const Positioned.fill(child: Center(child: CircularProgressIndicator())),
      ],
    );
  }
}

/// Asks for the current PIN before a sensitive action. Returns the digits (not checked here: the ParentAuth call
/// re-checks them), or null when closed.
Future<String?> askCurrentPin(BuildContext context, {required String title}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (context) => Scaffold(
        appBar: AppBar(),
        body: SafeArea(
          child: PinPad(
            title: title,
            message: 'Enter your parent PIN.',
            onCompleted: (pin) => Navigator.of(context).pop(pin),
          ),
        ),
      ),
    ),
  );
}

/// The message for a [PinCheck] that wasn't PinOk.
String describeRejectedPin(PinCheck c) => switch (c) {
  PinWrong(:final waitBeforeNext) =>
    waitBeforeNext == null ? 'Wrong PIN.' : 'Wrong PIN. Wait ${formatWait(waitBeforeNext)} before trying again.',
  PinThrottled(:final retryAfter) => 'Too many wrong tries. Wait ${formatWait(retryAfter)}.',
  PinOk() => '',
};
