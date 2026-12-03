// Step-0 placeholder. Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are
// fixed (§2.10): the shell (package A) shows it.

import 'package:material_ui/material_ui.dart';

import '../services.dart';

/// First-launch setup: adult check → PIN ×2 → optional parent email → tools → done. Calls [onDone] after saving
/// settings with setupDone: true.
class SetupFlow extends StatelessWidget {
  const SetupFlow({super.key, required this.services, required this.onDone});

  final Services services;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: Text('Setup')));
  }
}
