// Owner: package B. Forgot PIN (04 §5.4): an emailed code when an email is linked and reset-by-email is on;
// otherwise the reinstall text.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/parent_auth.dart';
import 'common.dart';
import 'format.dart';
import 'pin_screens.dart';

/// Pops true once a new PIN is stored (the parent is then treated as unlocked), false or null otherwise.
class ForgotPinScreen extends StatefulWidget {
  const ForgotPinScreen({super.key, required this.auth, this.resumeGrant, this.resumeCode});

  final ParentAuth auth;

  /// A code emailed before the app was closed: go straight to typing it.
  final PendingCode? resumeCode;

  /// A grant from before the app was killed: go straight to choosing the new PIN.
  final RecoveryGrant? resumeGrant;

  @override
  State<ForgotPinScreen> createState() => _ForgotPinScreenState();
}

enum _Stage { loading, reinstall, offer, code, newPin }

class _ForgotPinScreenState extends State<ForgotPinScreen> {
  _Stage _stage = _Stage.loading;
  LinkedEmail? _linked;
  RecoveryGrant? _grant;
  String? _error;
  String? _info;
  bool _busy = false;
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.resumeGrant != null) {
      _grant = widget.resumeGrant;
      _stage = _Stage.newPin;
    } else if (widget.resumeCode != null) {
      _stage = _Stage.code;
      _info = 'We emailed a 6-digit code to ${widget.resumeCode!.sentTo}. Type the newest one here.';
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final can = await widget.auth.canRecoverByEmail();
    final linked = can ? await widget.auth.linkedEmail() : null;
    if (!mounted) return;
    setState(() {
      _linked = linked;
      _stage = can && linked != null ? _Stage.offer : _Stage.reinstall;
    });
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sent = await widget.auth.startRecovery();
      if (!mounted) return;
      setState(() {
        _stage = _Stage.code;
        _info =
            'We emailed a 6-digit code to ${sent.sentTo}. It works for ${sent.expiresIn.inMinutes} minutes. '
            'It’s fine to leave the app to read it: this screen will be here when you come back.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = describeAuthError(e));
      if (e is RecoveryNotAllowed || e is NotLinked) setState(() => _stage = _Stage.reinstall);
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
      final grant = await widget.auth.confirmRecoveryCode(code);
      if (!mounted) return;
      setState(() {
        _grant = grant;
        _stage = _Stage.newPin;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeAuthError(e);
        if (e is CodeExpired) _stage = _Stage.offer;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget body;
    switch (_stage) {
      case _Stage.loading:
        body = const Center(child: CircularProgressIndicator());
      case _Stage.reinstall:
        body = PaddedColumn(
          children: [
            Text('Forgot the PIN?', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 16),
            if (_error != null) ...[ErrorText(_error!), const SizedBox(height: 12)],
            const Text(
              'To reset the PIN, delete this app and install it again. That clears the app’s settings, time limits '
              'and the progress kept on this device. By Heart progress is kept in the By Heart account.',
              key: ValueKey('forgot-reinstall'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Next time, add a parent email in the parent area: then a code by email can reset the PIN and keep '
              'everything.',
            ),
          ],
        );
      case _Stage.offer:
        body = PaddedColumn(
          children: [
            Text('Forgot the PIN?', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 16),
            Text('Email a code to ${_linked?.masked ?? 'the parent email'}?', key: const ValueKey('forgot-offer')),
            const SizedBox(height: 8),
            const Text('The email also tells you that someone asked to reset the PIN on this device.'),
            if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
            const SizedBox(height: 20),
            FilledButton(
              key: const ValueKey('forgot-send'),
              onPressed: _busy ? null : _send,
              child: const Text('Email me a code'),
            ),
            TextButton(
              key: const ValueKey('forgot-have-code'),
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _stage = _Stage.code;
                      _error = null;
                      _info = 'Type the newest code we emailed you.';
                    }),
              child: const Text('I already have a code'),
            ),
          ],
        );
      case _Stage.code:
        body = PaddedColumn(
          children: [
            Text('Type the code', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 12),
            if (_info != null) Text(_info!),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('forgot-code'),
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
              key: const ValueKey('forgot-confirm'),
              onPressed: _busy ? null : _confirm,
              child: const Text('Continue'),
            ),
            TextButton(onPressed: _busy ? null : _send, child: const Text('Send a new code')),
          ],
        );
      case _Stage.newPin:
        body = NewPinFlow(
          isWeak: widget.auth.isWeakPin,
          title: 'Choose a new parent PIN',
          onChosen: (pin) async {
            await widget.auth.setPinWithGrant(_grant!, pin);
            if (context.mounted) Navigator.of(context).pop(true);
          },
          errorText: (e) => e is CodeExpired
              ? 'More than 15 minutes passed since the code. Start again with a new code.'
              : describeAuthError(e),
        );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Forgot PIN')),
      body: SafeArea(child: body),
    );
  }
}
