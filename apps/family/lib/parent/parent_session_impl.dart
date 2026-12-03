// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B(b)). The class name and constructor are fixed
// (§2.8).

import 'dart:async';

import '../core/parent_auth.dart';

/// Unlocked state of the parent area: re-locks on background, on leaving, and after 5 min without touch().
class ParentSessionImpl implements ParentSession {
  ParentSessionImpl();

  @override
  bool get unlocked => throw UnimplementedError('ParentSessionImpl.unlocked (step-0 stub)');

  @override
  Stream<bool> get changes => throw UnimplementedError('ParentSessionImpl.changes (step-0 stub)');

  @override
  void unlockedNow() => throw UnimplementedError('ParentSessionImpl.unlockedNow (step-0 stub)');

  @override
  void lock() => throw UnimplementedError('ParentSessionImpl.lock (step-0 stub)');

  @override
  void touch() => throw UnimplementedError('ParentSessionImpl.touch (step-0 stub)');
}
