import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/core/change_log.dart';
import 'package:tlt_family/core/settings.dart';

/// [s] without the tools in [ids] (as an app update would leave them).
FamilySettings _withoutTools(FamilySettings s, Set<ToolId> ids) =>
    s.copyWith(profile: s.profile.copyWith(tools: {...s.profile.tools}..removeWhere((id, _) => ids.contains(id))));

const _newTools = {ToolId.storylibrary, ToolId.shiurim};

void main() {
  group('FamilyMode JSON migration', () {
    test('enum order and JSON value is the name', () {
      expect(FamilyMode.values, [FamilyMode.unchosen, FamilyMode.open, FamilyMode.child]);
      final j = FamilySettings.initial().copyWith(mode: FamilyMode.open).toJson();
      expect(j['mode'], 'open');
      expect(j['setupPromptDismissed'], isFalse);
    });

    test('existing install (setupDone, no mode field) reads as child', () {
      final s = FamilySettings.fromJson({'setupDone': true});
      expect(s.mode, FamilyMode.child);
      expect(s.setupDone, isTrue);
    });

    test('no mode field and setupDone false reads as unchosen', () {
      expect(FamilySettings.fromJson({'setupDone': false}).mode, FamilyMode.unchosen);
      expect(FamilySettings.fromJson({}).mode, FamilyMode.unchosen);
      expect(FamilySettings.fromJson({}).setupPromptDismissed, isFalse);
    });

    test('an explicit mode wins over the migration', () {
      expect(FamilySettings.fromJson({'setupDone': true, 'mode': 'open'}).mode, FamilyMode.open);
      expect(FamilySettings.fromJson({'setupDone': false, 'mode': 'child'}).mode, FamilyMode.child);
      expect(FamilySettings.fromJson({'setupDone': true, 'mode': 'unchosen'}).mode, FamilyMode.unchosen);
    });

    test('an unknown or wrong-typed mode falls back to the migration', () {
      expect(FamilySettings.fromJson({'setupDone': true, 'mode': 'bogus'}).mode, FamilyMode.child);
      expect(FamilySettings.fromJson({'setupDone': false, 'mode': 7}).mode, FamilyMode.unchosen);
    });

    test('setupPromptDismissed reads only a true bool', () {
      expect(FamilySettings.fromJson({'setupPromptDismissed': true}).setupPromptDismissed, isTrue);
      expect(FamilySettings.fromJson({'setupPromptDismissed': 'yes'}).setupPromptDismissed, isFalse);
    });

    test('round trip keeps every mode and the dismissed flag', () {
      for (final m in FamilyMode.values) {
        for (final dismissed in [true, false]) {
          final s = FamilySettings.initial().copyWith(
            mode: m,
            setupDone: m == FamilyMode.child,
            setupPromptDismissed: dismissed,
          );
          final back = FamilySettings.fromJson(s.toJson());
          expect(back, s, reason: '$m $dismissed');
          expect(back.mode, m);
          expect(back.setupPromptDismissed, dismissed);
        }
      }
    });

    test('mode and the dismissed flag take part in equality', () {
      final base = FamilySettings.initial();
      expect(base.copyWith(mode: FamilyMode.open), isNot(base));
      expect(base.copyWith(setupPromptDismissed: true), isNot(base));
      expect(base.copyWith(mode: FamilyMode.open).hashCode, base.copyWith(mode: FamilyMode.open).hashCode);
    });

    test('a mode change keeps the stored tools, limits and prefs', () {
      final child = FamilySettings.initial()
          .copyWith(setupDone: true, mode: FamilyMode.child)
          .withTool(ToolId.storylibrary, const ToolSettings(enabled: true, dailyMinutes: 15));
      final open = child.copyWith(mode: FamilyMode.open);
      expect(open.profile, child.profile);
      expect(open.tool(ToolId.storylibrary).dailyMinutes, 15);
      final back = open.copyWith(mode: FamilyMode.child);
      expect(back, child);
    });
  });

  group('withCatalogUpgrade by mode', () {
    test('child (setup done): new tools arrive off, listed once in newToolsNotice', () {
      final old = _withoutTools(FamilySettings.initial().copyWith(setupDone: true, mode: FamilyMode.child), _newTools);
      final up = old.withCatalogUpgrade();
      expect(up.catalogVersion, catalogVersion);
      expect(up.isEnabled(ToolId.storylibrary), isFalse);
      expect(up.isEnabled(ToolId.shiurim), isFalse);
      expect(up.newToolsNotice, [ToolId.storylibrary, ToolId.shiurim]);
      expect(up.mode, FamilyMode.child);
    });

    test('open: new tools arrive on, no notice', () {
      final old = _withoutTools(FamilySettings.initial().copyWith(setupDone: true, mode: FamilyMode.open), _newTools);
      final up = old.withCatalogUpgrade();
      expect(up.catalogVersion, catalogVersion);
      expect(up.isEnabled(ToolId.storylibrary), isTrue);
      expect(up.isEnabled(ToolId.shiurim), isTrue);
      expect(up.newToolsNotice, isEmpty);
      expect(up.withCatalogUpgrade(), same(up));
    });

    test('unchosen: new tools get their catalog default, no notice', () {
      final old = _withoutTools(FamilySettings.initial(), _newTools);
      final up = old.withCatalogUpgrade();
      expect(up.isEnabled(ToolId.storylibrary), isFalse);
      expect(up.isEnabled(ToolId.kidsstories), isTrue);
      expect(up.newToolsNotice, isEmpty);
    });

    test('an install from before modes (setupDone, no mode) upgrades as child, unchanged', () {
      final old = FamilySettings.fromJson({
        'setupDone': true,
        'profiles': {
          'default': {
            'tools': {
              for (final id in [ToolId.byheart, ToolId.flashcards]) id.name: {'enabled': true},
            },
          },
        },
      });
      final up = old.withCatalogUpgrade();
      expect(up.mode, FamilyMode.child);
      expect(up.isEnabled(ToolId.kidsstories), isFalse);
      expect(up.newToolsNotice, contains(ToolId.kidsstories));
    });
  });

  group('effectiveEnabled', () {
    test('open mode: every catalog tool, whatever the stored choice', () {
      final s = FamilySettings.initial()
          .copyWith(mode: FamilyMode.open)
          .withTool(ToolId.byheart, const ToolSettings(enabled: false));
      for (final t in catalog) {
        expect(s.effectiveEnabled(t.id), isTrue, reason: t.id.name);
      }
      expect(s.isEnabled(ToolId.byheart), isFalse); // stored value untouched
    });

    test('child mode: the stored choice', () {
      final s = FamilySettings.initial().copyWith(setupDone: true, mode: FamilyMode.child);
      for (final t in catalog) {
        expect(s.effectiveEnabled(t.id), s.isEnabled(t.id), reason: t.id.name);
      }
      expect(s.effectiveEnabled(ToolId.storylibrary), isFalse);
      expect(s.effectiveEnabled(ToolId.byheart), isTrue);
    });

    test('unchosen: the stored choice', () {
      final s = FamilySettings.initial();
      expect(s.mode, FamilyMode.unchosen);
      expect(s.effectiveEnabled(ToolId.storylibrary), isFalse);
      expect(s.effectiveEnabled(ToolId.kidsstories), isTrue);
    });

    test('enabledTools keeps its meaning (stored choice, not the open-mode override)', () {
      final s = FamilySettings.initial().copyWith(mode: FamilyMode.open);
      expect(s.enabledTools, [ToolId.byheart, ToolId.flashcards, ToolId.kidsstories, ToolId.bedtimestories]);
    });
  });

  group('change log kinds', () {
    test('parental_on and parental_off', () {
      expect(LogKind.parentalOn, 'parental_on');
      expect(LogKind.parentalOff, 'parental_off');
      expect({LogKind.parentalOn, LogKind.parentalOff}.length, 2);
    });
  });
}
