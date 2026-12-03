// Owner: package B.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/settings.dart';

/// Rebuilds with [SettingsStore.current] whenever the store saves.
class SettingsBuilder extends StatefulWidget {
  const SettingsBuilder({super.key, required this.store, required this.builder});

  final SettingsStore store;
  final Widget Function(BuildContext context, FamilySettings settings) builder;

  @override
  State<SettingsBuilder> createState() => _SettingsBuilderState();
}

class _SettingsBuilderState extends State<SettingsBuilder> {
  StreamSubscription<FamilySettings>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.store.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.store.current);
}
