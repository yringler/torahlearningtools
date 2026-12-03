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
      expect(main('https://chederflashcards.torahlearningtools.com/week/3'), const NavSwitchTo(ToolId.flashcards));
      expect(main('https://bedtimestories.torahlearningtools.com/'), const NavSwitchTo(ToolId.bedtimestories));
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

    test('the landing page and other sites go outside, behind the PIN', () {
      expect(main('https://torahlearningtools.com/'), NavExternal(Uri.parse('https://torahlearningtools.com/')));
      expect(main('https://www.torahlearningtools.com/privacy'), isA<NavExternal>());
      expect(main('https://example.com/'), NavExternal(Uri.parse('https://example.com/')));
      expect(main('http://example.com/'), isA<NavExternal>());
      expect(main('https://play.google.com/store/apps/details?id=x'), isA<NavExternal>());
      expect(main('https://evil.com/byheart.torahlearningtools.com'), isA<NavExternal>());
      expect(main('https://byheart.torahlearningtools.com.evil.com/'), isA<NavExternal>());
    });

    test('mailto:, tel: and intent: go outside, behind the PIN', () {
      expect(main('mailto:someone@example.com'), NavExternal(Uri.parse('mailto:someone@example.com')));
      expect(main('tel:+15551234'), isA<NavExternal>());
      expect(main('intent://scan/#Intent;scheme=zxing;end'), isA<NavExternal>());
    });

    test('a catalog host over http is not that tool', () {
      expect(main('http://chederflashcards.torahlearningtools.com/'), isA<NavExternal>());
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
        const NavSwitchTo(ToolId.byheart),
      );
    });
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
    });
  });
}
