// Owner: package B. Parent area: the tools list, one tool's page (on/off, daily minutes, Tier-1 settings) and the
// daily total.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../audio/download_store.dart';
import '../../audio/downloads_screen.dart' show formatBytes;
import '../../core/catalog.dart';
import '../../core/settings.dart';
import '../../services.dart';
import 'settings_builder.dart';

/// The minute choices for a daily limit (null = no limit).
const List<int?> minuteChoices = [null, 10, 15, 20, 30, 45, 60, 90, 120, 180];

/// Flashcards "lists open up to" choices (null = all lists).
const int flashcardsListChoices = 12;

String limitLabel(int? minutes) => minutes == null ? 'No limit' : '$minutes minutes a day';

/// A dropdown of [minuteChoices] (plus [value] when it is not one of them).
class MinutesDropdown extends StatelessWidget {
  const MinutesDropdown({super.key, required this.value, required this.onChanged, this.noneLabel = 'No limit'});

  final int? value;
  final ValueChanged<int?> onChanged;
  final String noneLabel;

  @override
  Widget build(BuildContext context) {
    final choices = [...minuteChoices, if (!minuteChoices.contains(value)) value]..sort((a, b) => (a ?? 0) - (b ?? 0));
    return DropdownButton<int?>(
      value: value,
      onChanged: onChanged,
      items: [for (final m in choices) DropdownMenuItem(value: m, child: Text(m == null ? noneLabel : '$m min'))],
    );
  }
}

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key, required this.services, required this.onOpenTool});

  final Services services;
  final void Function(ToolId) onOpenTool;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tools')),
      body: SettingsBuilder(
        store: services.settings,
        builder: (context, s) => ListView(
          children: [
            for (final t in catalog)
              ListTile(
                key: ValueKey('tool-row-${t.id.name}'),
                title: Text(t.name),
                subtitle: Text(
                  s.isEnabled(t.id) ? 'On · ${limitLabel(s.tool(t.id).dailyMinutes)}' : 'Off (hidden from Home)',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ToolSettingsPage(services: services, tool: t.id, onOpenTool: onOpenTool),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ToolSettingsPage extends StatelessWidget {
  const ToolSettingsPage({super.key, required this.services, required this.tool, required this.onOpenTool});

  final Services services;
  final ToolId tool;
  final void Function(ToolId) onOpenTool;

  Future<void> _save(FamilySettings s, ToolSettings t) => services.settings.save(s.withTool(tool, t));

  @override
  Widget build(BuildContext context) {
    final info = toolInfo(tool);
    final supported = services.reports.supportedKeys(tool);
    return Scaffold(
      appBar: AppBar(title: Text(info.name)),
      body: SettingsBuilder(
        store: services.settings,
        builder: (context, s) {
          final t = s.tool(tool);
          String? note(String key) {
            if (supported == null) return 'Applies once ${info.name} has been opened in this app.';
            if (!supported.contains(key)) return 'Not supported yet by this version of ${info.name}.';
            return null;
          }

          Widget? noteText(String key) {
            final n = note(key);
            return n == null ? null : Text(n, key: ValueKey('note-$key'));
          }

          return ListView(
            children: [
              SwitchListTile(
                key: const ValueKey('tool-enabled'),
                title: const Text('Show on Home'),
                subtitle: Text(info.tagline),
                value: t.enabled,
                onChanged: (v) => _save(s, t.copyWith(enabled: v)),
              ),
              ListTile(
                title: const Text('Daily time'),
                subtitle: const Text('The day starts at 4:00 am.'),
                trailing: MinutesDropdown(
                  key: const ValueKey('tool-minutes'),
                  value: t.dailyMinutes,
                  onChanged: (m) => _save(s, t.copyWith(dailyMinutes: () => m)),
                ),
              ),
              if (tool == ToolId.byheart) ..._byHeart(context, s, t, noteText),
              if (tool == ToolId.flashcards) ..._flashcards(s, t, noteText),
              if (info.nativeAudio) ..._audio(context, s, t),
              if (t.enabled)
                ListTile(
                  leading: const Icon(Icons.open_in_new),
                  title: Text('Open ${info.name}'),
                  onTap: () => onOpenTool(tool),
                ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _byHeart(BuildContext context, FamilySettings s, ToolSettings t, Widget? Function(String) noteText) {
    final p = ByHeartPrefs.fromPrefs(t.prefs);
    final children = services.reports.byHeartChildren;
    final known = {for (final c in children) c.id};
    Future<void> set(ByHeartPrefs next) => _save(s, t.copyWith(prefs: next.toPrefs()));
    return [
      const Divider(),
      ListTile(
        title: const Text('This device is for'),
        subtitle:
            noteText(SettingKey.deviceChild) ??
            (children.isEmpty ? const Text('Children appear here after By Heart is opened and signed in.') : null),
        trailing: DropdownButton<String?>(
          key: const ValueKey('byheart-child'),
          value: p.fixedChildId,
          onChanged: (id) => set(p.copyWith(fixedChildId: () => id)),
          items: [
            const DropdownMenuItem(value: null, child: Text('Ask who’s learning')),
            for (final c in children) DropdownMenuItem(value: c.id, child: Text(c.name)),
            if (p.fixedChildId != null && !known.contains(p.fixedChildId))
              DropdownMenuItem(value: p.fixedChildId, child: const Text('A child not seen lately')),
          ],
        ),
      ),
      SwitchListTile(
        key: const ValueKey('byheart-guest'),
        title: const Text('Guest mode'),
        subtitle: noteText(SettingKey.guestAllowed) ?? const Text('Guest learning is never checked or counted.'),
        value: p.guestAllowed,
        onChanged: (v) => set(p.copyWith(guestAllowed: v)),
      ),
      SwitchListTile(
        key: const ValueKey('byheart-library'),
        title: const Text('Mishnah library'),
        subtitle: noteText(SettingKey.libraryShown),
        value: p.libraryShown,
        onChanged: (v) => set(p.copyWith(libraryShown: v)),
      ),
      const ListTile(
        dense: true,
        title: Text('Children, progress and perek tests are managed in By Heart’s own parent mode.'),
      ),
    ];
  }

  List<Widget> _audio(BuildContext context, FamilySettings s, ToolSettings t) {
    final p = AudioPrefs.fromPrefs(t.prefs);
    Future<void> set(AudioPrefs next) => _save(s, t.copyWith(prefs: next.toPrefs()));
    final audio = services.audio;
    return [
      const Divider(),
      SwitchListTile(
        key: const ValueKey('audio-background'),
        title: const Text('Keep listening on Home and with the screen off'),
        subtitle: const Text('Listening time counts toward this tool’s daily time.'),
        value: p.backgroundAudio,
        onChanged: (v) => set(p.copyWith(backgroundAudio: v)),
      ),
      SwitchListTile(
        key: const ValueKey('audio-downloads'),
        title: const Text('Downloads for listening offline'),
        subtitle: const Text('A download button on each recording. Downloads already made stay until deleted.'),
        value: p.downloads,
        onChanged: (v) => set(p.copyWith(downloads: v)),
      ),
      if (audio != null)
        ListTile(
          key: const ValueKey('audio-manage'),
          leading: const Icon(Icons.download_for_offline_outlined),
          title: const Text('Downloaded recordings'),
          subtitle: Text('${audio.downloads.entries.length} on this device, ${formatBytes(audio.downloads.usedBytes)}'),
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => DownloadsSettingsPage(downloads: audio.downloads))),
        ),
    ];
  }

  List<Widget> _flashcards(FamilySettings s, ToolSettings t, Widget? Function(String) noteText) {
    final p = FlashcardsPrefs.fromPrefs(t.prefs);
    Future<void> set(FlashcardsPrefs next) => _save(s, t.copyWith(prefs: next.toPrefs()));
    final upTo = p.listsOpenUpTo;
    return [
      const Divider(),
      ListTile(
        title: const Text('Word Lists open'),
        subtitle: noteText(SettingKey.listsOpenUpTo) ?? const Text('Later lists show as locked.'),
        trailing: DropdownButton<int?>(
          key: const ValueKey('flashcards-lists'),
          value: upTo,
          onChanged: (v) => set(p.copyWith(listsOpenUpTo: () => v)),
          items: [
            const DropdownMenuItem(value: null, child: Text('All')),
            for (var i = 1; i <= flashcardsListChoices; i++) DropdownMenuItem(value: i, child: Text('Up to List $i')),
            if (upTo != null && upTo > flashcardsListChoices)
              DropdownMenuItem(value: upTo, child: Text('Up to List $upTo')),
          ],
        ),
      ),
      SwitchListTile(
        key: const ValueKey('flashcards-mix'),
        title: const Text('Lock the list-test mix'),
        subtitle: noteText(SettingKey.lockMix) ?? const Text('Hides “New mix”, so a test can’t be redealt.'),
        value: p.lockMix,
        onChanged: (v) => set(p.copyWith(lockMix: v)),
      ),
    ];
  }
}

class DailyTotalPage extends StatelessWidget {
  const DailyTotalPage({super.key, required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Daily total')),
      body: SettingsBuilder(
        store: services.settings,
        builder: (context, s) => ListView(
          children: [
            const ListTile(
              title: Text(
                'A limit for all tools together, on top of each tool’s own limit. The day starts at 4:00 am.',
              ),
            ),
            ListTile(
              title: const Text('All tools together'),
              trailing: MinutesDropdown(
                key: const ValueKey('total-minutes'),
                value: s.profile.dailyTotalMinutes,
                onChanged: (m) =>
                    services.settings.save(s.copyWith(profile: s.profile.copyWith(dailyTotalMinutes: () => m))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Storage limit and "Delete all downloads" (every shiurim tool shares one download folder).
class DownloadsSettingsPage extends StatefulWidget {
  const DownloadsSettingsPage({super.key, required this.downloads});

  final DownloadStore downloads;

  @override
  State<DownloadsSettingsPage> createState() => _DownloadsSettingsPageState();
}

class _DownloadsSettingsPageState extends State<DownloadsSettingsPage> {
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.downloads.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _deleteAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete every download?'),
        content: const Text('Recordings can be downloaded again while online.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Delete all')),
        ],
      ),
    );
    if (ok == true) await widget.downloads.removeAll();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.downloads;
    final limit = d.storageLimit;
    return Scaffold(
      appBar: AppBar(title: const Text('Downloads')),
      body: ListView(
        children: [
          ListTile(
            title: const Text('On this device'),
            subtitle: Text('${d.entries.length} recordings, ${formatBytes(d.usedBytes)}'),
          ),
          ListTile(
            title: const Text('Storage limit'),
            subtitle: const Text('New downloads stop when it is reached.'),
            trailing: DropdownButton<int?>(
              key: const ValueKey('downloads-limit'),
              value: storageLimitChoices.contains(limit) ? limit : defaultStorageLimit,
              onChanged: (v) => d.setStorageLimit(v),
              items: [
                for (final c in storageLimitChoices)
                  DropdownMenuItem(value: c, child: Text(c == null ? 'No limit' : formatBytes(c))),
              ],
            ),
          ),
          ListTile(
            key: const ValueKey('downloads-delete-all'),
            enabled: d.entries.isNotEmpty,
            leading: const Icon(Icons.delete_outline_rounded),
            title: const Text('Delete all downloads'),
            onTap: _deleteAll,
          ),
        ],
      ),
    );
  }
}
