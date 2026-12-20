import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/allowed_hosts.dart';
import 'package:tlt_family/core/catalog.dart';

void main() {
  test('the audio hosts are the archive\'s live play_bases plus the story host (snapshot, 2026-12-20)', () {
    // Snapshot of chassidus-archive recordings/audio.json `play_bases` (7 origins, 49,039 rows) and the story
    // MEDIA_HOST. A failing test here means the archive added an origin: decide whether the app should fetch from it.
    expect(AllowedHosts.audioHosts, {
      'chassidus.torahlearningtools.com',
      'storiesmedia.torahlearningtools.com',
      'media.heichalapp.com',
      'us-east-1.linodeobjects.com',
      'otzerhachassidus.com',
      'anchor.fm',
      'audio.zichronos.app',
      'traffic.megaphone.fm',
    });
  });

  test('the redirect hosts are the two CDN hosts seen in the live probes, and never a start URL', () {
    expect(AllowedHosts.audioRedirectHosts, {'dcs-cached.megaphone.fm', 'd3ctxlq1ktw2nl.cloudfront.net'});
    expect(AllowedHosts.isAudioUrl(Uri.parse('https://dcs-cached.megaphone.fm/x.mp3')), isFalse);
    expect(AllowedHosts.isAudioHop(Uri.parse('https://dcs-cached.megaphone.fm/x.mp3')), isTrue);
  });

  test('audio URLs must be https, default port, no user info', () {
    expect(AllowedHosts.isAudioUrl(Uri.parse('https://anchor.fm/a.m4a')), isTrue);
    expect(AllowedHosts.isAudioUrl(Uri.parse('https://ANCHOR.fm/a.m4a')), isTrue);
    expect(AllowedHosts.isAudioUrl(Uri.parse('http://anchor.fm/a.m4a')), isFalse);
    expect(AllowedHosts.isAudioUrl(Uri.parse('https://anchor.fm:8443/a.m4a')), isFalse);
    expect(AllowedHosts.isAudioUrl(Uri.parse('https://u@anchor.fm/a.m4a')), isFalse);
    expect(AllowedHosts.isAudioUrl(Uri.parse('https://evil.example/a.m4a')), isFalse);
  });

  test('owner hosts: the apex and any subdomain of an owner domain, nothing that only looks like one', () {
    expect(AllowedHosts.isOwnerHost('torahlearningtools.com'), isTrue);
    expect(AllowedHosts.isOwnerHost('rabbigoldsteinstories.torahlearningtools.com'), isTrue);
    expect(AllowedHosts.isOwnerHost('WWW.ShaarHayichudResources.com'), isTrue);
    expect(AllowedHosts.isOwnerHost('eviltorahlearningtools.com'), isFalse);
    expect(AllowedHosts.isOwnerHost('torahlearningtools.com.evil.com'), isFalse);
    expect(AllowedHosts.isOwnerHost('example.com'), isFalse);
  });

  test('every catalog host is an owner host and a tool host', () {
    for (final t in catalog) {
      expect(AllowedHosts.toolHosts, containsAll(t.hosts));
      for (final h in t.hosts) {
        expect(AllowedHosts.isOwnerHost(h), isTrue, reason: h);
      }
    }
  });

  test('the page policy: no wildcard, Turnstile on no list, stats the only other subresource host', () {
    final csp = AllowedHosts.pageCsp();
    expect(csp, isNot(contains('*')));
    expect(csp, isNot(contains('challenges.cloudflare.com')));
    expect(AllowedHosts.subresourceHosts, {'stats.torahlearningtools.com'});
    expect(AllowedHosts.maxAudioRedirects, 5);
  });
}
