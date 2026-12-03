// Owner: package B. The one native PIN pad (04 §5): four dots and big digits.

import 'package:material_ui/material_ui.dart';

/// Four dots and a 3×4 keypad. Calls [onCompleted] with the four digits; the parent widget clears it by changing
/// [resetKey] (any new value).
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.title,
    required this.onCompleted,
    this.message,
    this.messageIsError = false,
    this.enabled = true,
    this.resetKey,
    this.footer,
  });

  final String title;
  final String? message;
  final bool messageIsError;
  final bool enabled;
  final ValueChanged<String> onCompleted;

  /// When this changes, the entered digits are cleared.
  final Object? resetKey;

  /// Under the keypad (e.g. "Forgot PIN?").
  final Widget? footer;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _digits = '';

  @override
  void didUpdateWidget(PinPad old) {
    super.didUpdateWidget(old);
    if (old.resetKey != widget.resetKey) _digits = '';
  }

  void _tap(String d) {
    if (!widget.enabled || _digits.length >= 4) return;
    setState(() => _digits += d);
    if (_digits.length == 4) {
      final pin = _digits;
      widget.onCompleted(pin);
    }
  }

  void _back() {
    if (!widget.enabled || _digits.isEmpty) return;
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget key(String d) =>
        _PadKey(key: ValueKey('pin-key-$d'), label: d, onTap: widget.enabled ? () => _tap(d) : null);
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight > 48 ? c.maxHeight - 48 : 0),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.title, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  Semantics(
                    label: '${_digits.length} of 4 digits entered',
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < 4; i++)
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 10),
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _digits.length ? scheme.primary : null,
                              border: Border.all(color: scheme.primary, width: 2),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: widget.message == null
                        ? null
                        : Text(
                            widget.message!,
                            key: const ValueKey('pin-message'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: widget.messageIsError ? scheme.error : null,
                            ),
                          ),
                  ),
                  const SizedBox(height: 8),
                  for (final row in const [
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9'],
                  ])
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final d in row) key(d)]),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      const SizedBox(width: 76, height: 76),
                      key('0'),
                      SizedBox(
                        width: 76,
                        height: 76,
                        child: IconButton(
                          key: const ValueKey('pin-back'),
                          tooltip: 'Delete',
                          iconSize: 30,
                          onPressed: widget.enabled ? _back : null,
                          icon: const Icon(Icons.backspace_outlined),
                        ),
                      ),
                    ],
                  ),
                  if (widget.footer != null) ...[const SizedBox(height: 12), widget.footer!],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PadKey extends StatelessWidget {
  const _PadKey({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(6),
      child: SizedBox(
        width: 76,
        height: 76,
        child: Material(
          color: onTap == null ? scheme.surfaceContainerHighest.withValues(alpha: 0.5) : scheme.surfaceContainerHighest,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w500,
                  color: onTap == null ? scheme.onSurface.withValues(alpha: 0.38) : scheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
