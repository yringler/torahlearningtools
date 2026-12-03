// Step-0 stub. Owner: package B (docs/family-app/03-plan.md §4.B). The class name, constructor and serverNow()
// are fixed (§2.8; serverNow is a step-0 decision, see "Step 0 notes" in 03-plan.md).

import 'package:http/http.dart' as http;

/// Reads our own server's time: a HEAD request to config.serverClockUrl, parsing the `Date` header
/// (docs/family-app/02-technical.md §4). The shell calls it on launch and resume and passes a non-null result to
/// TimeEngine.applyServerTime.
class ServerClock {
  ServerClock(this.client);

  final http.Client client;

  /// The server's time, or null when offline, on any error, or without a parseable Date header. Never throws.
  Future<DateTime?> serverNow() => throw UnimplementedError('ServerClock.serverNow (step-0 stub)');
}
