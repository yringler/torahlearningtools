// Owner: package B (docs/family-app/03-plan.md §4.B(b), 05-open-mode.md §3). The class name and constructor are fixed
// (§2.10): the shell (package A) shows it.

import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/settings.dart';
import '../services.dart';
import 'parental_log.dart';
import 'ui/adult_check.dart';
import 'ui/common.dart';
import 'ui/link_email.dart';
import 'ui/pin_screens.dart';

/// Turning parental controls on: adult check → PIN (or the stored PIN) → optional parent email → tools → done. Calls
/// [onDone] after saving mode child with setupDone: true and logging parental_on.
///
/// If a PIN already exists (the app was closed in the middle of setup, or parental controls were turned off before),
/// the PIN step asks for that PIN instead of choosing one, so nobody can finish someone else's setup. The email step is
/// skipped when the email features are off, when an email is already linked, or when our server can't be reached.
///
/// If a link code was emailed and not yet typed (the parent left the app to read it and the system closed the app),
/// the flow skips the adult check, asks for the PIN, and goes straight back to typing the code.
class SetupFlow extends StatefulWidget {
  const SetupFlow({super.key, required this.services, required this.onDone, this.random});

  final Services services;
  final VoidCallback onDone;

  /// For the adult-check question (tests pass a seeded one).
  final Random? random;

  @override
  State<SetupFlow> createState() => _SetupFlowState();
}

enum _Step { adult, pin, checkingNetwork, email, tools }

class _SetupFlowState extends State<SetupFlow> {
  _Step _step = _Step.adult;
  bool? _pinAlreadySet;

  /// A link code is waiting to be typed: after the PIN, go straight to the email step.
  bool _resumeEmail = false;
  late Map<ToolId, bool> _enabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final s = widget.services.settings.current;
    _enabled = {for (final t in catalog) t.id: s.isEnabled(t.id)};
    unawaited(_load());
  }

  Future<void> _load() async {
    final auth = widget.services.auth;
    final pinSet = await auth.isPinSet();
    // A pending code only exists after this device's PIN was entered, so the adult check adds nothing; the PIN is
    // still asked, because the parent area's rule is that leaving the app locks it.
    final pending = pinSet && auth.emailFeaturesEnabled && await auth.linkedEmail() == null
        ? await auth.pendingEmailLink()
        : null;
    if (!mounted) return;
    setState(() {
      _pinAlreadySet = pinSet;
      if (pending != null && _step == _Step.adult) {
        _resumeEmail = true;
        _step = _Step.pin;
      }
    });
  }

  Future<void> _afterPin() async {
    if (_resumeEmail) {
      setState(() => _step = _Step.email);
      return;
    }
    final auth = widget.services.auth;
    if (!auth.emailFeaturesEnabled || await auth.linkedEmail() != null) {
      if (mounted) setState(() => _step = _Step.tools);
      return;
    }
    setState(() => _step = _Step.checkingNetwork);
    final online = await widget.services.serverClock.serverNow() != null;
    if (mounted) setState(() => _step = online ? _Step.email : _Step.tools);
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    final store = widget.services.settings;
    final before = store.current;
    var s = before;
    for (final t in catalog) {
      s = s.withTool(t.id, s.tool(t.id).copyWith(enabled: _enabled[t.id]));
    }
    await store.save(s.copyWith(setupDone: true, mode: FamilyMode.child));
    if (before.mode != FamilyMode.child) await logParentalControls(widget.services, on: true);
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget body = switch (_step) {
      _Step.adult => AdultCheckView(
        title: 'Torah Learning Tools',
        body: 'This short setup is for a parent. You’ll choose a PIN and the tools your children can use.',
        random: widget.random,
        onPassed: () => setState(() => _step = _Step.pin),
      ),
      _Step.pin => switch (_pinAlreadySet) {
        null => const Center(child: CircularProgressIndicator()),
        true => PinCheckView(
          auth: widget.services.auth,
          title: 'Enter your parent PIN',
          reason: _resumeEmail ? 'Then type the code we emailed you.' : 'Your PIN is still saved on this device.',
          onUnlocked: _afterPin,
        ),
        false => NewPinFlow(
          isWeak: widget.services.auth.isWeakPin,
          onChosen: (pin) async {
            await widget.services.auth.setInitialPin(pin);
            await _afterPin();
          },
        ),
      },
      _Step.checkingNetwork => const Center(child: CircularProgressIndicator()),
      _Step.email => LinkEmailView(
        auth: widget.services.auth,
        onLinked: (_) => setState(() => _step = _Step.tools),
        onSkip: () => setState(() => _step = _Step.tools),
      ),
      _Step.tools => PaddedColumn(
        children: [
          Text('Which tools can your children use?', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('You can change this later, and set daily time limits, under Parents.'),
          const SizedBox(height: 16),
          for (final t in catalog)
            SwitchListTile(
              key: ValueKey('setup-tool-${t.id.name}'),
              contentPadding: EdgeInsets.zero,
              title: Text(t.name),
              subtitle: Text(t.tagline),
              value: _enabled[t.id]!,
              onChanged: (v) => setState(() => _enabled[t.id] = v),
            ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('setup-done'),
            style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
            onPressed: _saving ? null : _finish,
            child: const Text('Turn on parental controls'),
          ),
        ],
      ),
    };
    return Scaffold(body: SafeArea(child: body));
  }
}
