import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/allowed_hosts.dart';
import 'package:tlt_family/core/catalog.dart';

/// iOS limits navigations to WKAppBoundDomains (tool_view.dart). WebKit keeps only registrable domains, so an entry
/// covers its subdomains: every host a tool page may load must sit under one entry. Apple allows at most 10 entries.
/// Confirm on a real device (docs/family-app/02-technical.md §8): this test checks the list, not WebKit.
void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  final array = RegExp(r'<key>WKAppBoundDomains</key>\s*<array>(.*?)</array>', dotAll: true).firstMatch(plist)!;
  final domains = RegExp(r'<string>([^<]+)</string>').allMatches(array.group(1)!).map((m) => m.group(1)!).toList();

  test('WKAppBoundDomains is the registrable domains of the allowlist, at most 10', () {
    expect(domains.toSet(), AllowedHosts.ownerDomains);
    expect(domains.length, lessThanOrEqualTo(10));
  });

  test('every catalog host and every owner page host is covered by an entry', () {
    final pageHosts = {
      ...AllowedHosts.toolHosts,
      'torahlearningtools.com',
      'rabbigoldsteinstories.torahlearningtools.com',
      'kids.torahlearningtools.com',
      'missions.torahlearningtools.com',
      'www.shaarhayichudresources.com',
    };
    for (final host in pageHosts) {
      expect(
        domains.any((d) => host == d || host.endsWith('.$d')),
        isTrue,
        reason: '$host is not under an App-Bound Domains entry',
      );
    }
  });

  test('every catalog host is an owner host, so the wildcard policy reaches every tool', () {
    for (final t in catalog) {
      for (final h in t.hosts) {
        expect(AllowedHosts.isOwnerHost(h), isTrue, reason: h);
      }
    }
  });
}
