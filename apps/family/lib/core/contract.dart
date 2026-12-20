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

/// Native audio (02-technical.md §3.6): limits on what a page may send.
const int maxAudioIdLength = 100;
const int maxAudioSessionLength = 64;
const int maxAudioTextLength = 300;
const int maxAudioSources = 8;
const int maxAudioUrlLength = 2048;

/// `TLTFamily.audio` for tools with ToolInfo.nativeAudio.
const int audioContractVersion = 1;

/// The data part of `window.TLTFamily` (everything but `post`): {contract, shell, tool, settings, time: null}.
///
/// `audio` ({version}) only for tools with ToolInfo.nativeAudio, and only when [nativeAudio] (the app's player
/// started).
Map<String, Object?> initPayload(
  ToolId tool,
  FamilySettings s, {
  required String platform,
  required String version,
  bool nativeAudio = true,
}) => {
  'contract': contractVersion,
  'shell': {'platform': platform, 'version': version},
  'tool': toolKey(tool),
  'settings': settingsPayload(tool, s),
  'time': null,
  if (nativeAudio && toolInfo(tool).nativeAudio) 'audio': {'version': audioContractVersion},
};

/// ToolSettingsMap[tool]: By Heart and Flashcards get their full settings object; the shiurim and story tools get
/// their audio settings (downloads, backgroundAudio).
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
    case ToolId.shiurim:
    case ToolId.shiurimexplore:
    case ToolId.shiurimcollections:
    case ToolId.kidsstories:
    case ToolId.bedtimestories:
    case ToolId.storylibrary:
      final p = s.audio(tool);
      return {SettingKey.downloads: p.downloads, SettingKey.backgroundAudio: p.backgroundAudio};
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

/// The native player's states (contract AudioPlayerState).
enum AudioPlayerState { idle, loading, playing, paused, ended, error }

/// One download's status (contract AudioDownload.status).
enum DownloadStatus { queued, downloading, done, failed }

/// FromShell `audio.player`: the native player's state for one page session.
Map<String, Object?> fromShellAudioPlayer({
  required String session,
  required String id,
  required AudioPlayerState state,
  required double position,
  required double? duration,
  required double rate,
  required bool local,
}) => {
  'type': 'audio.player',
  'session': session,
  'id': id,
  'state': state.name,
  'position': position,
  'duration': duration,
  'rate': rate,
  'local': local,
};

/// FromShell `audio.downloads`: every download on the device.
Map<String, Object?> fromShellAudioDownloads(Iterable<({String id, DownloadStatus status, double? progress})> items) =>
    {
      'type': 'audio.downloads',
      'items': [
        for (final i in items) {'id': i.id, 'status': i.status.name, 'progress': i.progress},
      ],
    };

/// A recording a page asks the app to play or download (contract AudioTrack). Display fields are trimmed and cut;
/// the source URLs are only checked to be `https:` here. Which hosts are allowed is the audio module's call.
@immutable
class AudioTrack {
  const AudioTrack({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.duration,
    required this.sources,
    this.page,
  });

  final String id;
  final String title;
  final String? artist;
  final String? album;

  /// Seconds; null when unknown.
  final double? duration;

  /// `https:` URLs in the page's order (at most [maxAudioSources]).
  final List<Uri> sources;

  /// The page to reopen (https); not yet checked against the tool's hosts.
  final Uri? page;

  /// null for anything malformed: no id, no title, no usable https source, wrong types.
  static AudioTrack? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final title = j['title'];
    final artist = j['artist'];
    final album = j['album'];
    final duration = j['duration'];
    final sources = j['sources'];
    final page = j['page'];
    if (id is! String || id.isEmpty || id.length > maxAudioIdLength) return null;
    if (title is! String || sources is! List) return null;
    if (artist != null && artist is! String) return null;
    if (album != null && album is! String) return null;
    if (duration != null && duration is! num) return null;
    if (page != null && page is! String) return null;
    final urls = <Uri>[];
    for (final src in sources) {
      if (src is! Map) return null;
      final url = src['url'];
      if (url is! String) return null;
      final u = _httpsUrl(url);
      if (u != null && urls.length < maxAudioSources) urls.add(u);
    }
    if (urls.isEmpty) return null;
    final d = duration is num && duration.isFinite && duration > 0 ? duration.toDouble() : null;
    final t = _cut(title, maxAudioTextLength);
    return AudioTrack(
      id: id,
      title: t.isEmpty ? id : t,
      artist: artist is String && artist.trim().isNotEmpty ? _cut(artist, maxAudioTextLength) : null,
      album: album is String && album.trim().isNotEmpty ? _cut(album, maxAudioTextLength) : null,
      duration: d,
      sources: List.unmodifiable(urls),
      page: page is String ? _httpsUrl(page) : null,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    if (artist != null) 'artist': artist,
    if (album != null) 'album': album,
    if (duration != null) 'duration': duration,
    'sources': [
      for (final u in sources) {'url': u.toString()},
    ],
    if (page != null) 'page': page.toString(),
  };

  @override
  bool operator ==(Object other) =>
      other is AudioTrack &&
      other.id == id &&
      other.title == title &&
      other.artist == artist &&
      other.album == album &&
      other.duration == duration &&
      listEquals(other.sources, sources) &&
      other.page == page;

  @override
  int get hashCode => Object.hash(id, title, artist, album, duration, Object.hashAll(sources), page);
}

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
      case 'audio.load':
        final session = _session(j['session']);
        final track = AudioTrack.fromJson(j['track']);
        final url = j['url'];
        final start = j['start'];
        final rate = j['rate'];
        final autoplay = j['autoplay'];
        if (session == null || track == null || url is! String || start is! num || rate is! num) return null;
        if (autoplay is! bool) return null;
        final u = _httpsUrl(url);
        if (u == null || !track.sources.contains(u)) return null;
        return AudioLoad(
          session: session,
          track: track,
          url: u,
          start: start.isFinite && start > 0 ? start.toDouble() : 0,
          rate: _rate(rate),
          autoplay: autoplay,
        );
      case 'audio.control':
        final session = _session(j['session']);
        final action = j['action'];
        final value = j['value'];
        if (session == null || action is! String || !AudioControl.actions.contains(action)) return null;
        if (value != null && (value is! num || !value.isFinite)) return null;
        if ((action == 'seek' || action == 'rate') && value == null) return null;
        final v = value is num ? value.toDouble() : null;
        return AudioControl(
          session: session,
          action: action,
          value: v == null ? null : (action == 'rate' ? _rate(v) : (v < 0 ? 0 : v)),
        );
      case 'audio.download':
        final track = AudioTrack.fromJson(j['track']);
        return track == null ? null : AudioDownloadRequest(track: track);
      case 'audio.remove':
        final id = j['id'];
        if (id is! String || id.isEmpty || id.length > maxAudioIdLength) return null;
        return AudioRemove(id: id);
      case 'audio.query':
        return const AudioQuery();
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

/// `audio.load {session, track, url, start, rate, autoplay}`: play [url] (one of the track's sources) natively.
final class AudioLoad extends ToShell {
  const AudioLoad({
    required this.session,
    required this.track,
    required this.url,
    required this.start,
    required this.rate,
    required this.autoplay,
  });
  final String session;
  final AudioTrack track;
  final Uri url;

  /// Seconds (>= 0).
  final double start;

  /// 0.5–3.
  final double rate;
  final bool autoplay;

  @override
  Map<String, Object?> toJson() => {
    'type': 'audio.load',
    'session': session,
    'track': track.toJson(),
    'url': url.toString(),
    'start': start,
    'rate': rate,
    'autoplay': autoplay,
  };

  @override
  bool operator ==(Object other) =>
      other is AudioLoad &&
      other.session == session &&
      other.track == track &&
      other.url == url &&
      other.start == start &&
      other.rate == rate &&
      other.autoplay == autoplay;

  @override
  int get hashCode => Object.hash(session, track, url, start, rate, autoplay);
}

/// `audio.control {session, action, value?}`: play, pause, seek (value: seconds), rate (value: 0.5–3), stop.
final class AudioControl extends ToShell {
  const AudioControl({required this.session, required this.action, this.value});
  static const actions = {'play', 'pause', 'seek', 'rate', 'stop'};
  final String session;
  final String action;
  final double? value;

  @override
  Map<String, Object?> toJson() => {
    'type': 'audio.control',
    'session': session,
    'action': action,
    if (value != null) 'value': value,
  };

  @override
  bool operator ==(Object other) =>
      other is AudioControl && other.session == session && other.action == action && other.value == value;

  @override
  int get hashCode => Object.hash(session, action, value);
}

/// `audio.download {track}`: download for offline listening (only when the parent allows downloads).
final class AudioDownloadRequest extends ToShell {
  const AudioDownloadRequest({required this.track});
  final AudioTrack track;

  @override
  Map<String, Object?> toJson() => {'type': 'audio.download', 'track': track.toJson()};

  @override
  bool operator ==(Object other) => other is AudioDownloadRequest && other.track == track;

  @override
  int get hashCode => track.hashCode;
}

/// `audio.remove {id}`: delete a download.
final class AudioRemove extends ToShell {
  const AudioRemove({required this.id});
  final String id;

  @override
  Map<String, Object?> toJson() => {'type': 'audio.remove', 'id': id};

  @override
  bool operator ==(Object other) => other is AudioRemove && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// `audio.query`: send audio.downloads now.
final class AudioQuery extends ToShell {
  const AudioQuery();

  @override
  Map<String, Object?> toJson() => {'type': 'audio.query'};

  @override
  bool operator ==(Object other) => other is AudioQuery;

  @override
  int get hashCode => 0;
}

String? _session(Object? v) => v is String && v.isNotEmpty && v.length <= maxAudioSessionLength ? v : null;

double _rate(num v) => v.isFinite ? v.clamp(0.5, 3).toDouble() : 1;

/// [s] as an absolute `https:` URL with a host and no user info, or null.
Uri? _httpsUrl(String s) {
  if (s.length > maxAudioUrlLength) return null;
  final u = Uri.tryParse(s);
  if (u == null || u.scheme != 'https' || u.host.isEmpty || u.userInfo.isNotEmpty) return null;
  return u;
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
