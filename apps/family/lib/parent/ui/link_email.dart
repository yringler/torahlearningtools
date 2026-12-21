// Owner: package B. Linking a parent email (04 §5.5): address and device name → emailed code → linked. A code that
// was sent and not yet typed brings the code step back, even after the system closed the app while the parent read
// the email.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/parent_auth.dart';
import 'common.dart';
import 'format.dart';

/// The copy of 04 §5.1 step 3.
const String parentEmailPitch =
    'Get a code by email if you forget the PIN, and an email whenever it changes. We use it for nothing else.';

/// The two steps of linking. [onLinked] after the code is confirmed; [onSkip] (when given) shows a Skip button.
class LinkEmailView extends StatefulWidget {
  const LinkEmailView({super.key, required this.auth, required this.onLinked, this.onSkip, this.title});

  final ParentAuth auth;
  final ValueChanged<LinkedEmail> onLinked;
  final VoidCallback? onSkip;
  final String? title;

  @override
  State<LinkEmailView> createState() => _LinkEmailViewState();
}

class _LinkEmailViewState extends State<LinkEmailView> {
  final _email = TextEditingController();
  final _label = TextEditingController();
  final _code = TextEditingController();
  bool _codeStage = false;
  bool _busy = false;

  /// Until the stored pending code was looked up, so the address form doesn't flash before the code step.
  bool _resuming = true;
  String? _error;
  String? _sentTo;

  @override
  void initState() {
    super.initState();
    unawaited(_resume());
  }

  Future<void> _resume() async {
    PendingCode? pending;
    try {
      pending = await widget.auth.pendingEmailLink();
    } catch (_) {
      pending = null;
    }
    if (!mounted) return;
    setState(() {
      _resuming = false;
      if (pending != null) {
        _codeStage = true;
        _sentTo = pending.sentTo;
      }
    });
  }

  /// Back to the address form; the old code is forgotten so it doesn't come back on the next launch.
  Future<void> _restart() async {
    setState(() => _busy = true);
    await widget.auth.cancelEmailVerification();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _codeStage = false;
      _error = null;
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _label.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!looksLikeEmail(email)) {
      setState(() => _error = 'Type the parent’s email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final label = _label.text.trim();
      final sent = await widget.auth.startEmailVerification(email, deviceLabel: label.isEmpty ? null : label);
      if (!mounted) return;
      setState(() {
        _codeStage = true;
        _sentTo = sent.sentTo;
        _code.clear();
      });
    } catch (e) {
      if (mounted) setState(() => _error = describeAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'Type the 6 digits from the email.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final linked = await widget.auth.confirmEmailCode(code);
      if (mounted) widget.onLinked(linked);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeAuthError(e);
        if (e is CodeExpired) _codeStage = false;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skip = widget.onSkip == null
        ? null
        : TextButton(
            key: const ValueKey('email-skip'),
            onPressed: _busy ? null : widget.onSkip,
            child: const Text('Skip'),
          );
    if (_resuming) return const Center(child: CircularProgressIndicator());
    if (!_codeStage) {
      return PaddedColumn(
        children: [
          Text(widget.title ?? 'Add a parent email (recommended)', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 12),
          const Text(parentEmailPitch),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey('email-address'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Parent email', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('email-label'),
            controller: _label,
            inputFormatters: [LengthLimitingTextInputFormatter(40)],
            decoration: const InputDecoration(
              labelText: 'Name of this device (optional)',
              hintText: 'e.g. Yossi’s tablet',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _send(),
          ),
          if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
          const SizedBox(height: 20),
          FilledButton(
            key: const ValueKey('email-send'),
            onPressed: _busy ? null : _send,
            child: const Text('Email me a code'),
          ),
          ?skip,
        ],
      );
    }
    return PaddedColumn(
      children: [
        Text('Type the code', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 12),
        Text(
          'We emailed a 6-digit code to ${_sentTo ?? 'that address'}. Only the newest code works. '
          'It’s fine to leave the app to read it: this screen will be here when you come back.',
        ),
        const SizedBox(height: 20),
        TextField(
          key: const ValueKey('email-code'),
          controller: _code,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
          decoration: const InputDecoration(labelText: '6-digit code', border: OutlineInputBorder()),
          style: const TextStyle(fontSize: 24, letterSpacing: 6),
          onSubmitted: (_) => _confirm(),
        ),
        if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
        const SizedBox(height: 20),
        FilledButton(
          key: const ValueKey('email-confirm'),
          onPressed: _busy ? null : _confirm,
          child: const Text('Link this email'),
        ),
        TextButton(
          key: const ValueKey('email-restart'),
          onPressed: _busy ? null : _restart,
          child: const Text('Change the address or send a new code'),
        ),
        ?skip,
      ],
    );
  }
}
