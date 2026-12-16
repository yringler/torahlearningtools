// FROZEN in step 0 (docs/family-app/03-plan.md §2.6). Ask the integrator to change it.
//
// The Dart mirror of contract/tlt-family.ts (docs/family-app/02-technical.md §3.2). Golden fixtures in
// contract/fixtures/ are checked by test/core/contract_test.dart.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'catalog.dart';
import 'settings.dart';
import 'time.dart';

/// TLT_FAMILY_CONTRACT. Changes only for breaking changes.
const int contractVersion = 1;

/// Messages longer than this (in UTF-16 code units of the JSON string) are dropped unparsed.
const int maxMessageLength = 64 * 1024;

/// Display-only text from pages is cut to these lengths.
const int maxActivityTextLength = 200;
const int maxChildNameLength = 60;
const int maxChildIdLength = 100;
const int maxChildren = 50;
const int maxSupports = 32;
const int maxSupportKeyLength = 40;

/// The data part of `window.TLTFamily` (everything but `post`): {contract, shell, tool, settings, time: null}.
Map<String, Object?> initPayload(ToolId tool, FamilySettings s, {required String platform, required String version}) =>
    {
      'contract': contractVersion,
      'shell': {'platform': platform, 'version': version},
      'tool': toolKey(tool),
      'settings': settingsPayload(tool, s),
      'time': null,
    };

/// ToolSettingsMap[tool]: By Heart and Flashcards get their full settings object; the story and shiurim tools `{}`.
Map<String, Object?> settingsPayload(ToolId tool, FamilySettings s) {
  switch (tool) {
    case ToolId.byheart:
      final p = s.byHeart;
      return {
        SettingKey.deviceChild: p.fixedChildId == null ? {'kind': 'ask'} : {'kind': 'fixed', 'childId': p.fixedChildId},
        SettingKey.guestAllowed: p.guestAllowed,
        SettingKey.libraryShown: p.libraryShown,
      };
    case ToolId.flashcards:
      final p = s.flashcards;
      return {SettingKey.listsOpenUpTo: p.listsOpenUpTo, SettingKey.lockMix: p.lockMix};
    case ToolId.kidsstories:
    case ToolId.bedtimestories:
    case ToolId.storylibrary:
    case ToolId.shiurim:
    case ToolId.shiurimexplore:
    case ToolId.shiurimcollections:
      return {};
  }
}

/// Contract TimeState: {secondsLeft, warning}.
Map<String, Object?> timePayload(TimeState t) => {'secondsLeft': t.secondsLeft, 'warning': t.warning};

/// FromShell `time`.
Map<String, Object?> fromShellTime(TimeState t) => {'type': 'time', 'time': timePayload(t)};

/// FromShell `stopping`: the time's-up screen goes up now; save.
Map<String, Object?> fromShellStopping() => {'type': 'stopping'};

/// FromShell `parentResult`: the answer to parentNeeded.
Map<String, Object?> fromShellParentResult(bool ok) => {'type': 'parentResult', 'ok': ok};

/// FromShell `attached`: late injection fallback.
Map<String, Object?> fromShellAttached() => {'type': 'attached'};

/// A page → shell message (contract ToShell, plus the shell's internal media message). Untrusted: [parse] accepts
/// only well-formed messages, and every value is display-only or can only make things stricter.
@immutable
sealed class ToShell {
  const ToShell();

  /// null for anything that isn't valid JSON, isn't an object, has an unknown type, has wrong field types, or is
  /// longer than [maxMessageLength]. Display text is trimmed and cut to the max lengths above.
  static ToShell? parse(String json) {
    if (json.length > maxMessageLength) return null;
    final Object? j;
    try {
      j = jsonDecode(json);
    } on FormatException {
      return null;
    }
    if (j is! Map<String, Object?>) return null;
    if (j['__shell'] == 'media') {
      final playing = j['playing'];
      return playing is bool ? ShellMedia(playing: playing) : null;
    }
    switch (j['type']) {
      case 'ready':
        final contract = j['contract'];
        final supports = j['supports'];
        if (contract is! int || supports is! List) return null;
        final keys = <String>{};
        for (final k in supports) {
          if (k is! String) return null;
          if (k.isNotEmpty && k.length <= maxSupportKeyLength && keys.length < maxSupports) keys.add(k);
        }
        return Ready(contract: contract, supports: Set.unmodifiable(keys));
      case 'activity':
        final text = j['text'];
        final kind = j['kind'];
        if (text is! String || kind is! String || !Activity.kinds.contains(kind)) return null;
        return Activity(text: _cut(text, maxActivityTextLength), kind: kind);
      case 'busy':
        final busy = j['busy'];
        return busy is bool ? Busy(busy: busy) : null;
      case 'parentNeeded':
        final reason = j['reason'];
        if (reason is! String) return null;
        return ParentNeeded(reason: ParentNeeded.reasons.contains(reason) ? reason : 'other');
      case 'children':
        final list = j['children'];
        if (list is! List) return null;
        final children = <({String id, String name})>[];
        for (final c in list) {
          if (c is! Map) return null;
          final id = c['id'];
          final name = c['name'];
          if (id is! String || name is! String) return null;
          if (id.isEmpty || id.length > maxChildIdLength) continue;
          if (children.length < maxChildren) children.add((id: id, name: _cut(name, maxChildNameLength)));
        }
        return Children(children: List.unmodifiable(children));
      default:
        return null;
    }
  }

  /// The normalized message as JSON (for logs and golden tests).
  Map<String, Object?> toJson();
}

/// `{type:"ready", contract, supports}`: the setting keys the page honors.
final class Ready extends ToShell {
  const Ready({required this.contract, required this.supports});
  final int contract;
  final Set<String> supports;

  @override
  Map<String, Object?> toJson() => {'type': 'ready', 'contract': contract, 'supports': supports.toList()};

  @override
  bool operator ==(Object other) => other is Ready && other.contract == contract && setEquals(other.supports, supports);

  @override
  int get hashCode => Object.hash(contract, Object.hashAllUnordered(supports));
}

/// `{type:"activity", text, kind}`: display only.
final class Activity extends ToShell {
  const Activity({required this.text, required this.kind});
  static const kinds = {'lesson', 'test', 'waiting'};
  final String text;

  /// One of [kinds].
  final String kind;

  @override
  Map<String, Object?> toJson() => {'type': 'activity', 'text': text, 'kind': kind};

  @override
  bool operator ==(Object other) => other is Activity && other.text == text && other.kind == kind;

  @override
  int get hashCode => Object.hash(text, kind);
}

/// `{type:"busy", busy}`: "not a good moment" (mid-test). Buys at most 60 s once per time's-up.
final class Busy extends ToShell {
  const Busy({required this.busy});
  final bool busy;

  @override
  Map<String, Object?> toJson() => {'type': 'busy', 'busy': busy};

  @override
  bool operator ==(Object other) => other is Busy && other.busy == busy;

  @override
  int get hashCode => busy.hashCode;
}

/// `{type:"parentNeeded", reason}`: shows the PIN pad; answered with parentResult.
final class ParentNeeded extends ToShell {
  const ParentNeeded({required this.reason});
  static const reasons = {'signIn', 'other'};

  /// "signIn" or "other" (an unknown reason string is read as "other").
  final String reason;

  @override
  Map<String, Object?> toJson() => {'type': 'parentNeeded', 'reason': reason};

  @override
  bool operator ==(Object other) => other is ParentNeeded && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;
}

/// `{type:"children", children:[{id,name}]}`: By Heart only; display only.
final class Children extends ToShell {
  const Children({required this.children});
  final List<({String id, String name})> children;

  @override
  Map<String, Object?> toJson() => {
    'type': 'children',
    'children': [
      for (final c in children) {'id': c.id, 'name': c.name},
    ],
  };

  @override
  bool operator ==(Object other) => other is Children && listEquals(other.children, children);

  @override
  int get hashCode => Object.hashAll(children);
}

/// `{__shell:"media", playing}`: from the shell's internal media observer (not part of the public contract).
final class ShellMedia extends ToShell {
  const ShellMedia({required this.playing});
  final bool playing;

  @override
  Map<String, Object?> toJson() => {'__shell': 'media', 'playing': playing};

  @override
  bool operator ==(Object other) => other is ShellMedia && other.playing == playing;

  @override
  int get hashCode => playing.hashCode;
}

String _cut(String s, int max) {
  final t = s.trim();
  if (t.length <= max) return t;
  // Don't split a surrogate pair.
  var end = max;
  final unit = t.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  return t.substring(0, end);
}
