// The shell's own full-screen states over a tool (01-concept.md §2): time's up, "Ask a parent to turn this on" and
// "needs internet". Native, so they work for every tool and offline.

import 'package:material_ui/material_ui.dart';

import '../core/time.dart';

/// "12 min left", "2 more minutes" (warning), or null when the tool has no limit. For the tool bar.
String? barTimeLabel(TimeState t) {
  final s = t.secondsLeft;
  if (s == null) return null;
  if (t.exhausted) return 'Time’s up';
  final m = (s / 60).ceil();
  if (t.warning) return m <= 1 ? '1 more minute' : '$m more minutes';
  return '$m min left';
}

/// "12 minutes left", "All done for today", or null when the tool has no limit. For the Home tiles.
String? tileTimeLabel(TimeState t) {
  final s = t.secondsLeft;
  if (s == null) return null;
  if (t.exhausted) return 'All done for today';
  final m = (s / 60).ceil();
  return m == 1 ? '1 minute left' : '$m minutes left';
}

/// A calm full-screen card with a big message and up to two actions.
class ShellMessage extends StatelessWidget {
  const ShellMessage({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    required this.primaryLabel,
    required this.onPrimary,
    this.primaryIcon,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String? body;
  final String primaryLabel;
  final IconData? primaryIcon;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 72, color: theme.colorScheme.primary),
                  const SizedBox(height: 24),
                  Text(title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
                  if (body != null) ...[
                    const SizedBox(height: 12),
                    Text(body!, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
                  ],
                  const SizedBox(height: 32),
                  FilledButton.icon(
                    onPressed: onPrimary,
                    icon: Icon(primaryIcon ?? Icons.home_rounded),
                    label: Text(primaryLabel),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(220, 56),
                      textStyle: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (secondaryLabel != null && onSecondary != null) ...[
                    const SizedBox(height: 16),
                    TextButton(onPressed: onSecondary, child: Text(secondaryLabel!)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The time's-up overlay: Home, and "Parent: add 15 minutes" behind the PIN.
class TimesUpOverlay extends StatelessWidget {
  const TimesUpOverlay({super.key, required this.toolName, required this.onHome, required this.onAddTime});

  final String toolName;
  final VoidCallback onHome;
  final VoidCallback onAddTime;

  @override
  Widget build(BuildContext context) => ShellMessage(
    icon: Icons.nightlight_round,
    title: 'All done with $toolName for today.',
    body: 'See you tomorrow!',
    primaryLabel: 'Home',
    onPrimary: onHome,
    secondaryLabel: 'Parent: add ${addTimeBonus.inMinutes} minutes',
    onSecondary: onAddTime,
  );
}

/// "Ask a parent to turn this on" (a link to a tool that is switched off).
class BlockedScreen extends StatelessWidget {
  const BlockedScreen({super.key, required this.toolName, required this.onHome, this.onBack});

  final String toolName;
  final VoidCallback onHome;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => ShellMessage(
    icon: Icons.lock_outline_rounded,
    title: 'Ask a parent to turn this on.',
    body: '$toolName is switched off on this device.',
    primaryLabel: 'Home',
    onPrimary: onHome,
    secondaryLabel: onBack == null ? null : 'Go back',
    onSecondary: onBack,
  );
}

/// "Needs internet", with Try again and Home.
class OfflineScreen extends StatelessWidget {
  const OfflineScreen({
    super.key,
    required this.toolName,
    required this.onRetry,
    required this.onHome,
    this.onDownloads,
  });

  final String toolName;
  final VoidCallback onRetry;
  final VoidCallback onHome;

  /// There are downloads to listen to offline: the main action opens them.
  final VoidCallback? onDownloads;

  @override
  Widget build(BuildContext context) => onDownloads == null
      ? ShellMessage(
          icon: Icons.wifi_off_rounded,
          title: '$toolName needs the internet.',
          body: 'Connect to the internet and try again.',
          primaryLabel: 'Try again',
          primaryIcon: Icons.refresh_rounded,
          onPrimary: onRetry,
          secondaryLabel: 'Home',
          onSecondary: onHome,
        )
      : ShellMessage(
          icon: Icons.wifi_off_rounded,
          title: 'No internet.',
          body: 'Your downloaded recordings still play.',
          primaryLabel: 'Downloads',
          primaryIcon: Icons.download_for_offline_rounded,
          onPrimary: onDownloads!,
          secondaryLabel: 'Try again',
          onSecondary: onRetry,
        );
}
