// STUB (package 1 worktree only). Package 2 owns this file and replaces it on merge: take their version, keep the
// signature. The real gate asks the multiplication question (05-open-mode §2.4). This stub always refuses, so nothing
// opens outside the app until package 2 lands.

import 'package:flutter/widgets.dart';

import '../../core/parent_auth.dart';

class AdultCheckGate implements ParentGate {
  const AdultCheckGate();

  @override
  Future<bool> unlock(BuildContext context, {required String reason}) async => false;
}
