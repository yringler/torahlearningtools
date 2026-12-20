// The native Downloads screen (docs/family-app/02-technical.md §3.6): every downloaded recording, grouped by
// speaker, playable with no network and no web page. Shown over a shiurim tool, so its time counts as that tool's.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/contract.dart';
import 'audio_controller.dart';
import 'download_store.dart';
import 'native_player.dart';

/// "12.3 MB", "1.2 GB".
String formatBytes(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

/// `m:ss` or `h:mm:ss`.
String formatSeconds(double seconds) {
  final t = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  String p(int n) => n < 10 ? '0$n' : '$n';
  final h = t ~/ 3600;
  final m = (t ~/ 60) % 60;
  return h > 0 ? '$h:${p(m)}:${p(t % 60)}' : '$m:${p(t % 60)}';
}

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, required this.tool, required this.audio, required this.onClose, this.onOpenPage});

  /// The tool this screen is shown over (playback counts as its time).
  final ToolId tool;
  final AudioController audio;
  final VoidCallback onClose;

  /// Reopens a recording's page in the tool; null when offline or when there is no page.
  final void Function(Uri page)? onOpenPage;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final List<StreamSubscription<Object?>> _subs = [];

  AudioController get _a => widget.audio;

  @override
  void initState() {
    super.initState();
    void refresh(Object? _) {
      if (mounted) setState(() {});
    }

    _subs
      ..add(_a.downloads.changes.listen(refresh))
      ..add(_a.player.snapshots.listen(refresh));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = _a.downloads.entries;
    final groups = <String, List<DownloadEntry>>{};
    for (final e in entries) {
      (groups[e.track.artist ?? ''] ??= []).add(e);
    }
    final names = groups.keys.toList()..sort((a, b) => a.isEmpty ? 1 : (b.isEmpty ? -1 : a.compareTo(b)));
    final owner = _a.owner;
    final snap = _a.snapshot;

    return Material(
      key: const ValueKey('downloads-screen'),
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          ListTile(
            leading: IconButton(
              key: const ValueKey('downloads-close'),
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: 'Back',
              onPressed: widget.onClose,
            ),
            title: Text('Downloads', style: theme.textTheme.titleLarge),
            subtitle: Text(
              entries.isEmpty
                  ? 'Nothing downloaded yet.'
                  : '${entries.length} ${entries.length == 1 ? 'recording' : 'recordings'}, '
                        '${formatBytes(_a.downloads.usedBytes)}',
            ),
          ),
          if (owner != null) _NowPlaying(owner: owner, snapshot: snap, audio: _a),
          const Divider(height: 1),
          Expanded(
            child: entries.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'Use the download button on a recording to keep it here for listening without the internet.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    children: [
                      for (final name in names) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                          child: Text(name.isEmpty ? 'Other' : name, style: theme.textTheme.titleSmall),
                        ),
                        for (final e in groups[name]!) _row(context, e, owner, snap),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, DownloadEntry e, AudioOwner? owner, PlayerSnapshot snap) {
    final current = owner?.track.id == e.id;
    final playing = current && snap.active;
    final status = switch (e.status) {
      DownloadStatus.done => e.track.album ?? formatBytes(e.bytes),
      DownloadStatus.queued => 'Waiting to download',
      DownloadStatus.downloading =>
        e.progress == null ? 'Downloading…' : 'Downloading… ${(e.progress! * 100).round()}%',
      DownloadStatus.failed => switch (e.problem) {
        DownloadProblem.full => 'Not downloaded: the storage limit is reached',
        DownloadProblem.tooLarge => 'Not downloaded: the file is too large',
        _ => 'Download failed',
      },
    };
    final page = e.track.page;
    return ListTile(
      key: ValueKey('download-${e.id}'),
      selected: current,
      leading: e.status == DownloadStatus.done
          ? IconButton(
              key: ValueKey('download-play-${e.id}'),
              icon: Icon(playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, size: 36),
              tooltip: playing ? 'Pause' : 'Play',
              onPressed: () => _a.playDownload(widget.tool, e),
            )
          : SizedBox(
              width: 48,
              child: Center(
                child: e.status == DownloadStatus.failed
                    ? const Icon(Icons.error_outline_rounded)
                    : CircularProgressIndicator(value: e.progress),
              ),
            ),
      title: Text(e.track.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: PopupMenuButton<String>(
        key: ValueKey('download-menu-${e.id}'),
        onSelected: (v) {
          if (v == 'delete') _a.handle(widget.tool, AudioRemove(id: e.id));
          if (v == 'retry') _a.handle(widget.tool, AudioDownloadRequest(track: e.track));
          if (v == 'page' && page != null) widget.onOpenPage?.call(page);
        },
        itemBuilder: (_) => [
          if (page != null && widget.onOpenPage != null && toolForHost(page.host) == widget.tool)
            const PopupMenuItem(value: 'page', child: Text('Open its page')),
          if (e.status == DownloadStatus.failed) const PopupMenuItem(value: 'retry', child: Text('Try again')),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({required this.owner, required this.snapshot, required this.audio});

  final AudioOwner owner;
  final PlayerSnapshot snapshot;
  final AudioController audio;

  @override
  Widget build(BuildContext context) {
    final d = snapshot.duration ?? owner.track.duration ?? 0;
    final pos = snapshot.position.clamp(0, d > 0 ? d : snapshot.position).toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(owner.track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.replay_10_rounded),
                tooltip: 'Back 15 seconds',
                onPressed: () => audio.player.seek(snapshot.position - 15),
              ),
              IconButton(
                key: const ValueKey('downloads-toggle'),
                icon: Icon(snapshot.active ? Icons.pause_rounded : Icons.play_arrow_rounded),
                tooltip: snapshot.active ? 'Pause' : 'Play',
                onPressed: () => snapshot.active ? audio.player.pause() : audio.player.play(),
              ),
              IconButton(
                icon: const Icon(Icons.forward_30_rounded),
                tooltip: 'Forward 30 seconds',
                onPressed: () => audio.player.seek(snapshot.position + 30),
              ),
              Expanded(
                child: d > 0
                    ? Slider(value: pos, max: d, onChanged: (v) => audio.player.seek(v))
                    : const LinearProgressIndicator(),
              ),
              Text('${formatSeconds(pos)} / ${formatSeconds(d)}'),
            ],
          ),
        ],
      ),
    );
  }
}
