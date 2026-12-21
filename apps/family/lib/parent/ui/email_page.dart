// Owner: package B. Parent area → Parent email (04 §5.5–5.7): link, change, remove, and the reset-by-email switch.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../auth/local_parent_auth.dart';
import '../../core/parent_auth.dart';
import 'common.dart';
import 'format.dart';
import 'link_email.dart';
import 'pin_screens.dart';

class ParentEmailPage extends StatefulWidget {
  const ParentEmailPage({super.key, required this.auth});

  final ParentAuth auth;

  @override
  State<ParentEmailPage> createState() => _ParentEmailPageState();
}

class _ParentEmailPageState extends State<ParentEmailPage> {
  bool _loading = true;
  LinkedEmail? _linked;
  bool _linking = false;
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load(refresh: true));
  }

  Future<void> _load({bool refresh = false}) async {
    var linked = await widget.auth.linkedEmail();
    if (refresh && linked != null) {
      try {
        await widget.auth.refreshLink();
        linked = await widget.auth.linkedEmail();
      } on NotLinked {
        linked = null;
        _say('Our server no longer knows this device’s email. You can add it again.', error: true);
      } catch (_) {
        // Offline: show what we have.
      }
    }
    // A code emailed before the app was closed: back to typing it.
    final pending = linked == null && refresh ? await widget.auth.pendingEmailLink() : null;
    if (!mounted) return;
    setState(() {
      _linked = linked;
      _loading = false;
      if (pending != null) _linking = true;
    });
  }

  void _say(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = text;
      _messageIsError = error;
    });
  }

  /// Asks the PIN, runs [action] with it, reports a wrong PIN. True when [action] ran without error.
  Future<bool> _withPin(String title, Future<void> Function(String pin) action) async {
    final pin = await askCurrentPin(context, title: title);
    if (pin == null || !mounted) return false;
    setState(() => _busy = true);
    try {
      await action(pin);
      return true;
    } on CurrentPinRejected catch (e) {
      _say(describeRejectedPin(e.check), error: true);
    } catch (e) {
      _say(describeAuthError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  Future<void> _remove({bool thenLink = false}) async {
    if (!thenLink) {
      final sure = await showDialog<bool>(
        context: context,
        // In the parent area's own navigator, so it goes when the area locks.
        useRootNavigator: false,
        builder: (context) => AlertDialog(
          title: const Text('Remove the parent email?'),
          content: const Text(
            'Forgot PIN will then mean reinstalling the app, and no more notice emails. We delete the email '
            'from our server.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            TextButton(
              key: const ValueKey('email-remove-confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    final ok = await _withPin('Remove the parent email', (pin) => widget.auth.unlinkEmail(currentPin: pin));
    if (!ok) return;
    await _load();
    final pending = await _hasPendingDelete();
    _say(
      pending
          ? 'Removed from this device. We’ll remove it from our server next time you’re online.'
          : 'The parent email was removed.',
    );
    if (thenLink && mounted) setState(() => _linking = true);
  }

  /// Whether the last unlink is still waiting for the server (only LocalParentAuth knows).
  Future<bool> _hasPendingDelete() async {
    final auth = widget.auth;
    if (auth is! LocalParentAuth) return false;
    return auth.hasPendingUnlink();
  }

  Future<void> _setRecovery(bool allowed) async {
    final ok = await _withPin(
      allowed ? 'Turn on PIN reset by email' : 'Turn off PIN reset by email',
      (pin) => widget.auth.setRecoveryAllowed(allowed, currentPin: pin),
    );
    if (ok) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final linked = _linked;
    final Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (!widget.auth.emailFeaturesEnabled) {
      body = const PaddedColumn(children: [Text('Parent email isn’t available in this version of the app.')]);
    } else if (_linking) {
      body = LinkEmailView(
        auth: widget.auth,
        title: 'Add a parent email',
        onLinked: (l) {
          setState(() {
            _linking = false;
            _linked = l;
          });
          _say('The parent email is linked.');
        },
        onSkip: () => setState(() => _linking = false),
      );
    } else if (linked == null) {
      body = PaddedColumn(
        children: [
          const Text('No parent email is linked to this device.'),
          const SizedBox(height: 8),
          const Text(parentEmailPitch),
          if (_message != null) ...[
            const SizedBox(height: 12),
            _messageIsError ? ErrorText(_message!) : Text(_message!),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: const ValueKey('email-add'),
            onPressed: () => setState(() {
              _linking = true;
              _message = null;
            }),
            child: const Text('Add a parent email'),
          ),
        ],
      );
    } else {
      body = ListView(
        children: [
          ListTile(
            key: const ValueKey('email-linked'),
            title: Text('Notices go to ${linked.masked}'),
            subtitle: Text('This device: ${linked.label}'),
          ),
          SwitchListTile(
            key: const ValueKey('email-recovery'),
            title: const Text('Allow PIN reset by email'),
            subtitle: const Text(
              'Turn this off if a child can read this inbox. Notice emails still go out when the PIN changes.',
            ),
            value: linked.recoveryAllowed,
            onChanged: _busy ? null : _setRecovery,
          ),
          if (_message != null) ListTile(title: _messageIsError ? ErrorText(_message!) : Text(_message!)),
          ListTile(
            key: const ValueKey('email-change'),
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Change email'),
            onTap: _busy ? null : () => _remove(thenLink: true),
          ),
          ListTile(
            key: const ValueKey('email-remove'),
            leading: const Icon(Icons.delete_outline),
            title: const Text('Remove email'),
            subtitle: const Text('Deletes it from our server too.'),
            onTap: _busy ? null : _remove,
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Parent email')),
      body: SafeArea(child: body),
    );
  }
}
