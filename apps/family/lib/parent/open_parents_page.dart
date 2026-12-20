// Owner: package B (docs/family-app/05-open-mode.md §2.3). The Parents page in open mode. The shell shows it behind
// AdultCheckGate; this page itself has no PIN-protected data.

import 'package:material_ui/material_ui.dart';

import '../services.dart';
import 'ui/common.dart';
import 'ui/info_pages.dart';

/// Open mode's Parents page: the status, the way to set up parental controls, and About.
///
/// [onSetUp] is called when the parent chooses "Set up parental controls"; the shell then shows SetupFlow (it does not
/// pop this page). [onExit] is called for the Back button and system back; the shell removes the page.
class OpenParentsPage extends StatelessWidget {
  const OpenParentsPage({super.key, required this.services, required this.onSetUp, required this.onExit});

  final Services services;
  final VoidCallback onSetUp;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onExit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Parents'),
          automaticallyImplyLeading: false,
          leading: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: onExit),
        ),
        body: PaddedColumn(
          children: [
            Text(
              'Parental controls: off.',
              key: const ValueKey('open-parents-status'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text('Choose which tools a child can use and set daily time limits.'),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('open-parents-setup'),
              style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
              onPressed: onSetUp,
              child: const Text('Set up parental controls'),
            ),
            const Divider(height: 32),
            ListTile(
              key: const ValueKey('open-parents-about'),
              contentPadding: EdgeInsets.zero,
              title: const Text('About this app'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AboutPage(services: services))),
            ),
          ],
        ),
      ),
    );
  }
}
