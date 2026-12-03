// Step-0 placeholder. Owner: package A (docs/family-app/03-plan.md §4.A). The class name and constructor are fixed
// (§2.10): main.dart constructs it.

import 'package:material_ui/material_ui.dart';

import '../services.dart';

/// The app: routing between SetupFlow, Home, the tool screen and ParentArea, plus the lifecycle hooks.
class FamilyApp extends StatelessWidget {
  const FamilyApp({super.key, required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Torah Learning Tools',
      home: Scaffold(body: Center(child: Text('Torah Learning Tools'))),
    );
  }
}
