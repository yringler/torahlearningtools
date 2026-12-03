// Step-0 placeholder. Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are
// fixed (§2.10): the shell (package A) shows it after ParentGate succeeds and session.unlockedNow().

import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../services.dart';

/// The parent area. [onExit] when the parent leaves it or the session locks; [onOpenTool] to open a tool from it.
class ParentArea extends StatelessWidget {
  const ParentArea({super.key, required this.services, required this.onExit, required this.onOpenTool});

  final Services services;
  final VoidCallback onExit;
  final void Function(ToolId) onOpenTool;

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: Text('Parents')));
  }
}
