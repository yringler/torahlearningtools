// Owner: package B. Layout bits shared by the parent screens.

import 'package:material_ui/material_ui.dart';

/// A scrolling, centred column at most 480 wide with a 24 px margin.
class PaddedColumn extends StatelessWidget {
  const PaddedColumn({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ),
  );
}

/// Text in the theme's error colour.
class ErrorText extends StatelessWidget {
  const ErrorText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(color: Theme.of(context).colorScheme.error));
}
