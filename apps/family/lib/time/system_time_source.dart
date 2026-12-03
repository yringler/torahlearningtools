// Owner: package B (docs/family-app/03-plan.md §4.B). The class name and constructor are fixed (§2.8).
// Implemented in step 0 because it is trivial.

import '../core/time.dart';

/// DateTime.now() and a monotonic Stopwatch started when this object is created.
class SystemTimeSource implements TimeSource {
  SystemTimeSource() : _watch = Stopwatch()..start();

  final Stopwatch _watch;

  @override
  DateTime wallNow() => DateTime.now();

  @override
  Duration monotonic() => _watch.elapsed;
}
