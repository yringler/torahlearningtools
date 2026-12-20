import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/core/catalog.dart';
import 'package:tlt_family/shell/nav_policy.dart';

void main() {
  const enabled = {ToolId.byheart, ToolId.flashcards, ToolId.bedtimestories};

  NavDecision main(String url, {ToolId current = ToolId.byheart}) =>
      decide(Uri.parse(url), isMainFrame: true, current: current, enabled: enabled);
  NavDecision sub(String url, {ToolId current = ToolId.byheart}) =>
      decide(Uri.parse(url), isMainFrame: false, current: current, enabled: enabled);

  group('main frame', () {
    test('own host is allowed, any path, query or fragment', () {
      expect(main('https://byheart.torahlearningtools.com/'), const NavAllow());
      expect(main('https://byheart.torahlearningtools.com/library/berakhot?x=1#top'), const NavAllow());
      expect(main('https://BYHEART.torahlearningtools.com/'), const NavAllow());
      expect(main('https://byheart.torahlearningtools.com:443/'), const NavAllow());
    });

    test('own host over http, another port or with user info never loads', () {
      expect(main('http://byheart.torahlearningtools.com/'), const NavBlocked());
      expect(main('https://byheart.torahlearningtools.com:8443/'), const NavBlocked());
      expect(main('https://user@byheart.torahlearningtools.com/'), const NavBlocked());
    });

    test('another enabled tool switches tools', () {
      expect(
        main('https://chederflashcards.torahlearningtools.com/week/3'),
        NavSwitchTo(ToolId.flashcards, Uri.parse('https://chederflashcards.torahlearningtools.com/week/3')),
      );
      expect(
        main('https://bedtimestories.torahlearningtools.com/'),
        NavSwitchTo(ToolId.bedtimestories, Uri.parse('https://bedtimestories.torahlearningtools.com/')),
      );
    });

    test('a disabled tool asks a parent', () {
      expect(main('https://kidsstories.torahlearningtools.com/'), const NavBlocked(ToolId.kidsstories));
      expect(main('https://storylibrary.torahlearningtools.com/search'), const NavBlocked(ToolId.storylibrary));
    });

    test('the legal pages open in the view', () {
      expect(main('https://torahlearningtools.com/privacy'), const NavAllow());
      expect(main('https://torahlearningtools.com/privacy.html'), const NavAllow());
      expect(main('https://torahlearningtools.com/delete-account'), const NavAllow());
      expect(main('https://torahlearningtools.com/delete-account.html?x#y'), const NavAllow());
    });

    test('the owner\'s other sites load in the current tool\'s view', () {
      expect(main('https://torahlearningtools.com/'), const NavAllow());
      expect(main('https://www.torahlearningtools.com/privacy'), const NavAllow());
      expect(main('https://rabbigoldsteinstories.torahlearningtools.com/support/'), const NavAllow());
      expect(main('https://kids.torahlearningtools.com/'), const NavAllow());
      expect(main('https://missions.torahlearningtools.com/x?y#z'), const NavAllow());
      expect(main('https://www.shaarhayichudresources.com/'), const NavAllow());
      expect(main('https://shaarhayichudresources.com/', current: ToolId.shiurim), const NavAllow());
    });

    test('other sites, http and look-alike hosts are shown to copy, never loaded', () {
      expect(main('https://example.com/'), NavCopyLink(Uri.parse('https://example.com/')));
      expect(main('http://example.com/'), isA<NavCopyLink>());
      expect(main('https://play.google.com/store/apps/details?id=x'), isA<NavCopyLink>());
      expect(main('https://www.thelivingsidrah.com/order/'), isA<NavCopyLink>());
      expect(main('https://www.sefaria.org/Mishnah_Berakhot.1.1'), isA<NavCopyLink>());
      expect(main('https://evil.com/byheart.torahlearningtools.com'), isA<NavCopyLink>());
      expect(main('https://byheart.torahlearningtools.com.evil.com/'), isA<NavCopyLink>());
      expect(main('https://eviltorahlearningtools.com/'), isA<NavCopyLink>());
      expect(main('https://torahlearningtools.com@evil.com/'), isA<NavCopyLink>());
    });

    test('owner hosts over http, another port or with user info are shown to copy', () {
      expect(main('http://kids.torahlearningtools.com/'), isA<NavCopyLink>());
      expect(main('https://kids.torahlearningtools.com:8443/'), isA<NavCopyLink>());
      expect(main('https://user@kids.torahlearningtools.com/'), isA<NavCopyLink>());
    });

    test('Turnstile is never loaded, even as a main-frame link', () {
      expect(main('https://challenges.cloudflare.com/x'), isA<NavCopyLink>());
    });

    test('mailto:, tel: and intent: are shown to copy, never opened', () {
      expect(main('mailto:someone@example.com'), NavCopyLink(Uri.parse('mailto:someone@example.com')));
      expect(main('tel:+15551234'), isA<NavCopyLink>());
      expect(main('intent://scan/#Intent;scheme=zxing;end'), isA<NavCopyLink>());
    });

    test('a catalog host over http is not that tool, and is shown to copy', () {
      expect(main('http://chederflashcards.torahlearningtools.com/'), isA<NavCopyLink>());
    });

    test('audio hosts are not pages: a main-frame link to them is shown to copy', () {
      expect(main('https://media.heichalapp.com/x.mp3', current: ToolId.shiurim), isA<NavCopyLink>());
      expect(main('https://anchor.fm/s/4a0fa010/podcast/play/x.m4a'), isA<NavCopyLink>());
    });

    test('javascript:, data:, blob:, file: and about: are dropped silently', () {
      expect(main('javascript:alert(1)'), const NavBlocked());
      expect(main('data:text/html,hi'), const NavBlocked());
      expect(main('blob:https://byheart.torahlearningtools.com/abc'), const NavBlocked());
      expect(main('file:///etc/passwd'), const NavBlocked());
      expect(main('about:blank'), const NavBlocked());
    });

    test('the same rules from another tool', () {
      expect(main('https://chederflashcards.torahlearningtools.com/', current: ToolId.flashcards), const NavAllow());
      expect(
        main('https://byheart.torahlearningtools.com/', current: ToolId.flashcards),
        NavSwitchTo(ToolId.byheart, Uri.parse('https://byheart.torahlearningtools.com/')),
      );
    });
  });

  group('the shiurim tools', () {
    test('the archive tool owns the landing page and the static archive', () {
      expect(main('https://shiurim.torahlearningtools.com/', current: ToolId.shiurim), const NavAllow());
      expect(main('https://archive.shiurim.torahlearningtools.com/r/123', current: ToolId.shiurim), const NavAllow());
      expect(main('http://archive.shiurim.torahlearningtools.com/', current: ToolId.shiurim), const NavBlocked());
    });

    test('links between the shiurim sites switch tools, or ask a parent', () {
      NavDecision fromArchive(String url, Set<ToolId> on) =>
          decide(Uri.parse(url), isMainFrame: true, current: ToolId.shiurim, enabled: on);
      const explore = 'https://explore.shiurim.torahlearningtools.com/#/today';
      const collections = 'https://collections.shiurim.torahlearningtools.com/tanya/';
      // The switch keeps the page the link asked for.
      expect(
        fromArchive(explore, {ToolId.shiurim, ToolId.shiurimexplore}),
        NavSwitchTo(ToolId.shiurimexplore, Uri.parse(explore)),
      );
      expect(fromArchive(collections, {ToolId.shiurim}), const NavBlocked(ToolId.shiurimcollections));
      expect(
        decide(
          Uri.parse('https://archive.shiurim.torahlearningtools.com/'),
          isMainFrame: true,
          current: ToolId.shiurimcollections,
          enabled: {ToolId.shiurim},
        ),
        NavSwitchTo(ToolId.shiurim, Uri.parse('https://archive.shiurim.torahlearningtools.com/')),
      );
    });

    test('subframes on either of the archive tool hosts are allowed', () {
      expect(sub('https://archive.shiurim.torahlearningtools.com/x', current: ToolId.shiurim), const NavAllow());
      expect(sub('https://explore.shiurim.torahlearningtools.com/', current: ToolId.shiurim), const NavBlocked());
    });
  });

  test('isToolPage: only https pages on the tool\'s own hosts', () {
    expect(isToolPage(Uri.parse('https://archive.shiurim.torahlearningtools.com/r/1'), ToolId.shiurim), isTrue);
    expect(isToolPage(Uri.parse('https://shiurim.torahlearningtools.com/'), ToolId.shiurim), isTrue);
    expect(isToolPage(Uri.parse('https://explore.shiurim.torahlearningtools.com/'), ToolId.shiurim), isFalse);
    expect(isToolPage(Uri.parse('http://shiurim.torahlearningtools.com/'), ToolId.shiurim), isFalse);
    expect(isToolPage(Uri.parse('https://shiurim.torahlearningtools.com:8443/'), ToolId.shiurim), isFalse);
  });

  group('subframes', () {
    test('only the tool host loads in a subframe', () {
      expect(sub('https://byheart.torahlearningtools.com/embed'), const NavAllow());
      expect(sub('about:blank'), const NavAllow());
      expect(sub('about:srcdoc'), const NavAllow());
    });

    test('a Turnstile subframe is blocked silently', () {
      expect(
        sub('https://challenges.cloudflare.com/cdn-cgi/challenge-platform/h/b/turnstile/if/ov2/av0/rcv0/0/abc'),
        const NavBlocked(),
      );
    });

    test('other tools, the legal pages and other sites are blocked in a subframe', () {
      expect(sub('https://chederflashcards.torahlearningtools.com/'), const NavBlocked());
      expect(sub('https://torahlearningtools.com/privacy'), const NavBlocked());
      expect(sub('https://www.youtube.com/embed/x'), const NavBlocked());
      expect(sub('mailto:a@b.c'), const NavBlocked());
      expect(sub('http://byheart.torahlearningtools.com/'), const NavBlocked());
      expect(sub('https://kids.torahlearningtools.com/'), const NavBlocked());
    });
  });
}
