// Owner: package B. Parent area: the change log (04 §7.3) and About (05-open-mode.md §5.3).

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../config.dart';
import '../../core/catalog.dart';
import '../../core/change_log.dart';
import '../../core/settings.dart';
import '../../services.dart';
import 'adult_check.dart';
import 'format.dart';

/// The privacy policy page and the support address (05-open-mode.md §5.3).
const String privacyUrl = 'https://torahlearningtools.com/privacy';
const String supportEmail = 'admin@torahlearningtools.com';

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
    LogKind.parentalOn || LogKind.parentalOff => Icons.family_restroom,
    _ => Icons.tune,
  };
}

/// About this app. Both modes show the same page; child mode adds the device-controls paragraph. The Parental controls
/// row only shows the state: it is on the Parents page (open mode) and the parent area (child mode) already.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.services});

  final Services services;

  bool get _childMode => services.settings.current.mode == FamilyMode.child;

  Future<void> _contact(BuildContext context) async {
    // Launching a mail app is a link out: gated like every other one (the adult check in open mode, the PIN in child mode).
    final gate = _childMode ? services.gate : const AdultCheckGate();
    final ok = await gate.unlock(context, reason: 'Open your email app outside this app?');
    if (!ok) return;
    await launchUrl(
      Uri(scheme: 'mailto', path: supportEmail),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final child = _childMode;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Torah Learning Tools $appVersion', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          const Text('Learning tools for children and their families: mishnayos, Hebrew words, stories and shiurim.'),
          if (child) ...[
            const SizedBox(height: 12),
            const Text(
              'This app keeps children inside the learning tools you choose, with daily time limits. Settings, time '
              'used and this log stay on this device.',
            ),
          ],
          const SizedBox(height: 12),
          ListTile(
            key: const ValueKey('about-parental'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Parental controls'),
            trailing: Text(child ? 'On' : 'Off'),
          ),
          if (child) ...[
            const SizedBox(height: 8),
            Text('Device controls', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            const Text(
              'Use Screen Time (iPhone and iPad) or Family Link (Android) for bedtimes and to stop the app being '
              'deleted: deleting and reinstalling it resets the PIN and every setting here.',
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Children and progress are managed in By Heart. Its parent mode has its own sign-in and PIN; the PIN here '
            'never opens it.',
          ),
          const Divider(height: 32),
          ListTile(
            key: const ValueKey('about-privacy'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Privacy policy'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const LegalPage(title: 'Privacy policy', url: privacyUrl),
              ),
            ),
          ),
          ListTile(
            key: const ValueKey('about-contact'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Contact us'),
            subtitle: const Text(supportEmail),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _contact(context),
          ),
          ListTile(
            key: const ValueKey('about-licences'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Open-source licences'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Torah Learning Tools',
              applicationVersion: appVersion,
            ),
          ),
        ],
      ),
    );
  }
}

/// A legal page (the privacy policy) inside the app. Only the legal pages of isInAppPage load; any other link is
/// refused here, and links out go through the gate elsewhere.
class LegalPage extends StatefulWidget {
  const LegalPage({super.key, required this.title, required this.url});

  final String title;
  final String url;

  @override
  State<LegalPage> createState() => _LegalPageState();
}

class _LegalPageState extends State<LegalPage> {
  late final WebViewController _controller = WebViewController()
    ..setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (req) =>
            isInAppPage(Uri.parse(req.url)) ? NavigationDecision.navigate : NavigationDecision.prevent,
      ),
    )
    ..loadRequest(Uri.parse(widget.url));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: WebViewWidget(controller: _controller),
    );
  }
}
