// The sheet for a link the app will not open (docs/family-app/06-allowlist.md §3.2). The app never opens a browser or
// another app, so the sheet shows the address for the grown-up or child to copy. No PIN and no adult check, in either
// mode: nothing leaves the app, and the copied text does nothing until it is pasted into a browser the person opens.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [uri] in a sheet to copy. Returns when the sheet closes.
Future<void> showCopyLinkSheet(BuildContext context, Uri uri) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => CopyLinkSheet(uri: uri),
);

/// What the sheet copies: the web address as it is, or, for `mailto:` and `tel:`, the bare address or number (a
/// `mailto:` link copied whole is confusing to paste).
String copyTextFor(Uri uri) => switch (uri.scheme.toLowerCase()) {
  'mailto' || 'tel' => Uri.decodeComponent(uri.path),
  _ => uri.toString(),
};

class CopyLinkSheet extends StatefulWidget {
  const CopyLinkSheet({super.key, required this.uri});

  final Uri uri;

  @override
  State<CopyLinkSheet> createState() => _CopyLinkSheetState();
}

class _CopyLinkSheetState extends State<CopyLinkSheet> {
  bool _copied = false;

  bool get _isAddress => widget.uri.scheme == 'mailto' || widget.uri.scheme == 'tel';

  String get _text => copyTextFor(widget.uri);

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final host = widget.uri.host;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'This link opens outside the app',
              key: const ValueKey('copy-link-title'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Text(
              _isAddress
                  ? 'To use it, copy the address and paste it into your email or phone app yourself.'
                  : 'To open it, copy the link and open it in your browser.',
              style: theme.textTheme.bodyLarge,
            ),
            if (host.isNotEmpty) ...[const SizedBox(height: 12), Text(host, style: theme.textTheme.titleSmall)],
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('copy-link-address'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(_text, style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace')),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('copy-link-copy'),
              style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
              onPressed: _copy,
              icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded),
              label: Text(_isAddress ? 'Copy address' : 'Copy link'),
            ),
            if (_copied) ...[
              const SizedBox(height: 8),
              Text(
                'Copied. Paste it into your browser.',
                key: const ValueKey('copy-link-copied'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('copy-link-close'),
              style: TextButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}
