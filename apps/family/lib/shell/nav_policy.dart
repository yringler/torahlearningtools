// Host confinement and links (docs/family-app/02-technical.md §3.4). A pure function: the tool view asks it about
// every navigation request and the shell acts on the answer.

import 'package:flutter/foundation.dart';

import '../core/catalog.dart';

/// What to do with one navigation request.
@immutable
sealed class NavDecision {
  const NavDecision();
}

/// Let the WebView navigate.
final class NavAllow extends NavDecision {
  const NavAllow();

  @override
  bool operator ==(Object other) => other is NavAllow;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'NavAllow()';
}

/// Prevent it, and open [tool] instead (another enabled catalog tool), at [url] (the page the link asked for).
final class NavSwitchTo extends NavDecision {
  const NavSwitchTo(this.tool, [this.url]);
  final ToolId tool;
  final Uri? url;

  @override
  bool operator ==(Object other) => other is NavSwitchTo && other.tool == tool && other.url == url;

  @override
  int get hashCode => Object.hash(tool, url);

  @override
  String toString() => 'NavSwitchTo($tool, $url)';
}

/// Prevent it. With a [tool] (a catalog tool that is switched off), show "Ask a parent to turn this on"; without
/// one, drop it silently (subframes off the tool's host, `javascript:`, `data:`, `file:` and the like).
final class NavBlocked extends NavDecision {
  const NavBlocked([this.tool]);
  final ToolId? tool;

  @override
  bool operator ==(Object other) => other is NavBlocked && other.tool == tool;

  @override
  int get hashCode => tool.hashCode;

  @override
  String toString() => 'NavBlocked($tool)';
}

/// Prevent it; behind the parent PIN, open [uri] outside the app.
final class NavExternal extends NavDecision {
  const NavExternal(this.uri);
  final Uri uri;

  @override
  bool operator ==(Object other) => other is NavExternal && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;

  @override
  String toString() => 'NavExternal($uri)';
}

/// Schemes that never leave the WebView and never go outside the app either.
const Set<String> _silentSchemes = {'javascript', 'data', 'blob', 'file', 'content', 'about', 'filesystem', 'chrome'};

/// Subframe documents that inherit the parent's origin and fetch nothing.
const Set<String> _inheritingFrames = {'about:blank', 'about:srcdoc'};

/// The decision for a request to [url] made while [current] is open. [enabled] is the set of tools the parent has
/// switched on.
///
/// 1. Main frame on one of the tool's own hosts (https, default port) or an in-app legal page → allow.
/// 2. Main frame on another catalog tool → switch to it, at that URL, when enabled, else "ask a parent".
/// 3. A subframe off the tool's host → blocked, no exceptions (no Turnstile in the app, 02 §6).
/// 4. Anything else (other sites, `mailto:`, `tel:`, `intent:`) → external, behind the PIN.
NavDecision decide(Uri url, {required bool isMainFrame, required ToolId current, required Set<ToolId> enabled}) {
  final scheme = url.scheme.toLowerCase();
  final own = toolInfo(current);

  if (!isMainFrame) {
    if (_inheritingFrames.contains(url.toString().toLowerCase())) return const NavAllow();
    return _isOnHost(url, own.hosts) ? const NavAllow() : const NavBlocked();
  }

  if (scheme.isEmpty || _silentSchemes.contains(scheme)) return const NavBlocked();

  if (scheme == 'https' || scheme == 'http') {
    if (_isOnHost(url, own.hosts)) return const NavAllow();
    if (isInAppPage(url)) return const NavAllow();
    final other = toolForHost(url.host);
    if (other != null && other != current) {
      // A catalog host over plain http or an odd port is not that tool: treat it like any other site.
      if (scheme == 'https' && _defaultPort(url) && url.userInfo.isEmpty) {
        return enabled.contains(other) ? NavSwitchTo(other, url) : NavBlocked(other);
      }
    }
    if (other == current) {
      // Our own host over http, on another port or with user info: never load it in the view.
      return const NavBlocked();
    }
  }
  return NavExternal(url);
}

/// Whether [url] is a page of [tool] that may open in its view: https, one of its hosts, default port, no user info.
bool isToolPage(Uri url, ToolId tool) => _isOnHost(url, toolInfo(tool).hosts);

bool _defaultPort(Uri url) => !url.hasPort || url.port == 443;

bool _isOnHost(Uri url, Set<String> hosts) =>
    url.scheme.toLowerCase() == 'https' &&
    hosts.contains(url.host.toLowerCase()) &&
    _defaultPort(url) &&
    url.userInfo.isEmpty;
