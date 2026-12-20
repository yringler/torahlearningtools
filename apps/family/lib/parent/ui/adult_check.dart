// Owner: package B (docs/family-app/05-open-mode.md §2.4, §6). The multiplication question: the gate before links out
// in open mode, before the open-mode Parents page, and at the start of child setup.

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/parent_auth.dart';
import 'common.dart';

/// A multiplication question (6–12 × 6–12). A wrong answer asks a new question. [onPassed] runs on the right answer.
/// [title] and [body] are shown above the question; [footer] below the button.
class AdultCheckView extends StatefulWidget {
  const AdultCheckView({super.key, required this.onPassed, this.title, this.body, this.footer, this.random});

  final VoidCallback onPassed;
  final String? title;
  final String? body;
  final Widget? footer;

  /// For tests: a seeded question.
  final Random? random;

  @override
  State<AdultCheckView> createState() => _AdultCheckViewState();
}

class _AdultCheckViewState extends State<AdultCheckView> {
  late final Random _rnd = widget.random ?? Random();
  late int _a, _b;
  final _answer = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _newQuestion();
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

  void _check() {
    if (int.tryParse(_answer.text.trim()) == _a * _b) {
      widget.onPassed();
    } else {
      setState(() {
        _newQuestion();
        _answer.clear();
        _error = 'Not quite. Here is another one.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PaddedColumn(
      children: [
        if (widget.title != null) Text(widget.title!, style: theme.textTheme.headlineSmall),
        if (widget.body != null) ...[const SizedBox(height: 8), Text(widget.body!)],
        const SizedBox(height: 24),
        Semantics(
          header: true,
          child: Text('What is $_a × $_b?', key: const ValueKey('adult-question'), style: theme.textTheme.titleLarge),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('adult-answer'),
          controller: _answer,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          decoration: const InputDecoration(labelText: 'Answer', border: OutlineInputBorder()),
          onSubmitted: (_) => _check(),
        ),
        if (_error != null) ...[const SizedBox(height: 8), Semantics(liveRegion: true, child: ErrorText(_error!))],
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('adult-continue'),
          style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
          onPressed: _check,
          child: const Text('Continue'),
        ),
        if (widget.footer != null) ...[const SizedBox(height: 8), widget.footer!],
      ],
    );
  }
}

/// The adult check as a [ParentGate]: a full-screen question. True when answered right; false on "Stay in the app".
/// [ParentGate.unlock]'s reason is the screen's title (e.g. "Open example.org outside the app?").
class AdultCheckGate implements ParentGate {
  const AdultCheckGate({this.random});

  /// For tests.
  final Random? random;

  @override
  Future<bool> unlock(BuildContext context, {required String reason}) async {
    final ok = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AdultCheckScreen(title: reason, random: random),
      ),
    );
    return ok ?? false;
  }
}

/// The gate's page. Pops true when answered right, false on Cancel.
class AdultCheckScreen extends StatelessWidget {
  const AdultCheckScreen({super.key, required this.title, this.random});

  final String title;
  final Random? random;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AdultCheckView(
          title: title,
          body: 'Answer this to continue. A grown-up can do this.',
          random: random,
          onPassed: () => Navigator.of(context).pop(true),
          footer: TextButton(
            key: const ValueKey('adult-cancel'),
            style: TextButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Stay in the app'),
          ),
        ),
      ),
    );
  }
}
