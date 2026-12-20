// The document-start script (docs/family-app/02-technical.md §3.1, §3.5): the frozen `window.TLTFamily` global of
// contract/tlt-family.ts, the shell's internal `__tltFamilyPush` / `__tltFamilyPausePlayback`, and the media
// observer. Every value from Dart enters the script through jsonEncode only.

import 'dart:convert';

import '../config.dart';
import '../core/allowed_hosts.dart';
import '../core/catalog.dart';
import '../core/contract.dart';
import '../core/settings.dart';

/// Name of the Android WebMessageListener object (the plugin's `JS_OBJECT`).
const String androidNativeObject = 'tltFamilyNative';

/// Name of the iOS WKScriptMessageHandler (the plugin's `handlerName`).
const String iosMessageHandler = 'tltFamily';

/// JSON as a JavaScript expression. JSON is a JS expression except for U+2028/U+2029 in older engines, which are
/// escaped here.
String jsLiteral(Object? value) =>
    jsonEncode(value).replaceAll(_lineSeparator, r'\u2028').replaceAll(_paragraphSeparator, r'\u2029');

final String _lineSeparator = String.fromCharCode(0x2028);
final String _paragraphSeparator = String.fromCharCode(0x2029);

/// The policy the injected script adds to every tool page (06-allowlist.md §3.3): every subresource, media file and
/// frame confined to the lists in AllowedHosts. Frames stay on the tool's own origin (about:blank and srcdoc frames
/// still work), as nav_policy's subframe rule does on iOS.
final String pageCsp = AllowedHosts.pageCsp();

/// The script for [tool] with its settings snapshot [s].
///
/// [attachedEvent]: the script is being run late (the fallback path, from `onPageStarted`), so it dispatches
/// `{type:"attached"}` once the global is defined.
String buildInjectedScript(
  ToolId tool,
  FamilySettings s, {
  String platform = 'android',
  String version = appVersion,
  bool attachedEvent = false,
  bool nativeAudio = true,
}) {
  final origins = toolInfo(tool).origins.toList();
  final data = initPayload(tool, s, platform: platform, version: version, nativeAudio: nativeAudio);
  return '''
(function () {
  'use strict';
  var ORIGINS = ${jsLiteral(origins)};
  // Only the tool's own origins, only the main frame, and only once per document.
  if (ORIGINS.indexOf(window.location.origin) < 0) return;
  if (window.top !== window) return;
  if (Object.prototype.hasOwnProperty.call(window, 'TLTFamily')) return;

  // The page policy (02 §3.4, §8 gotcha 16; 06-allowlist.md §3.3). Android's shouldOverrideUrlLoading never sees http(s)
  // subframe navigations, and subresources are never seen by the shell at all, so the page refuses them itself: a CSP
  // meta in <head>, added before any page script runs. It only narrows what the page's own policy allows, and
  // removing the element later doesn't lift it.
  (function () {
    var CSP = ${jsLiteral(pageCsp)};
    function add(head) {
      var m = document.createElement('meta');
      m.httpEquiv = 'Content-Security-Policy';
      m.content = CSP;
      head.insertBefore(m, head.firstChild);
    }
    if (document.head) return add(document.head);
    try {
      var mo = new MutationObserver(function () {
        if (!document.head) return;
        mo.disconnect();
        add(document.head);
      });
      mo.observe(document, { childList: true, subtree: true });
    } catch (e) {}
  })();

  var DATA = ${jsLiteral(data)};
  var ATTACHED = ${jsLiteral(attachedEvent)};
  var stringify = JSON.stringify;
  var iosHandler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.$iosMessageHandler;
  var androidObject = window.$androidNativeObject;

  function deepFreeze(o) {
    if (o && typeof o === 'object' && !Object.isFrozen(o)) {
      Object.keys(o).forEach(function (k) { deepFreeze(o[k]); });
      Object.freeze(o);
    }
    return o;
  }

  function send(msg) {
    var s;
    try { s = stringify(msg); } catch (e) { return; }
    if (typeof s !== 'string') return;
    try {
      if (iosHandler) iosHandler.postMessage(s);
      else (androidObject || window.$androidNativeObject).postMessage(s);
    } catch (e) {}
  }

  var time = null;
  var global = {
    contract: DATA.contract,
    shell: deepFreeze(DATA.shell),
    tool: DATA.tool,
    settings: deepFreeze(DATA.settings),
    get time() { return time; },
    post: function (msg) { send(msg); }
  };
  if (DATA.audio) global.audio = deepFreeze(DATA.audio);
  Object.freeze(global);

  function define(name, value) {
    Object.defineProperty(window, name, { value: value, writable: false, configurable: false, enumerable: false });
  }

  function dispatch(detail) {
    try {
      window.dispatchEvent(new CustomEvent('tltfamily', { detail: deepFreeze(detail) }));
    } catch (e) {}
  }

  define('TLTFamily', global);

  // Shell → page: runJavaScript("window.__tltFamilyPush(<json>)").
  define('__tltFamilyPush', function (detail) {
    if (!detail || typeof detail !== 'object') return;
    if (detail.type === 'time') time = deepFreeze({ secondsLeft: detail.time.secondsLeft, warning: detail.time.warning });
    dispatch(detail);
  });

  // The media observer (02 §3.5): which <audio>/<video> elements play, including ones never added to the page.
  var media = [];
  var playing = false;
  function track(el) {
    if (media.indexOf(el) !== -1) return;
    media.push(el);
    ['play', 'playing', 'pause', 'ended', 'emptied'].forEach(function (t) { el.addEventListener(t, update); });
  }
  function update(e) {
    if (e && e.target && typeof HTMLMediaElement !== 'undefined' && e.target instanceof HTMLMediaElement) track(e.target);
    var now = media.some(function (el) { return !el.paused && !el.ended; });
    if (now !== playing) {
      playing = now;
      send({ __shell: 'media', playing: now });
    }
  }
  ['play', 'playing', 'pause', 'ended'].forEach(function (t) { document.addEventListener(t, update, true); });
  if (typeof HTMLMediaElement !== 'undefined') {
    var play = HTMLMediaElement.prototype.play;
    HTMLMediaElement.prototype.play = function () {
      track(this);
      return play.apply(this, arguments);
    };
  }

  define('__tltFamilyPausePlayback', function () {
    var all = media.slice();
    document.querySelectorAll('audio, video').forEach(function (el) { if (all.indexOf(el) === -1) all.push(el); });
    all.forEach(function (el) { try { el.pause(); } catch (e) {} });
    update();
  });

  if (ATTACHED) dispatch({ type: 'attached' });
})();
''';
}

/// The JavaScript that delivers a FromShell message (contract.dart's `fromShell*` maps) to the page.
String pushScript(Map<String, Object?> fromShell) =>
    'window.__tltFamilyPush && window.__tltFamilyPush(${jsLiteral(fromShell)});';

/// Pauses every media element (Home, time's up, background).
const String pausePlaybackScript = 'window.__tltFamilyPausePlayback && window.__tltFamilyPausePlayback();';
