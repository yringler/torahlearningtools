import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/allowed_hosts.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/contract.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';
import 'package:tlt_family/shell/injected_script.dart';

/// The JSON after `var <name> = ` up to the end of that line's statement.
Object? embedded(String script, String name) {
  final line = script.split('\n').firstWhere((l) => l.trimLeft().startsWith('var $name = '));
  final json = line.trimLeft().substring('var $name = '.length);
  expect(json.endsWith(';'), isTrue, reason: line);
  return jsonDecode(json.substring(0, json.length - 1));
}

void main() {
  final base = FamilySettings.initial().copyWith(setupDone: true);

  test('the payload is valid JSON equal to initPayload', () {
    for (final tool in ToolId.values) {
      final script = buildInjectedScript(tool, base, platform: 'ios', version: '9.9.9');
      expect(embedded(script, 'DATA'), initPayload(tool, base, platform: 'ios', version: '9.9.9'));
      expect(embedded(script, 'ORIGINS'), toolInfo(tool).origins.toList());
      expect(embedded(script, 'ATTACHED'), false);
    }
  });

  test('TLTFamily.audio is set, frozen, before the global is frozen; only for native-audio tools', () {
    final shiurim = buildInjectedScript(ToolId.shiurim, base);
    final define = shiurim.indexOf('if (DATA.audio) global.audio = deepFreeze(DATA.audio);');
    expect(define, greaterThan(0));
    expect(define, lessThan(shiurim.indexOf('Object.freeze(global);')));
    expect((embedded(shiurim, 'DATA')! as Map)['audio'], {'version': audioContractVersion});
    expect((embedded(buildInjectedScript(ToolId.flashcards, base), 'DATA')! as Map).containsKey('audio'), isFalse);
    final off = buildInjectedScript(ToolId.shiurim, base, nativeAudio: false);
    expect((embedded(off, 'DATA')! as Map).containsKey('audio'), isFalse);
  });

  test('the origin and main-frame checks come before anything is defined', () {
    final script = buildInjectedScript(ToolId.flashcards, base);
    final originCheck = script.indexOf('if (ORIGINS.indexOf(window.location.origin) < 0) return;');
    final frameCheck = script.indexOf('if (window.top !== window) return;');
    expect(originCheck, greaterThan(0));
    expect(frameCheck, greaterThan(originCheck));
    for (final later in [
      "define('TLTFamily'",
      "define('__tltFamilyPush'",
      "define('__tltFamilyPausePlayback'",
      'var DATA',
    ]) {
      expect(script.indexOf(later), greaterThan(frameCheck), reason: later);
    }
    expect(embedded(script, 'ORIGINS'), ['https://chederflashcards.torahlearningtools.com']);
    expect(embedded(buildInjectedScript(ToolId.shiurim, base), 'ORIGINS'), [
      'https://shiurim.torahlearningtools.com',
      'https://archive.shiurim.torahlearningtools.com',
    ]);
  });

  test('the page CSP is added after the origin and frame checks, before the global', () {
    final script = buildInjectedScript(ToolId.byheart, base);
    final csp = script.indexOf("m.httpEquiv = 'Content-Security-Policy';");
    expect(csp, greaterThan(script.indexOf('if (window.top !== window) return;')));
    expect(csp, lessThan(script.indexOf("define('TLTFamily'")));
    expect(embedded(script, 'CSP'), AllowedHosts.pageCsp());
  });

  test('the page CSP comes from the allowlist: media, connect and frames are confined to it', () {
    final csp = AllowedHosts.pageCsp();
    final directives = {
      for (final d in csp.split(';').map((d) => d.trim()).where((d) => d.isNotEmpty))
        d.split(' ').first: d.split(' ').skip(1).toList(),
    };
    expect(directives['frame-src'], ["'self'"]);
    expect(directives['object-src'], ["'none'"]);
    expect(directives['media-src'], containsAll(["'self'", 'blob:', 'https://storiesmedia.torahlearningtools.com']));
    expect(directives['media-src'], contains('https://dcs-cached.megaphone.fm'));
    expect(directives['connect-src'], contains('https://stats.torahlearningtools.com'));
    expect(directives['connect-src'], contains('https://storiesmedia.torahlearningtools.com'));
    expect(csp, isNot(contains('challenges.cloudflare.com')));
    expect(csp, isNot(contains('*')));
  });

  test('page-controlled strings enter only through jsonEncode', () {
    const nasty = 'a"b\'c\\d</script>\u2028\u2029\n\${x}`';
    final s = base.withTool(
      ToolId.byheart,
      base.tool(ToolId.byheart).copyWith(prefs: const ByHeartPrefs(fixedChildId: nasty).toPrefs()),
    );
    final script = buildInjectedScript(ToolId.byheart, s);
    final data = embedded(script, 'DATA')! as Map<String, Object?>;
    final settings = data['settings']! as Map<String, Object?>;
    expect(settings['deviceChild'], {'kind': 'fixed', 'childId': nasty});
    // No raw line terminators inside the literal.
    final line = script.split('\n').firstWhere((l) => l.trimLeft().startsWith('var DATA = '));
    expect(line.contains('\u2028') || line.contains('\u2029'), isFalse);
  });

  test('the late-injection variant dispatches attached', () {
    final script = buildInjectedScript(ToolId.byheart, base, attachedEvent: true);
    expect(embedded(script, 'ATTACHED'), true);
    expect(script, contains("if (ATTACHED) dispatch({ type: 'attached' });"));
  });

  test('both native channels are named as the plugin names them', () {
    final script = buildInjectedScript(ToolId.byheart, base);
    expect(script, contains('window.webkit.messageHandlers.tltFamily'));
    expect(script, contains('window.tltFamilyNative'));
  });

  test('pushScript wraps a FromShell message as JSON', () {
    final js = pushScript(fromShellTime(const TimeState(secondsLeft: 90, warning: true, exhausted: false)));
    expect(js, startsWith('window.__tltFamilyPush && window.__tltFamilyPush('));
    final json = js.substring(js.indexOf('(', js.indexOf('&&')) + 1, js.length - 2);
    expect(jsonDecode(json), {
      'type': 'time',
      'time': {'secondsLeft': 90, 'warning': true},
    });
    expect(pushScript(fromShellParentResult(false)), contains('{"type":"parentResult","ok":false}'));
  });

  test('jsLiteral escapes U+2028 and U+2029', () {
    expect(jsLiteral('a\u2028b\u2029c'), r'"a\u2028b\u2029c"');
    expect(jsonDecode(jsLiteral('a\u2028b')), 'a\u2028b');
  });
}
