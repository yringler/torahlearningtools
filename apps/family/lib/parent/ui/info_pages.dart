// Owner: package B. Parent area: the change log (04 §7.3) and About.

import 'package:material_ui/material_ui.dart';

import '../../config.dart';
import '../../core/change_log.dart';
import 'format.dart';

class ChangeLogPage extends StatelessWidget {
  const ChangeLogPage({super.key, required this.log});

  final ChangeLog log;

  @override
  Widget build(BuildContext context) {
    final entries = log.entries;
    return Scaffold(
      appBar: AppBar(title: const Text('Change log')),
      body: entries.isEmpty
          ? const Center(child: Text('Nothing yet.'))
          : ListView.separated(
              itemCount: entries.length + 1,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                if (i == entries.length) {
                  return const ListTile(
                    dense: true,
                    title: Text('The last 200 changes are kept. Entries can’t be deleted.'),
                  );
                }
                final e = entries[i];
                return ListTile(
                  key: ValueKey('log-$i'),
                  leading: Icon(_icon(e.kind)),
                  title: Text(e.text),
                  subtitle: Text(formatDateTime(e.at)),
                );
              },
            ),
    );
  }

  static IconData _icon(String kind) => switch (kind) {
    LogKind.pinSet || LogKind.pinChanged || LogKind.pinResetByEmail => Icons.pin_outlined,
    LogKind.emailLinked || LogKind.emailRemoved || LogKind.recoverySwitched => Icons.mail_outline,
    LogKind.wrongPinStreak => Icons.warning_amber_outlined,
    LogKind.timeAdded => Icons.more_time,
    _ => Icons.tune,
  };
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Torah Learning Tools $appVersion', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          const Text(
            'This app keeps children inside the learning tools you choose, with daily time limits. Settings, '
            'time used and this log stay on this device.',
          ),
          const SizedBox(height: 16),
          Text('Device controls', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          const Text(
            'Use Screen Time (iPhone and iPad) or Family Link (Android) for bedtimes and to stop the app being '
            'deleted: deleting and reinstalling it resets the PIN and every setting here.',
          ),
          const SizedBox(height: 16),
          Text('By Heart', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          const Text(
            'Children and progress are managed in By Heart. Its parent mode has its own sign-in and PIN; the PIN '
            'here never opens it.',
          ),
          const SizedBox(height: 16),
          Text('Parent email', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          const Text(
            'If you link one, it is used only to reset the PIN and for notices about it. Removing it in the app '
            'deletes it from our server; a device not heard from for over a year is deleted too.',
          ),
        ],
      ),
    );
  }
}
