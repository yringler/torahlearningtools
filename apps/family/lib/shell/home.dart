// Home (01-concept.md §2, 05-open-mode §2.1): big tiles for the tools that may be used, today's time left on limited
// tools (child mode only: the caller passes TimeState.unlimited otherwise), and a small Parents button. In open mode
// the dismissible "Using this with children?" card sits above the tiles until it is closed once.

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/time.dart';
import 'choose_mode.dart';
import 'overlays.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.tools,
    required this.timeFor,
    required this.onOpen,
    required this.onParents,
    this.showSetupPrompt = false,
    this.onSetUp,
    this.onDismissPrompt,
  });

  /// The tools that may be used now, in catalog order.
  final List<ToolId> tools;
  final TimeState Function(ToolId tool) timeFor;
  final void Function(ToolId tool) onOpen;
  final VoidCallback onParents;

  /// Open mode, not yet dismissed: the "Using this with children?" card.
  final bool showSetupPrompt;
  final VoidCallback? onSetUp;
  final VoidCallback? onDismissPrompt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 8, 0),
              child: Row(
                children: [
                  Expanded(child: Text('Torah Learning Tools', style: theme.textTheme.titleLarge)),
                  TextButton.icon(
                    key: const ValueKey('home-parents'),
                    onPressed: onParents,
                    icon: const Icon(Icons.lock_outline_rounded, size: 18),
                    label: const Text('Parents'),
                    style: TextButton.styleFrom(foregroundColor: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (showSetupPrompt && onSetUp != null && onDismissPrompt != null)
              SetupPromptCard(onSetUp: onSetUp!, onDismiss: onDismissPrompt!),
            Expanded(
              child: tools.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          'No tools are switched on. Ask a parent.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        // Tiles take their natural height, so large text never overflows.
                        const pad = 16.0;
                        final columns = constraints.maxWidth >= 720 ? 2 : 1;
                        final width = (constraints.maxWidth - pad * (columns + 1)) / columns;
                        return SingleChildScrollView(
                          padding: const EdgeInsets.all(pad),
                          child: Wrap(
                            spacing: pad,
                            runSpacing: pad,
                            children: [
                              for (final t in tools)
                                SizedBox(
                                  width: width,
                                  child: ToolTile(info: toolInfo(t), time: timeFor(t), onTap: () => onOpen(t)),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One big tile: the Hebrew word, the name, one line, and the time left when the tool is limited.
class ToolTile extends StatelessWidget {
  const ToolTile({super.key, required this.info, required this.time, required this.onTap});

  final ToolInfo info;
  final TimeState time;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = tileTimeLabel(time);
    // The English name is read first; the Hebrew title follows (05-open-mode §11).
    return Card(
      key: ValueKey('tile-${info.id.name}'),
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.primaryContainer,
      child: Semantics(
        button: true,
        label: '${info.name}, Hebrew word ${info.hebrew}. ${info.tagline}${label == null ? '' : '. $label'}',
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  info.hebrew,
                  textDirection: TextDirection.rtl,
                  style: theme.textTheme.headlineMedium?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                ),
                const SizedBox(height: 4),
                Text(
                  info.name,
                  style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                ),
                const SizedBox(height: 4),
                Text(
                  info.tagline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                ),
                if (label != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    label,
                    key: ValueKey('tile-time-${info.id.name}'),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
