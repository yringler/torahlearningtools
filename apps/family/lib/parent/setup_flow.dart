// Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed (§2.10): the
// shell (package A) shows it.

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../services.dart';
import 'ui/common.dart';
import 'ui/link_email.dart';
import 'ui/pin_screens.dart';

/// First-launch setup: adult check → PIN ×2 → optional parent email → tools → done. Calls [onDone] after saving
/// settings with setupDone: true.
///
/// If a PIN already exists (the app was closed in the middle of setup), the PIN step asks for that PIN instead of
/// choosing one, so nobody can finish someone else's setup. The email step is skipped when the email features are
/// off or our server can't be reached.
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
  late final Random _rnd = widget.random ?? Random();
  late int _a, _b;
  final _answer = TextEditingController();
  String? _adultError;
  late Map<ToolId, bool> _enabled;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _newQuestion();
    final s = widget.services.settings.current;
    _enabled = {for (final t in catalog) t.id: s.isEnabled(t.id)};
    unawaited(
      widget.services.auth.isPinSet().then((v) {
        if (mounted) setState(() => _pinAlreadySet = v);
      }),
    );
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  void _newQuestion() {
    _a = 6 + _rnd.nextInt(7);
    _b = 6 + _rnd.nextInt(7);
  }

  void _checkAdult() {
    if (int.tryParse(_answer.text.trim()) == _a * _b) {
      setState(() => _step = _Step.pin);
    } else {
      setState(() {
        _newQuestion();
        _answer.clear();
        _adultError = 'Not quite. Here is another one.';
      });
    }
  }

  Future<void> _afterPin() async {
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
    var s = store.current;
    for (final t in catalog) {
      s = s.withTool(t.id, s.tool(t.id).copyWith(enabled: _enabled[t.id]));
    }
    await store.save(s.copyWith(setupDone: true));
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget body = switch (_step) {
      _Step.adult => PaddedColumn(
        children: [
          Text('Torah Learning Tools', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 8),
          const Text('This short setup is for a parent. You’ll choose a PIN and the tools your children can use.'),
          const SizedBox(height: 24),
          Text('What is $_a × $_b?', key: const ValueKey('adult-question'), style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('adult-answer'),
            controller: _answer,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
            decoration: const InputDecoration(labelText: 'Answer', border: OutlineInputBorder()),
            onSubmitted: (_) => _checkAdult(),
          ),
          if (_adultError != null) ...[const SizedBox(height: 8), ErrorText(_adultError!)],
          const SizedBox(height: 16),
          FilledButton(key: const ValueKey('adult-continue'), onPressed: _checkAdult, child: const Text('Continue')),
        ],
      ),
      _Step.pin => switch (_pinAlreadySet) {
        null => const Center(child: CircularProgressIndicator()),
        true => PinCheckView(
          auth: widget.services.auth,
          title: 'Enter your parent PIN',
          reason: 'A PIN was already chosen on this device.',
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
          const Text('You can change this, and set daily time limits, in the parent area later.'),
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
            onPressed: _saving ? null : _finish,
            child: const Text('Done'),
          ),
        ],
      ),
    };
    return Scaffold(body: SafeArea(child: body));
  }
}
