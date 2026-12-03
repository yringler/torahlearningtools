// Owner: package B. Change PIN (04 §5.3): the current PIN again, then the new one twice. With an email linked the
// notice goes out first; if it can't, the old PIN stays.

import 'package:material_ui/material_ui.dart';

import '../../auth/local_parent_auth.dart';
import '../../core/parent_auth.dart';
import 'format.dart';
import 'pin_pad.dart';
import 'pin_screens.dart';

class ChangePinPage extends StatefulWidget {
  const ChangePinPage({super.key, required this.auth});

  final ParentAuth auth;

  @override
  State<ChangePinPage> createState() => _ChangePinPageState();
}

class _ChangePinPageState extends State<ChangePinPage> {
  String? _current;
  String? _message;
  bool _linked = false;

  @override
  void initState() {
    super.initState();
    widget.auth.linkedEmail().then((l) {
      if (mounted) setState(() => _linked = l != null);
    });
  }

  String _error(Object e) {
    if (e is CurrentPinRejected) {
      // Back to the current-PIN step.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _current = null;
            _message = describeRejectedPin(e.check);
          });
        }
      });
      return describeRejectedPin(e.check);
    }
    if (e is EmailNotSent) return 'We couldn’t send the notice email, so the PIN wasn’t changed.';
    if (e is Unavailable) return 'Connect to the internet to change the PIN. We email you whenever it changes.';
    return describeAuthError(e);
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_current == null) {
      body = PinPad(
        title: 'Enter your current PIN',
        message: _message ?? (_linked ? 'We’ll email you that the PIN changed.' : null),
        messageIsError: _message != null,
        resetKey: _message,
        onCompleted: (pin) => setState(() {
          _current = pin;
          _message = null;
        }),
      );
    } else {
      body = NewPinFlow(
        key: ValueKey(_current),
        isWeak: widget.auth.isWeakPin,
        title: 'Choose the new PIN',
        hint: '',
        errorText: _error,
        onChosen: (pin) async {
          await widget.auth.changePin(currentPin: _current!, newPin: pin);
          if (!context.mounted) return;
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('PIN changed')));
          Navigator.of(context).pop(true);
        },
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Change PIN')),
      body: SafeArea(child: body),
    );
  }
}
