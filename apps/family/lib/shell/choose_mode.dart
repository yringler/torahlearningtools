// The first-launch choice (05-open-mode §1.2) and the dismissible Home card that suggests it later (§1.3).

import 'package:material_ui/material_ui.dart';

/// Screen A: "Set this up with parental controls?". Shown once, while the mode is unchosen.
class ChooseModeScreen extends StatelessWidget {
  const ChooseModeScreen({super.key, required this.onNotNow, required this.onSetUp});

  /// Open mode: the default experience.
  final VoidCallback onNotNow;

  /// Child setup (the same flow as the Parents page).
  final VoidCallback onSetUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Torah Learning Tools', style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 24),
                  Semantics(
                    header: true,
                    child: Text('Set this up with parental controls?', style: theme.textTheme.headlineSmall),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Parental controls let you choose which tools a child can use, and set daily time limits. '
                    'Skip it and everything stays open.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  FilledButton(
                    key: const ValueKey('choose-not-now'),
                    autofocus: true,
                    onPressed: onNotNow,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    child: const Text('Not now'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    key: const ValueKey('choose-set-up'),
                    onPressed: onSetUp,
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    child: const Text('Set up parental controls'),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'You can set this up any time under Parents.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Home card in open mode, until its X is tapped once (05-open-mode §1.3).
class SetupPromptCard extends StatelessWidget {
  const SetupPromptCard({super.key, required this.onSetUp, required this.onDismiss});

  final VoidCallback onSetUp;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FocusTraversalGroup(
      child: Card(
        key: const ValueKey('setup-prompt'),
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Using this with children?', style: theme.textTheme.titleMedium)),
                  IconButton(
                    key: const ValueKey('setup-prompt-close'),
                    tooltip: 'Hide this suggestion',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: onDismiss,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  'Set up parental controls to choose their tools and set time limits.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonal(
                  key: const ValueKey('setup-prompt-set-up'),
                  onPressed: onSetUp,
                  style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: const Text('Set up parental controls'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
