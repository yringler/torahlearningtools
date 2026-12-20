// The tool screen (01-concept.md §2, 02-technical.md §3–§5): the tool's page under a slim native bar (Home and the
// time left), the time's-up / blocked / offline overlays, the contract messages, back handling and the clock.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../audio/audio_controller.dart';
import '../audio/downloads_screen.dart';
import '../core/catalog.dart';
import '../core/change_log.dart';
import '../core/contract.dart';
import '../core/settings.dart';
import '../core/parent_auth.dart';
import '../core/reports.dart';
import '../core/time.dart';
import '../services.dart';
import 'copy_link_sheet.dart';
import 'nav_policy.dart';
import 'overlays.dart';
import 'shell_deps.dart';
import 'tool_host.dart';

/// A page's last `busy:true` holds the time's-up screen at most this long, once per time's-up (02 §4).
const Duration busyGrace = Duration(seconds: 60);

/// While visible, the time state is pushed to the page this often (and after every page load or URL change).
const Duration timePushInterval = Duration(seconds: 60);

enum _Overlay { none, timesUp, offline, blocked, downloads }

class ToolScreen extends StatefulWidget {
  const ToolScreen({
    super.key,
    required this.services,
    required this.deps,
    required this.tool,
    required this.visible,
    required this.resumed,
    required this.networkKnownDown,
    required this.everLoaded,
    required this.onHome,
    required this.onSwitchTo,
    required this.onNetworkState,
    this.startUrl,
  });

  final Services services;
  final ShellDeps deps;
  final ToolId tool;

  /// The tool is the route on screen (it stays mounted, hidden, while Home or the parent area show).
  final bool visible;

  /// The app lifecycle is `resumed`.
  final bool resumed;

  /// A main-frame load failed and nothing has succeeded since.
  final bool networkKnownDown;

  /// Tools that have loaded successfully at least once.
  final Set<ToolId> everLoaded;

  final VoidCallback onHome;

  /// Open [tool] at [url] (a link to another tool's page).
  final void Function(ToolId tool, Uri? url) onSwitchTo;

  /// The page to open first instead of the tool's home (see ToolHost.create).
  final Uri? startUrl;

  /// true: a main-frame load failed; false: one succeeded.
  final void Function(bool down) onNetworkState;

  @override
  State<ToolScreen> createState() => ToolScreenState();
}

class ToolScreenState extends State<ToolScreen> implements ToolPageListener {
  late final ToolPage _page;
  late final ToolInfo _info = toolInfo(widget.tool);
  final List<StreamSubscription<Object?>> _subs = [];
  Timer? _pushTimer;
  Timer? _graceTimer;

  _Overlay _overlay = _Overlay.none;
  ToolId? _blockedTool;
  // The time engine is global: when a new tool screen replaces this one, the new one starts counting before this
  // one is disposed, so only the screen that started the count may stop it.
  static ToolScreenState? _countingOwner;
  bool get _counting => identical(_countingOwner, this);
  bool _keepAwake = false;
  bool _mediaPlaying = false;
  bool _lastBusy = false;
  bool _graceUsed = false;
  bool _stoppingSent = false;
  bool _gateOpen = false;
  bool _loadFailed = false;

  /// What the Downloads screen goes back to.
  _Overlay _beforeDownloads = _Overlay.none;

  Services get _s => widget.services;

  /// Child mode: the limits are in force. Open mode has none: no time is counted and no time state is shown.
  bool get _limited => _s.settings.current.mode == FamilyMode.child;

  TimeState get _timeState => _limited ? _s.time.stateFor(widget.tool) : TimeState.unlimited;

  /// The gate for a tool's own "a grown-up is needed" and for the time bonus: the PIN in child mode, the adult check
  /// in open mode (05-open-mode §5.2). Links out have no gate: they are shown to copy (06-allowlist.md §3.2).
  ParentGate get _gate => _s.settings.current.mode == FamilyMode.open ? widget.deps.adultGate : _s.gate;

  /// The app's native audio for this tool, or null (not a shiurim tool, or the player didn't start).
  AudioController? get _audio => _info.nativeAudio ? _s.audio : null;

  /// The native player is playing this tool's audio.
  bool get _nativeActive => _audio?.isActiveFor(widget.tool) ?? false;

  /// The parent lets this tool's audio play on Home and in the background.
  bool get _backgroundAudio => _s.settings.current.audio(widget.tool).backgroundAudio;

  @override
  void initState() {
    super.initState();
    _page = widget.deps.toolHost.create(widget.tool, _s.settings.current, this, startUrl: widget.startUrl);
    _subs.add(_s.time.events.listen(_onTimeEvent));
    _subs.add(_s.time.ticks.listen((_) => _onTick()));
    final audio = _audio;
    if (audio != null) {
      audio.attach(widget.tool, _page.send);
      _subs.add(audio.changes.listen((_) => _onAudioChange()));
    }
    if (widget.networkKnownDown && (_info.streams || !widget.everLoaded.contains(widget.tool))) {
      // Known offline and the tool can't open without the network: don't even try (02 §5.3).
      _overlay = _Overlay.offline;
    } else {
      _startPage();
    }
    _onShown();
  }

  @override
  void didUpdateWidget(ToolScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasActive = oldWidget.visible && oldWidget.resumed;
    final isActive = widget.visible && widget.resumed;
    if (wasActive && !isActive) {
      // Leaving the tool or backgrounding pauses the clock and the audio (01 §2, 02 §2). The page's own media is
      // always paused, also for a native-audio tool: a page that has not shipped the native adapter yet plays in
      // its WebView, and the shell can't tell that apart from the page's own player. Only the native player, when
      // the parent allows background audio, keeps going (02 §3.6), and it counts as this tool's time.
      _page.pausePlayback();
      if (!_backgroundAudio) _audio?.pauseFor(widget.tool);
    }
    if (!oldWidget.visible && widget.visible) _onShown();
    _sync();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _pushTimer?.cancel();
    _graceTimer?.cancel();
    if (_counting) {
      _s.time.stopCounting();
      _countingOwner = null;
    }
    if (_keepAwake) widget.deps.keepScreenOn(false);
    final audio = _audio;
    if (audio != null) {
      audio.detach(widget.tool, _page.send);
      audio.stopFor(widget.tool);
    }
    _page.dispose();
    super.dispose();
  }

  // --- page lifecycle -------------------------------------------------------------------------------------------

  Future<void> _startPage() async {
    try {
      await _page.start();
    } catch (e) {
      debugPrint('Tool page failed to start: $e');
    }
    if (mounted) setState(() {});
  }

  void _onShown() {
    _stoppingSent = false;
    final t = _timeState;
    if (t.exhausted) {
      _raiseTimesUp(sendStopping: false);
    } else {
      _pushTime();
    }
    _sync();
  }

  /// Applies the rules for counting, keep-awake and the periodic time push to the current state.
  void _sync() {
    final onScreen = widget.visible && widget.resumed && (_overlay == _Overlay.none || _overlay == _Overlay.downloads);
    // Native audio counts whenever it plays (02 §3.6): on Home or in the background (where it is paused at once
    // unless the parent allows background audio, see _onAudioChange), and under the offline or blocked screens.
    final background = _nativeActive && _overlay != _Overlay.timesUp;
    final active = _limited && (onScreen || background);
    if (active && !_counting) {
      _s.time.startCounting(widget.tool);
      _countingOwner = this;
    } else if (!active && _counting) {
      _s.time.stopCounting();
      _countingOwner = null;
    }

    final awake = onScreen && _mediaPlaying;
    if (awake != _keepAwake) {
      _keepAwake = awake;
      widget.deps.keepScreenOn(awake);
    }

    if (active && _pushTimer == null) {
      _pushTimer = Timer.periodic(timePushInterval, (_) => _pushTime());
    } else if (!active && _pushTimer != null) {
      _pushTimer!.cancel();
      _pushTimer = null;
    }
  }

  void _setOverlay(_Overlay o, {ToolId? blocked}) {
    if (!mounted) return;
    setState(() {
      _overlay = o;
      _blockedTool = blocked;
    });
    _sync();
  }

  /// The native player changed. Playback started from anywhere (the page, the Downloads screen, or the lock
  /// screen and notification controls, which go straight to the player) is stopped here when it isn't allowed:
  /// with the time used up, under the time's-up screen, or away from the tool without background audio.
  void _onAudioChange() {
    if (!mounted) return;
    _sync();
    if (!_nativeActive) return;
    if (_timeState.exhausted) {
      _onExpired();
      _audio?.pauseFor(widget.tool);
    } else if (_overlay == _Overlay.timesUp || (!(widget.visible && widget.resumed) && !_backgroundAudio)) {
      _audio?.pauseFor(widget.tool);
    }
  }

  void _openDownloads() {
    if (_overlay == _Overlay.downloads) return;
    _beforeDownloads = _overlay == _Overlay.timesUp ? _Overlay.timesUp : _overlay;
    _setOverlay(_Overlay.downloads);
  }

  void _closeDownloads() => _setOverlay(_beforeDownloads);

  // --- time -----------------------------------------------------------------------------------------------------

  void _pushTime() {
    _page.send(fromShellTime(_timeState));
  }

  void _onTimeEvent(TimeEvent e) {
    if (e.tool != widget.tool || !mounted || !_limited) return;
    switch (e) {
      case TimeWarning():
        setState(() {});
        _pushTime();
      case TimeExpired():
        _onExpired();
    }
  }

  void _onTick() {
    if (!mounted) return;
    if (!widget.visible && !_counting) return;
    setState(() {});
    final playable = _overlay == _Overlay.none || _overlay == _Overlay.downloads || _nativeActive;
    if (playable && _timeState.exhausted) _onExpired();
  }

  void _onExpired() {
    if (_overlay == _Overlay.timesUp || _graceTimer != null) return;
    if (!_stoppingSent) {
      _stoppingSent = true;
      _page.send(fromShellStopping());
    }
    if (_lastBusy && !_graceUsed) {
      // "Not a good moment" (mid-test): wait up to 60 s once, then cover the tool.
      _graceUsed = true;
      _graceTimer = Timer(busyGrace, _endGrace);
      return;
    }
    _raiseTimesUp(sendStopping: false);
  }

  void _endGrace() {
    _graceTimer?.cancel();
    _graceTimer = null;
    _raiseTimesUp(sendStopping: false);
  }

  void _raiseTimesUp({required bool sendStopping}) {
    if (sendStopping && !_stoppingSent) {
      _stoppingSent = true;
      _page.send(fromShellStopping());
    }
    _page.pausePlayback();
    _audio?.pauseFor(widget.tool);
    _mediaPlaying = false;
    if (_overlay != _Overlay.timesUp) _setOverlay(_Overlay.timesUp);
  }

  Future<void> _addTime() async {
    final ok = await _unlock('Add ${addTimeBonus.inMinutes} minutes of ${_info.name} for today?');
    if (!ok || !mounted) return;
    await _s.time.addBonus(widget.tool, addTimeBonus);
    await _s.log.append(LogEntry.timeAdded(_s.timeSource.wallNow(), widget.tool, addTimeBonus));
    if (!mounted) return;
    _graceUsed = false;
    _stoppingSent = false;
    _setOverlay(_Overlay.none);
    _pushTime();
  }

  // --- parent gate ----------------------------------------------------------------------------------------------

  Future<bool> _unlock(String reason) async {
    if (_gateOpen) return false;
    _gateOpen = true;
    try {
      return await _gate.unlock(context, reason: reason);
    } finally {
      _gateOpen = false;
    }
  }

  /// A link the app does not open: the sheet shows it to copy. No gate, in either mode.
  void _showCopyLink(Uri uri) {
    if (!mounted) return;
    showCopyLinkSheet(context, uri);
  }

  // --- ToolPageListener -----------------------------------------------------------------------------------------

  @override
  Set<ToolId> get enabledTools {
    final s = _s.settings.current;
    return {
      for (final t in catalog)
        if (s.effectiveEnabled(t.id)) t.id,
    };
  }

  @override
  bool get nativeAudio => _audio != null;

  @override
  void onMessage(ToShell message) {
    if (!mounted) return;
    final tool = widget.tool;
    switch (message) {
      case Ready(:final contract, :final supports):
        _s.reports.recordReady(tool, contract, supports);
      case Activity(:final text, :final kind):
        _s.reports.recordActivity(ActivityEntry(tool: tool, kind: kind, text: text, at: _s.timeSource.wallNow()));
      case Children(:final children):
        if (tool == ToolId.byheart) {
          _s.reports.recordByHeartChildren([for (final c in children) ReportedChild(id: c.id, name: c.name)]);
        }
      case Busy(:final busy):
        _lastBusy = busy;
        if (!busy && _graceTimer != null) _endGrace();
      case ParentNeeded(:final reason):
        _onParentNeeded(reason);
      case ShellMedia(:final playing):
        _mediaPlaying = playing;
        _sync();
      case AudioLoad() || AudioControl() || AudioDownloadRequest() || AudioRemove() || AudioQuery():
        // Not while the time's-up screen covers the tool (a page may still run behind it).
        if (_overlay == _Overlay.timesUp &&
            (message is AudioLoad || (message is AudioControl && message.action == 'play'))) {
          _audio?.decline(tool, message);
          return;
        }
        _audio?.handle(tool, message);
    }
  }

  Future<void> _onParentNeeded(String reason) async {
    if (_gateOpen) return;
    final ok = await _unlock(reason == 'signIn' ? 'A grown-up needs to sign in.' : 'A grown-up is needed here.');
    await _page.send(fromShellParentResult(ok));
  }

  @override
  void onPageStarted(String url) {
    _loadFailed = false;
  }

  @override
  void onPageFinished(String url) {
    if (!mounted) return;
    if (!_loadFailed) {
      widget.deps.everLoaded.add(widget.tool);
      widget.onNetworkState(false);
    }
    _pushTime();
    _audio?.pageLoaded(widget.tool);
  }

  @override
  void onUrlChange(String? url) {
    if (mounted) _pushTime();
  }

  @override
  void onMainFrameError() {
    _loadFailed = true;
    if (!mounted) return;
    widget.onNetworkState(true);
    if (_overlay == _Overlay.none) _setOverlay(_Overlay.offline);
  }

  @override
  void onNavigation(NavDecision decision) {
    if (!mounted) return;
    switch (decision) {
      case NavSwitchTo(:final tool, :final url):
        widget.onSwitchTo(tool, url);
      case NavBlocked(:final tool):
        if (tool != null) _setOverlay(_Overlay.blocked, blocked: tool);
      case NavCopyLink(:final uri):
        _showCopyLink(uri);
      case NavAllow():
        break;
    }
  }

  // --- UI -------------------------------------------------------------------------------------------------------

  Future<void> _retry() async {
    widget.onNetworkState(false);
    _setOverlay(_Overlay.none);
    if (_page.started) {
      await _page.retry();
    } else {
      await _startPage();
    }
  }

  Future<void> _onBack() async {
    switch (_overlay) {
      case _Overlay.blocked:
        _setOverlay(_Overlay.none);
      case _Overlay.downloads:
        _closeDownloads();
      case _Overlay.timesUp:
      case _Overlay.offline:
        widget.onHome();
      case _Overlay.none:
        if (await _page.canGoBack()) {
          await _page.goBack();
        } else {
          widget.onHome();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Hidden: let Home (or the parent area) decide what back does.
      canPop: !widget.visible,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.visible) _onBack();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              ToolBar(
                toolName: _info.name,
                time: _timeState,
                onHome: widget.onHome,
                onDownloads: _audio != null && _overlay != _Overlay.timesUp ? _openDownloads : null,
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _page.buildView(context),
                    if (_overlay == _Overlay.timesUp)
                      TimesUpOverlay(toolName: _info.name, onHome: widget.onHome, onAddTime: _addTime),
                    if (_overlay == _Overlay.offline)
                      OfflineScreen(
                        toolName: _info.name,
                        onRetry: _retry,
                        onHome: widget.onHome,
                        onDownloads: (_audio?.downloads.entries.isNotEmpty ?? false) ? _openDownloads : null,
                      ),
                    if (_overlay == _Overlay.downloads && _audio != null)
                      DownloadsScreen(
                        tool: widget.tool,
                        audio: _audio!,
                        onClose: _closeDownloads,
                        onOpenPage: _beforeDownloads == _Overlay.none && _page.started
                            ? (page) {
                                _closeDownloads();
                                _page.open(page);
                              }
                            : null,
                      ),
                    if (_overlay == _Overlay.blocked)
                      BlockedScreen(
                        toolName: toolInfo(_blockedTool ?? widget.tool).name,
                        onHome: widget.onHome,
                        onBack: () => _setOverlay(_Overlay.none),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The slim native bar over every tool: Home and, when limited, the time left.
class ToolBar extends StatelessWidget {
  const ToolBar({super.key, required this.toolName, required this.time, required this.onHome, this.onDownloads});

  final String toolName;
  final TimeState time;
  final VoidCallback onHome;

  /// Opens the Downloads screen (the shiurim tools); null hides the button.
  final VoidCallback? onDownloads;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = barTimeLabel(time);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            const SizedBox(width: 4),
            TextButton.icon(
              key: const ValueKey('toolbar-home'),
              onPressed: onHome,
              icon: const Icon(Icons.home_rounded),
              label: const Text('Home'),
            ),
            Expanded(
              child: Text(
                toolName,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
            ),
            if (onDownloads != null)
              IconButton(
                key: const ValueKey('toolbar-downloads'),
                icon: const Icon(Icons.download_for_offline_outlined),
                tooltip: 'Downloads',
                onPressed: onDownloads,
              ),
            if (label != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Container(
                  key: const ValueKey('toolbar-time'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: time.warning ? theme.colorScheme.tertiaryContainer : null,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: time.warning ? theme.colorScheme.onTertiaryContainer : null,
                    ),
                  ),
                ),
              )
            else
              // Balances the Home button so the name stays centred.
              SizedBox(width: onDownloads == null ? 96 : 48),
          ],
        ),
      ),
    );
  }
}
