// STUB (package 1 worktree only). Package 2 owns this file and replaces it on merge: take their version, keep the
// constructor. The real page is the open-mode Parents page (05-open-mode §2.3): status, set-up entry, About.

import 'package:material_ui/material_ui.dart';

import '../services.dart';

class OpenParentsPage extends StatelessWidget {
  const OpenParentsPage({super.key, required this.services, required this.onSetUp, required this.onExit});

  final Services services;
  final VoidCallback onSetUp;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Parents'),
      leading: BackButton(onPressed: onExit),
    ),
    body: Center(
      child: FilledButton(onPressed: onSetUp, child: const Text('Set up parental controls')),
    ),
  );
}
