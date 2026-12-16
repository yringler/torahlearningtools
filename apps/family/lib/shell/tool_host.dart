// The seam between the shell's tool screen and the WebView (docs/family-app/02-technical.md §7: "The WebView is
// behind a ToolHost interface, so widget tests use a fake"). The real implementation is tool_view.dart.

import 'package:flutter/widgets.dart';

import '../core/catalog.dart';
import '../core/contract.dart';
import '../core/settings.dart';
import 'nav_policy.dart';

/// What a tool page reports to the shell.
abstract interface class ToolPageListener {
  /// The tools switched on now (for link decisions; read live, not from the snapshot).
  Set<ToolId> get enabledTools;

  /// The app plays this tool's audio natively (the page gets `TLTFamily.audio`).
  bool get nativeAudio;

  /// A well-formed message from the tool's own origin and main frame.
  void onMessage(ToShell message);

  /// A main-frame load started.
  void onPageStarted(String url);

  /// A main-frame load finished (also after an error page on Android: pair it with [onMainFrameError]).
  void onPageFinished(String url);

  /// An SPA route change (pushState) or any other URL change.
  void onUrlChange(String? url);

  /// The main frame failed to load (offline, DNS, timeout …): the "needs internet" screen.
  void onMainFrameError();

  /// A navigation the page was not allowed to make itself: [NavSwitchTo], [NavBlocked] with a tool, or
  /// [NavExternal]. Silent blocks are not reported.
  void onNavigation(NavDecision decision);
}

/// Creates the page for one tool. Each page gets the settings [snapshot] it was created with, for its whole life
/// (02 §3.1): when the tool's settings change, the shell disposes the page and creates a new one.
///
/// [startUrl]: the page to open first instead of the tool's home (a link from another tool); ignored unless it is
/// one of the tool's own pages.
abstract interface class ToolHost {
  ToolPage create(ToolId tool, FamilySettings snapshot, ToolPageListener listener, {Uri? startUrl});
}

/// One tool's web content.
abstract interface class ToolPage {
  ToolId get tool;

  /// Sets the view up, installs the bridge, then loads the start URL or the tool's home URL. Call once.
  Future<void> start();

  /// Whether [start] has been called (the view exists).
  bool get started;

  /// The view; only meaningful once [started].
  Widget buildView(BuildContext context);

  /// "Try again": reload the page that failed, or the tool's home.
  Future<void> retry();

  /// Loads [url] when the tool may show it (its own hosts), else does nothing.
  Future<void> open(Uri url);

  Future<bool> canGoBack();
  Future<void> goBack();

  /// Delivers a FromShell message (contract.dart `fromShell*`).
  Future<void> send(Map<String, Object?> fromShell);

  /// Pauses every audio/video element.
  Future<void> pausePlayback();

  Future<void> dispose();
}
