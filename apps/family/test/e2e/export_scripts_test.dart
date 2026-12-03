// Writes the real injected scripts for tool/contract_e2e/run.mjs. Runs only with TLT_EXPORT_SCRIPTS=<dir>
// (tool/contract_e2e.sh sets it); a normal `flutter test` skips it.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/shell/injected_script.dart';

void main() {
  final dir = Platform.environment['TLT_EXPORT_SCRIPTS'];

  test('export the injected scripts', () {
    final base = FamilySettings.initial().copyWith(setupDone: true);
    FamilySettings narrowed() {
      var s = base;
      s = s.withTool(
        ToolId.flashcards,
        s.tool(ToolId.flashcards).copyWith(prefs: const FlashcardsPrefs(listsOpenUpTo: 1, lockMix: true).toPrefs()),
      );
      s = s.withTool(
        ToolId.byheart,
        s.tool(ToolId.byheart).copyWith(prefs: const ByHeartPrefs(guestAllowed: false, libraryShown: false).toPrefs()),
      );
      return s;
    }

    final out = <String, Object?>{};
    for (final tool in [ToolId.byheart, ToolId.flashcards]) {
      out[toolKey(tool)] = {
        'origin': toolInfo(tool).origin,
        'defaults': buildInjectedScript(tool, base),
        'narrowed': buildInjectedScript(tool, narrowed()),
        'late': buildInjectedScript(tool, narrowed(), attachedEvent: true),
      };
    }
    File('$dir/scripts.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(out));
  }, skip: dir == null ? 'set TLT_EXPORT_SCRIPTS to export' : false);
}
