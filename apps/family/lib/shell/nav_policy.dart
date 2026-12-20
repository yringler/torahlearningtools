// Host confinement and links (docs/family-app/02-technical.md §3.4). A pure function: the tool view asks it about
// every navigation request and the shell acts on the answer.

import 'package:flutter/foundation.dart';

import '../core/allowed_hosts.dart';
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

/// Prevent it, and show [uri] in a sheet to copy: the app never opens a link outside itself (no browser, no mail
/// app), and needs no grown-up for this (06-allowlist.md §3.2).
final class NavCopyLink extends NavDecision {
  const NavCopyLink(this.uri);
  final Uri uri;

  @override
  bool operator ==(Object other) => other is NavCopyLink && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;

  @override
  String toString() => 'NavCopyLink($uri)';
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
/// 3. Main frame on the owner's other sites (any host under AllowedHosts.ownerDomains) → allow, in this tool's view.
/// 4. Anything else (other sites, http, `mailto:`, `tel:`, `intent:`) → NavCopyLink: never loaded, shown to copy.
/// 5. A subframe off the tool's own host → blocked silently (no Turnstile, 02 §6).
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
    if (other == current) {
      // Our own host over http, on another port or with user info: never load it in the view.
      return const NavBlocked();
    }
    if (other != null) {
      // A catalog host over plain http or an odd port is not that tool: it is not loaded either (below).
      if (scheme == 'https' && _defaultPort(url) && url.userInfo.isEmpty) {
        return enabled.contains(other) ? NavSwitchTo(other, url) : NavBlocked(other);
      }
    } else if (AllowedHosts.isOwnerPage(url)) {
      return const NavAllow();
    }
  }
  return NavCopyLink(url);
}

/// Whether [url] is a page of [tool] that may open in its view: https, one of its hosts, default port, no user info.
bool isToolPage(Uri url, ToolId tool) => _isOnHost(url, toolInfo(tool).hosts);

bool _defaultPort(Uri url) => !url.hasPort || url.port == 443;

bool _isOnHost(Uri url, Set<String> hosts) =>
    url.scheme.toLowerCase() == 'https' &&
    hosts.contains(url.host.toLowerCase()) &&
    _defaultPort(url) &&
    url.userInfo.isEmpty;
