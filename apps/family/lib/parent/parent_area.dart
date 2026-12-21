// Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed (§2.10): the
// shell (package A) shows it after ParentGate succeeds and session.unlockedNow().

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/reports.dart';
import '../core/settings.dart';
import '../services.dart';
import 'ui/change_pin_page.dart';
import 'ui/email_page.dart';
import 'ui/format.dart';
import 'ui/info_pages.dart';
import 'ui/settings_builder.dart';
import 'ui/tool_pages.dart';
import 'ui/turn_off_page.dart';

/// The parent area. [onExit] when the parent leaves it or the session locks; [onOpenTool] to open a tool from it.
///
/// It keeps its sub-pages in its own Navigator, so they all go when the shell removes it. It locks the session
/// when the app goes to the background, when the parent leaves (Close, opening a tool, or this widget being
/// removed), and the session itself locks after 5 minutes without input (every pointer down calls touch()).
class ParentArea extends StatefulWidget {
  const ParentArea({super.key, required this.services, required this.onExit, required this.onOpenTool});

  final Services services;
  final VoidCallback onExit;
  final void Function(ToolId) onOpenTool;

  @override
  State<ParentArea> createState() => _ParentAreaState();
}

class _ParentAreaState extends State<ParentArea> {
  final _nav = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<bool>? _sub;
  bool _left = false;

  Services get _s => widget.services;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _s.session.lock, onPause: _s.session.lock);
    _sub = _s.session.changes.listen((unlocked) {
      if (!unlocked) _leave(widget.onExit);
    });
    if (!_s.session.unlocked) {
      // Shown without an unlock: fail closed.
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave(widget.onExit));
    } else {
      unawaited(_resumeEmailLink());
    }
  }

  /// Leaving the app to read the code email locks the area (04 §5.2). After the PIN, open Parent email again, where
  /// the code step is waiting.
  Future<void> _resumeEmailLink() async {
    final auth = _s.auth;
    if (!auth.emailFeaturesEnabled || await auth.linkedEmail() != null) return;
    if (await auth.pendingEmailLink() == null || _left || !mounted) return;
    await _nav.currentState?.push(MaterialPageRoute<void>(builder: (_) => ParentEmailPage(auth: auth)));
  }

  @override
  void dispose() {
    _left = true;
    _sub?.cancel();
    _lifecycle.dispose();
    _s.session.lock();
    super.dispose();
  }

  /// Locks and calls [then] once.
  void _leave(VoidCallback then) {
    if (_left) return;
    _left = true;
    _sub?.cancel();
    _s.session.lock();
    then();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _s.session.touch(),
      // System back: back inside the parent area first, then leave it (locked).
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          final nav = _nav.currentState;
          if (nav != null && nav.canPop()) {
            nav.pop();
          } else {
            _leave(widget.onExit);
          }
        },
        child: Navigator(
          key: _nav,
          onGenerateRoute: (_) => MaterialPageRoute(
            builder: (_) => ParentHomePage(
              services: _s,
              onClose: () => _leave(widget.onExit),
              onOpenTool: (id) => _leave(() => widget.onOpenTool(id)),
            ),
          ),
        ),
      ),
    );
  }
}

/// The front page: today at a glance, pinned log entries, and the sections.
class ParentHomePage extends StatelessWidget {
  const ParentHomePage({super.key, required this.services, required this.onClose, required this.onOpenTool});

  final Services services;
  final VoidCallback onClose;
  final void Function(ToolId) onOpenTool;

  void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Parents'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton.icon(
            key: const ValueKey('parent-close'),
            onPressed: onClose,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Done'),
          ),
        ],
      ),
      body: SettingsBuilder(
        store: services.settings,
        builder: (context, s) => ListView(
          children: [
            for (final e in services.log.pinned)
              Card(
                key: const ValueKey('pinned-entry'),
                color: theme.colorScheme.errorContainer,
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: ListTile(
                  leading: const Icon(Icons.warning_amber_outlined),
                  title: Text('${e.text} on ${formatDateTime(e.at)}'),
                  subtitle: const Text(
                    'If that wasn’t you, a child may have read the code in your email. You can turn off PIN reset '
                    'by email under Parent email.',
                  ),
                ),
              ),
            if (s.newToolsNotice.isNotEmpty) _NewTools(services: services, settings: s),
            _Today(services: services, settings: s),
            const Divider(),
            ListTile(
              key: const ValueKey('nav-tools'),
              leading: const Icon(Icons.apps),
              title: const Text('Tools'),
              subtitle: Text('${s.enabledTools.length} on'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(context, ToolsPage(services: services, onOpenTool: onOpenTool)),
            ),
            ListTile(
              key: const ValueKey('nav-total'),
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Daily total'),
              subtitle: Text(limitLabel(s.profile.dailyTotalMinutes)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(context, DailyTotalPage(services: services)),
            ),
            ListTile(
              key: const ValueKey('nav-pin'),
              leading: const Icon(Icons.pin_outlined),
              title: const Text('Change PIN'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(context, ChangePinPage(auth: services.auth)),
            ),
            if (services.auth.emailFeaturesEnabled)
              ListTile(
                key: const ValueKey('nav-email'),
                leading: const Icon(Icons.mail_outline),
                title: const Text('Parent email'),
                subtitle: const Text('PIN reset by email and notices'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _push(context, ParentEmailPage(auth: services.auth)),
              ),
            ListTile(
              key: const ValueKey('nav-log'),
              leading: const Icon(Icons.history),
              title: const Text('Change log'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(context, ChangeLogPage(log: services.log)),
            ),
            ListTile(
              key: const ValueKey('nav-about'),
              leading: const Icon(Icons.info_outline),
              title: const Text('About'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(context, AboutPage(services: services)),
            ),
            const Divider(),
            ListTile(
              key: const ValueKey('nav-parental-state'),
              leading: const Icon(Icons.family_restroom),
              title: const Text('Parental controls'),
              trailing: const Text('On'),
            ),
            ListTile(
              key: const ValueKey('nav-turn-off'),
              leading: const Icon(Icons.power_settings_new),
              title: const Text('Turn off parental controls'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _push(context, TurnOffParentalControlsPage(services: services)),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewTools extends StatelessWidget {
  const _NewTools({required this.services, required this.settings});

  final Services services;
  final FamilySettings settings;

  @override
  Widget build(BuildContext context) {
    final names = settings.newToolsNotice.map((id) => toolInfo(id).name).join(', ');
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: ListTile(
        leading: const Icon(Icons.new_releases_outlined),
        title: Text('New in this update: $names'),
        subtitle: const Text('It is off. Turn it on under Tools if you want it.'),
        trailing: IconButton(
          tooltip: 'Dismiss',
          icon: const Icon(Icons.close),
          onPressed: () => services.settings.save(settings.copyWith(newToolsNotice: const [])),
        ),
      ),
    );
  }
}

class _Today extends StatelessWidget {
  const _Today({required this.services, required this.settings});

  final Services services;
  final FamilySettings settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = services.time.today();
    final week = services.time.lastDays(7);
    int weekFor(ToolId id) => week.fold(0, (a, d) => a + (d.seconds[id] ?? 0));
    final weekTotal = week.fold(0, (a, d) => a + d.totalSeconds);
    final tools = [
      for (final t in catalog)
        if (settings.isEnabled(t.id) || (today.seconds[t.id] ?? 0) > 0 || weekFor(t.id) > 0) t,
    ];
    final activity = <ActivityEntry>[for (final t in catalog) ...services.reports.recent(t.id)]
      ..sort((a, b) => b.at.compareTo(a.at));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Today', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            '${formatMinutes(today.totalSeconds)} today · ${formatMinutes(weekTotal)} this week',
            key: const ValueKey('today-total'),
          ),
          const SizedBox(height: 8),
          for (final t in tools)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(child: Text(t.name)),
                  Text(
                    '${formatMinutes(today.seconds[t.id] ?? 0)}'
                    '${settings.tool(t.id).dailyMinutes == null ? '' : ' of ${settings.tool(t.id).dailyMinutes} min'}'
                    ' · week ${formatMinutes(weekFor(t.id))}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          if (activity.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Recent', style: theme.textTheme.titleSmall),
            for (final a in activity.take(5))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text('${toolInfo(a.tool).name}: ${a.text} (${formatDateTime(a.at)})'),
              ),
          ],
        ],
      ),
    );
  }
}
