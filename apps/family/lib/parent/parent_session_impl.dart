// Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed (§2.8).

import 'dart:async';

import '../core/parent_auth.dart';

/// The parent area re-locks after this long without input (04 §5.2).
const Duration parentIdleTimeout = Duration(minutes: 5);

/// Unlocked state of the parent area: re-locks on background, on leaving, and after 5 min without touch().
///
/// The idle timer lives here. Background and leaving are reported by the ParentArea widget (it calls [lock] when
/// the app is hidden or paused, when the parent leaves, and when it is disposed); the shell may call [lock] too.
class ParentSessionImpl implements ParentSession {
  ParentSessionImpl({this.idleTimeout = parentIdleTimeout});

  final Duration idleTimeout;

  bool _unlocked = false;
  Timer? _idle;
  final StreamController<bool> _changes = StreamController.broadcast();

  @override
  bool get unlocked => _unlocked;

  @override
  Stream<bool> get changes => _changes.stream;

  @override
  void unlockedNow() {
    _restartIdle();
    if (_unlocked) return;
    _unlocked = true;
    _changes.add(true);
  }

  @override
  void lock() {
    _idle?.cancel();
    _idle = null;
    if (!_unlocked) return;
    _unlocked = false;
    _changes.add(false);
  }

  @override
  void touch() {
    if (_unlocked) _restartIdle();
  }

  void _restartIdle() {
    _idle?.cancel();
    _idle = Timer(idleTimeout, lock);
  }
}
