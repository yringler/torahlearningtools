import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/settings.dart';

void main() {
  group('catalog', () {
    test('eight tools in enum order, story library and the shiurim tools off', () {
      expect(catalog.map((t) => t.id), ToolId.values);
      expect(catalog.where((t) => !t.defaultEnabled).map((t) => t.id), [
        ToolId.storylibrary,
        ToolId.shiurim,
        ToolId.shiurimexplore,
        ToolId.shiurimcollections,
      ]);
      expect(catalogVersion, 2);
    });

    test('the native-audio tools are the shiurim and story tools, with the audio settings', () {
      expect(catalog.where((t) => t.nativeAudio).map((t) => t.id), [
        ToolId.kidsstories,
        ToolId.bedtimestories,
        ToolId.storylibrary,
        ToolId.shiurim,
        ToolId.shiurimexplore,
        ToolId.shiurimcollections,
      ]);
      for (final t in catalog.where((t) => t.nativeAudio)) {
        expect(t.settingKeys, audioSettingKeys, reason: t.name);
      }
    });

    test('hosts and origins', () {
      expect(toolInfo(ToolId.byheart).host, 'byheart.torahlearningtools.com');
      expect(toolInfo(ToolId.flashcards).origin, 'https://chederflashcards.torahlearningtools.com');
      for (final t in catalog) {
        expect(t.homeUrl.toString(), 'https://${t.host}/');
        expect(toolForHost(t.host), t.id);
        expect(toolForHost(t.host.toUpperCase()), t.id);
        for (final h in t.hosts) {
          expect(toolForHost(h), t.id);
        }
      }
      // No host belongs to two tools.
      final all = [for (final t in catalog) ...t.hosts];
      expect(all.toSet().length, all.length);
      expect(toolForHost('archive.shiurim.torahlearningtools.com'), ToolId.shiurim);
      expect(toolInfo(ToolId.shiurim).origins, {
        'https://shiurim.torahlearningtools.com',
        'https://archive.shiurim.torahlearningtools.com',
      });
      expect(toolForHost('torahlearningtools.com'), isNull);
      expect(toolForHost('evil.byheart.torahlearningtools.com'), isNull);
      expect(toolForHost('challenges.cloudflare.com'), isNull);
    });

    test('isInAppPage', () {
      for (final ok in [
        'https://torahlearningtools.com/privacy',
        'https://torahlearningtools.com/privacy.html',
        'https://torahlearningtools.com/delete-account',
        'https://torahlearningtools.com/delete-account.html#byheart',
        'https://TorahLearningTools.com/privacy?x=1',
      ]) {
        expect(isInAppPage(Uri.parse(ok)), isTrue, reason: ok);
      }
      for (final no in [
        'http://torahlearningtools.com/privacy',
        'https://torahlearningtools.com/',
        'https://torahlearningtools.com/privacy/extra',
        'https://www.torahlearningtools.com/privacy',
        'https://byheart.torahlearningtools.com/privacy',
        'https://torahlearningtools.com:8443/privacy',
        'https://user@torahlearningtools.com/privacy',
        'mailto:privacy@torahlearningtools.com',
      ]) {
        expect(isInAppPage(Uri.parse(no)), isFalse, reason: no);
      }
    });

    test('toolIdFromKey', () {
      expect(toolIdFromKey('bedtimestories'), ToolId.bedtimestories);
      expect(toolIdFromKey('newtool'), isNull);
    });
  });

  group('FamilySettings', () {
    test('initial: catalog defaults, no limits, setup not done', () {
      final s = FamilySettings.initial();
      expect(s.schema, 1);
      expect(s.catalogVersion, catalogVersion);
      expect(s.setupDone, isFalse);
      expect(s.newToolsNotice, isEmpty);
      expect(s.profile.dailyTotalMinutes, isNull);
      expect(s.profile.tools.keys, ToolId.values);
      for (final t in catalog) {
        expect(s.isEnabled(t.id), t.defaultEnabled);
        expect(s.tool(t.id).dailyMinutes, isNull);
        expect(s.tool(t.id).prefs, isEmpty);
      }
      expect(s.enabledTools, [ToolId.byheart, ToolId.flashcards, ToolId.kidsstories, ToolId.bedtimestories]);
      expect(s.byHeart, const ByHeartPrefs());
      expect(s.byHeart.fixedChildId, isNull);
      expect(s.byHeart.guestAllowed, isTrue);
      expect(s.byHeart.libraryShown, isTrue);
      expect(s.flashcards, const FlashcardsPrefs());
      expect(s.flashcards.listsOpenUpTo, isNull);
      expect(s.flashcards.lockMix, isFalse);
      expect(s.withCatalogUpgrade(), same(s));
    });

    test('JSON round trip in the 02 §5.1 shape', () {
      final base = FamilySettings.initial().copyWith(setupDone: true);
      final s = base
          .copyWith(profile: base.profile.copyWith(dailyTotalMinutes: () => 90))
          .withTool(
            ToolId.byheart,
            ToolSettings(enabled: true, prefs: const ByHeartPrefs(fixedChildId: 'c1').toPrefs()),
          )
          .withTool(
            ToolId.flashcards,
            ToolSettings(
              enabled: true,
              dailyMinutes: 20,
              prefs: const FlashcardsPrefs(listsOpenUpTo: 3, lockMix: true).toPrefs(),
            ),
          );
      final j = s.toJson();
      expect(j['schema'], 1);
      expect(j['setupDone'], isTrue);
      final profile = (j['profiles'] as Map)['default'] as Map;
      expect(profile['dailyTotalMinutes'], 90);
      expect((profile['tools'] as Map)['flashcards'], {
        'enabled': true,
        'dailyMinutes': 20,
        'prefs': {'listsOpenUpTo': 3, 'lockMix': true},
      });
      final back = FamilySettings.fromJson(j);
      expect(back, s);
      expect(back.flashcards, const FlashcardsPrefs(listsOpenUpTo: 3, lockMix: true));
      expect(back.byHeart.fixedChildId, 'c1');
    });

    test('fromJson of the 02 §5.1 example', () {
      final s = FamilySettings.fromJson({
        'schema': 1,
        'catalogVersion': 1,
        'setupDone': true,
        'profiles': {
          'default': {
            'dailyTotalMinutes': null,
            'tools': {
              'flashcards': {
                'enabled': true,
                'dailyMinutes': 20,
                'prefs': {'listsOpenUpTo': 3, 'lockMix': true},
              },
            },
          },
        },
        'newToolsNotice': [],
      });
      expect(s.setupDone, isTrue);
      expect(s.tool(ToolId.flashcards).dailyMinutes, 20);
      expect(s.flashcards, const FlashcardsPrefs(listsOpenUpTo: 3, lockMix: true));
      // Missing before the upgrade...
      expect(s.profile.tools.keys, [ToolId.flashcards]);
    });

    test('fromJson is lenient: absent, wrong types, unknown tools and keys', () {
      expect(FamilySettings.fromJson({}).withCatalogUpgrade(), FamilySettings.initial());
      final s = FamilySettings.fromJson({
        'schema': 'x',
        'catalogVersion': null,
        'setupDone': 'yes',
        'profiles': {
          'default': {
            'dailyTotalMinutes': 0,
            'tools': {
              'newtool': {'enabled': true},
              'byheart': {
                'enabled': 'no',
                'dailyMinutes': -5,
                'prefs': {'deviceChild': 7, 'guestAllowed': 'no', 'unknownKey': true, 'lockMix': true},
              },
              'flashcards': {
                'enabled': false,
                'dailyMinutes': 12.5,
                'prefs': {'listsOpenUpTo': 0},
              },
              'kidsstories': 'garbage',
            },
          },
        },
        'newToolsNotice': ['newtool', 'storylibrary', 3],
      });
      expect(s.schema, 1);
      expect(s.catalogVersion, 0);
      expect(s.setupDone, isFalse);
      expect(s.profile.dailyTotalMinutes, isNull);
      expect(s.profile.tools.keys.toSet(), {ToolId.byheart, ToolId.flashcards, ToolId.kidsstories});
      expect(s.tool(ToolId.byheart).enabled, isTrue); // catalog default
      expect(s.tool(ToolId.byheart).dailyMinutes, isNull);
      expect(s.tool(ToolId.byheart).prefs.keys.toSet(), {'deviceChild', 'guestAllowed'});
      expect(s.byHeart, const ByHeartPrefs());
      expect(s.tool(ToolId.flashcards).enabled, isFalse);
      expect(s.tool(ToolId.flashcards).dailyMinutes, isNull);
      expect(s.flashcards.listsOpenUpTo, isNull);
      expect(s.tool(ToolId.kidsstories), ToolSettings.catalogDefault(ToolId.kidsstories));
      expect(s.newToolsNotice, [ToolId.storylibrary]);
    });

    test('a tool added by an update arrives off, with a notice, once set up', () {
      final old = FamilySettings.fromJson({
        'schema': 1,
        'catalogVersion': 0,
        'setupDone': true,
        'profiles': {
          'default': {
            'tools': {
              for (final id in [ToolId.byheart, ToolId.flashcards, ToolId.kidsstories, ToolId.bedtimestories])
                id.name: {'enabled': true},
            },
          },
        },
      });
      final up = old.withCatalogUpgrade();
      expect(up.catalogVersion, catalogVersion);
      expect(up.isEnabled(ToolId.storylibrary), isFalse);
      expect(up.isEnabled(ToolId.shiurim), isFalse);
      expect(up.newToolsNotice, [
        ToolId.storylibrary,
        ToolId.shiurim,
        ToolId.shiurimexplore,
        ToolId.shiurimcollections,
      ]);
      expect(up.isEnabled(ToolId.byheart), isTrue);
      // Idempotent.
      expect(up.withCatalogUpgrade(), same(up));
    });

    test('an existing story tool gets the audio defaults (on, on) and keeps its enabled state', () {
      // Installs from before the story tools had native audio: their prefs are {} (or absent).
      final old = FamilySettings.fromJson({
        'schema': 1,
        'catalogVersion': 2,
        'setupDone': true,
        'profiles': {
          'default': {
            'tools': {
              'kidsstories': {'enabled': true, 'prefs': <String, Object?>{}},
              'bedtimestories': {'enabled': false},
            },
          },
        },
      }).withCatalogUpgrade();
      expect(old.isEnabled(ToolId.kidsstories), isTrue);
      expect(old.isEnabled(ToolId.bedtimestories), isFalse);
      expect(old.audio(ToolId.kidsstories), const AudioPrefs());
      expect(old.audio(ToolId.bedtimestories), const AudioPrefs(downloads: true, backgroundAudio: true));
      expect(old.newToolsNotice, isNot(contains(ToolId.kidsstories)));
    });

    test('a parent switch saved for a story tool is kept, and only its own audio keys are read', () {
      final s = FamilySettings.fromJson({
        'schema': 1,
        'catalogVersion': 2,
        'setupDone': true,
        'profiles': {
          'default': {
            'tools': {
              'storylibrary': {
                'enabled': true,
                'prefs': {'downloads': false, 'lockMix': true},
              },
            },
          },
        },
      }).withCatalogUpgrade();
      expect(s.audio(ToolId.storylibrary), const AudioPrefs(downloads: false, backgroundAudio: true));
      expect(s.tool(ToolId.storylibrary).prefs, {'downloads': false});
    });

    test('a new tool that is on by default still arrives off after setup', () {
      final old = FamilySettings.initial().copyWith(
        setupDone: true,
        mode: FamilyMode.child,
        profile: FamilySettings.initial().profile.copyWith(
          tools: {...FamilySettings.initial().profile.tools}..remove(ToolId.kidsstories),
        ),
      );
      final up = old.withCatalogUpgrade();
      expect(up.isEnabled(ToolId.kidsstories), isFalse);
      expect(up.newToolsNotice, [ToolId.kidsstories]);
    });

    test('before setup is done a missing tool gets its catalog default and no notice', () {
      final s = FamilySettings.fromJson({'setupDone': false}).withCatalogUpgrade();
      expect(s.isEnabled(ToolId.kidsstories), isTrue);
      expect(s.isEnabled(ToolId.storylibrary), isFalse);
      expect(s.newToolsNotice, isEmpty);
    });

    test('prefs helpers', () {
      const bh = ByHeartPrefs(fixedChildId: 'abc', guestAllowed: false);
      expect(ByHeartPrefs.fromPrefs(bh.toPrefs()), bh);
      expect(bh.copyWith(fixedChildId: () => null).fixedChildId, isNull);
      expect(ByHeartPrefs.fromPrefs({'deviceChild': ''}).fixedChildId, isNull);
      const fc = FlashcardsPrefs(listsOpenUpTo: 5);
      expect(FlashcardsPrefs.fromPrefs(fc.toPrefs()), fc);
      expect(fc.copyWith(listsOpenUpTo: () => null).listsOpenUpTo, isNull);
      expect(FlashcardsPrefs.fromPrefs({'listsOpenUpTo': 2.0}).listsOpenUpTo, 2);
    });

    test('values are immutable', () {
      final s = FamilySettings.initial();
      expect(() => s.profile.tools[ToolId.byheart] = const ToolSettings(enabled: false), throwsUnsupportedError);
      expect(() => s.newToolsNotice.add(ToolId.byheart), throwsUnsupportedError);
      final t = ToolSettings(
        enabled: true,
        prefs: const ByHeartPrefs().toPrefs(),
      ).copyWith(prefs: {'guestAllowed': false});
      expect(() => t.prefs['x'] = 1, throwsUnsupportedError);
    });
  });
}
