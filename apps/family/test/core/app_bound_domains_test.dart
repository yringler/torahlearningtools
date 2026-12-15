import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';

/// iOS limits navigations to WKAppBoundDomains (tool_view.dart), so a catalog host missing from Info.plist would not
/// load there. Apple allows at most 10 entries.
void main() {
  test('WKAppBoundDomains lists every catalog host and the legal pages host, at most 10', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final array = RegExp(r'<key>WKAppBoundDomains</key>\s*<array>(.*?)</array>', dotAll: true).firstMatch(plist)!;
    final domains = RegExp(r'<string>([^<]+)</string>').allMatches(array.group(1)!).map((m) => m.group(1)!).toList();
    expect(domains.toSet(), {for (final t in catalog) ...t.hosts, 'torahlearningtools.com'});
    expect(domains.length, lessThanOrEqualTo(10));
  });
}
