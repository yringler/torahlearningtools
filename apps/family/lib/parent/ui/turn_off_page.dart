// Owner: package B (docs/family-app/05-open-mode.md §4.2–§4.4). The confirm screen for "Turn off parental controls".

import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';
import '../../services.dart';
import '../parental_log.dart';
import 'common.dart';

/// Confirm, then the PIN again, then mode open. The PIN, the parent email and the tool settings are kept (dormant).
/// Locks the parent area on success, so the shell leaves it and shows Home.
class TurnOffParentalControlsPage extends StatelessWidget {
  const TurnOffParentalControlsPage({super.key, required this.services});

  final Services services;

  Future<void> _turnOff(BuildContext context) async {
    final ok = await services.gate.unlock(context, reason: 'Enter your PIN to turn off parental controls.');
    if (!ok) return;
    final store = services.settings;
    await logParentalControls(services, on: false);
    await store.save(store.current.copyWith(mode: FamilyMode.open));
    services.session.lock();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Parental controls')),
      body: PaddedColumn(
        children: [
          Text('Turn off parental controls?', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 12),
          const Text('Everything opens for anyone on this device:'),
          const SizedBox(height: 8),
          const Text('• all tools, with no time limits'),
          const Text('• the Parents button opens About and the set-up page, not the PIN'),
          const Text('• links out are shown to copy, never opened'),
          const SizedBox(height: 12),
          const Text(
            'Your PIN, parent email and tool choices stay saved here, so you can turn controls back on without setting '
            'up again.',
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('turn-off-confirm'),
            style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
            onPressed: () => _turnOff(context),
            child: const Text('Turn off parental controls'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const ValueKey('turn-off-cancel'),
            autofocus: true,
            style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}
