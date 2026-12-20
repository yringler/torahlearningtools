import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/contract.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/core/time.dart';

/// Golden fixtures shared with the web apps' tests (contract/fixtures/).
Map<String, Object?> fixture(String name) =>
    jsonDecode(File('contract/fixtures/$name').readAsStringSync()) as Map<String, Object?>;

void main() {
  test('contract version matches the TS contract', () {
    final ts = File('contract/tlt-family.ts').readAsStringSync();
    expect(ts, contains('export const TLT_FAMILY_CONTRACT = $contractVersion as const;'));
  });

  test('the ToolId strings match the TS contract', () {
    final ts = File('contract/tlt-family.ts').readAsStringSync();
    final decl = RegExp(r'export type ToolId =([^;]*);').firstMatch(ts)!.group(1)!;
    final ids = RegExp(r'"([a-z]+)"').allMatches(decl).map((m) => m.group(1));
    expect(ids, ToolId.values.map((id) => id.name));
  });

  group('initPayload (fixtures/init.json)', () {
    final cases = (fixture('init.json')['cases'] as List).cast<Map<String, Object?>>();
    for (final c in cases) {
      test(c['name'] as String, () {
        final tool = toolIdFromKey(c['tool'] as String)!;
        final settings = FamilySettings.fromJson(c['settings'] as Map<String, Object?>).withCatalogUpgrade();
        final payload = initPayload(tool, settings, platform: c['platform'] as String, version: c['version'] as String);
        expect(payload, c['expected']);
        // What the injected script embeds must survive a JSON round trip unchanged.
        expect(jsonDecode(jsonEncode(payload)), c['expected']);
        expect(settingsPayload(tool, settings), (c['expected'] as Map)['settings']);
      });
    }
  });

  test('settingsPayload keys are the catalog settingKeys', () {
    final s = FamilySettings.initial();
    for (final t in catalog) {
      expect(settingsPayload(t.id, s).keys.toSet(), t.settingKeys, reason: t.name);
    }
  });

  test('story tools get the audio settings; the others keep their shape', () {
    final s = FamilySettings.initial().withTool(
      ToolId.storylibrary,
      FamilySettings.initial().tool(ToolId.storylibrary).copyWith(prefs: {'downloads': false}),
    );
    for (final id in [ToolId.kidsstories, ToolId.bedtimestories, ToolId.storylibrary]) {
      expect(settingsPayload(id, s), {
        'downloads': id != ToolId.storylibrary,
        'backgroundAudio': true,
      }, reason: id.name);
    }
  });

  group('ToShell.parse (fixtures/to_shell.json)', () {
    final f = fixture('to_shell.json');
    for (final c in (f['valid'] as List).cast<Map<String, Object?>>()) {
      test('valid ${jsonEncode(c['message'])}', () {
        final msg = ToShell.parse(jsonEncode(c['message']));
        expect(msg, isNotNull);
        expect(msg!.toJson(), c['expected']);
      });
    }
    for (final raw in (f['invalid'] as List).cast<String>()) {
      test('invalid $raw', () => expect(ToShell.parse(raw), isNull));
    }
  });

  group('ToShell.parse types and limits', () {
    test('subclasses', () {
      expect(
        ToShell.parse('{"type":"ready","contract":1,"supports":["lockMix"]}'),
        const Ready(contract: 1, supports: {'lockMix'}),
      );
      expect(
        ToShell.parse('{"type":"activity","text":"t","kind":"waiting"}'),
        const Activity(text: 't', kind: 'waiting'),
      );
      expect(ToShell.parse('{"type":"busy","busy":true}'), const Busy(busy: true));
      expect(ToShell.parse('{"type":"parentNeeded","reason":"other"}'), const ParentNeeded(reason: 'other'));
      expect(
        ToShell.parse('{"type":"children","children":[{"id":"a","name":"b"}]}'),
        const Children(children: [(id: 'a', name: 'b')]),
      );
      expect(ToShell.parse('{"__shell":"media","playing":false}'), const ShellMedia(playing: false));
    });

    test('long display text is cut', () {
      final msg = ToShell.parse(jsonEncode({'type': 'activity', 'text': 'x' * 500, 'kind': 'lesson'})) as Activity;
      expect(msg.text.length, maxActivityTextLength);
      final kids = ToShell.parse(
        jsonEncode({
          'type': 'children',
          'children': [
            for (var i = 0; i < 80; i++) {'id': 'c$i', 'name': 'n' * 100},
          ],
        }),
      ) as Children;
      expect(kids.children.length, maxChildren);
      expect(kids.children.first.name.length, maxChildNameLength);
    });

    test('a surrogate pair is never split', () {
      final text = '${'x' * (maxActivityTextLength - 1)}😀';
      final msg = ToShell.parse(jsonEncode({'type': 'activity', 'text': text, 'kind': 'lesson'})) as Activity;
      expect(msg.text, 'x' * (maxActivityTextLength - 1));
    });

    test('oversized messages are dropped', () {
      final big = jsonEncode({'type': 'busy', 'busy': true, 'pad': 'x' * maxMessageLength});
      expect(ToShell.parse(big), isNull);
    });
  });

  test('fromShell payloads (fixtures/from_shell.json)', () {
    final f = fixture('from_shell.json');
    expect(fromShellTime(const TimeState(secondsLeft: 754, warning: false, exhausted: false)), f['time-limited']);
    expect(fromShellTime(const TimeState(secondsLeft: 90, warning: true, exhausted: false)), f['time-warning']);
    expect(fromShellTime(const TimeState(secondsLeft: 0, warning: false, exhausted: true)), f['time-exhausted']);
    expect(fromShellTime(TimeState.unlimited), f['time-unlimited']);
    expect(fromShellStopping(), f['stopping']);
    expect(fromShellParentResult(true), f['parentResult-ok']);
    expect(fromShellParentResult(false), f['parentResult-refused']);
    expect(fromShellAttached(), f['attached']);
    expect(
      fromShellAudioPlayer(
        session: 'p1',
        id: '5411',
        state: AudioPlayerState.playing,
        position: 12.5,
        duration: 3600,
        rate: 1.25,
        local: true,
      ),
      f['audio-player'],
    );
    expect(
      fromShellAudioPlayer(
        session: 'p1',
        id: '5411',
        state: AudioPlayerState.idle,
        position: 0,
        duration: null,
        rate: 1,
        local: false,
      ),
      f['audio-player-idle'],
    );
    expect(
      fromShellAudioDownloads([
        (id: '5411', status: DownloadStatus.done, progress: 1),
        (id: 'h-77', status: DownloadStatus.downloading, progress: 0.25),
        (id: 'o-9', status: DownloadStatus.queued, progress: null),
        (id: 'z-3', status: DownloadStatus.failed, progress: null),
      ]),
      f['audio-downloads'],
    );
  });

  test('TLTFamily.audio only for native-audio tools, and only when the player started', () {
    final s = FamilySettings.initial();
    for (final t in catalog) {
      expect(
        initPayload(t.id, s, platform: 'ios', version: '1').containsKey('audio'),
        t.nativeAudio,
        reason: t.name,
      );
      expect(initPayload(t.id, s, platform: 'ios', version: '1', nativeAudio: false).containsKey('audio'), isFalse);
    }
  });

  test('the audio message and state names match the TS contract', () {
    final ts = File('contract/tlt-family.ts').readAsStringSync();
    final states = RegExp(r'export type AudioPlayerState =([^;]*);').firstMatch(ts)!.group(1)!;
    expect(RegExp(r'"([a-z]+)"').allMatches(states).map((m) => m.group(1)), AudioPlayerState.values.map((v) => v.name));
    final status = RegExp(r'readonly status: ([^;]*);').firstMatch(ts)!.group(1)!;
    expect(RegExp(r'"([a-z]+)"').allMatches(status).map((m) => m.group(1)), DownloadStatus.values.map((v) => v.name));
    for (final a in AudioControl.actions) {
      expect(ts, contains('"$a"'));
    }
  });

  test('the web copies of the contract are byte-identical', () {
    final canonical = File('contract/tlt-family.ts').readAsBytesSync();
    for (final copy in ['../cheder-flashcards/src/family/contract.ts', '../baalpeh/src/family/contract.ts']) {
      final f = File(copy);
      if (!f.existsSync()) continue; // only the family app is checked out
      expect(f.readAsBytesSync(), canonical, reason: copy);
    }
  });
}
