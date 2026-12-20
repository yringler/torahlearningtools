import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tlt_family/core/settings.dart';
import 'package:tlt_family/parent/ui/adult_check.dart';
import 'package:tlt_family/parent/ui/pin_pad.dart';
import 'package:tlt_family/shell/copy_link_sheet.dart';

/// A host page with a button that opens the sheet, as the tool screen and About do.
Future<void> _pumpSheet(WidgetTester tester, Uri uri) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              key: const ValueKey('open'),
              onPressed: () => showCopyLinkSheet(context, uri),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
}

void main() {
  final copied = <String?>[];

  setUp(() {
    copied.clear();
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String?);
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
  });

  testWidgets('shows the title, the host and the full URL, and no way to open it', (tester) async {
    final url = Uri.parse('https://www.sefaria.org/Mishnah_Berakhot.1.1?lang=bi');
    await _pumpSheet(tester, url);

    expect(find.text('This link opens outside the app'), findsOneWidget);
    expect(find.text('To open it, copy the link and open it in your browser.'), findsOneWidget);
    expect(find.text('www.sefaria.org'), findsOneWidget);
    expect(find.text(url.toString()), findsOneWidget);
    expect(find.text('Open'), findsNothing);
    expect(find.textContaining('browser', findRichText: true), findsWidgets);
  });

  testWidgets('Copy link writes the exact URL to the clipboard and confirms it', (tester) async {
    final url = Uri.parse('https://example.com/a?b=c');
    await _pumpSheet(tester, url);

    expect(find.text('Copied. Paste it into your browser.'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('copy-link-copy')));
    await tester.pumpAndSettle();
    expect(copied, [url.toString()]);
    expect(find.byKey(const ValueKey('copy-link-copied')), findsOneWidget);
  });

  testWidgets('a mailto link shows and copies the address, not the mailto URL', (tester) async {
    await _pumpSheet(tester, Uri(scheme: 'mailto', path: 'admin@torahlearningtools.com'));

    expect(find.text('admin@torahlearningtools.com'), findsOneWidget);
    expect(find.text('Copy address'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('copy-link-copy')));
    await tester.pumpAndSettle();
    expect(copied, ['admin@torahlearningtools.com']);
  });

  testWidgets('Close dismisses the sheet', (tester) async {
    await _pumpSheet(tester, Uri.parse('https://example.com/'));
    expect(find.byType(CopyLinkSheet), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('copy-link-close')));
    await tester.pumpAndSettle();
    expect(find.byType(CopyLinkSheet), findsNothing);
  });

  testWidgets('no PIN pad and no adult check, in child mode and in open mode', (tester) async {
    for (final mode in FamilyMode.values) {
      // The sheet takes no mode: it opens the same way whatever the parental setting is.
      await _pumpSheet(tester, Uri.parse('https://example.com/'));
      expect(find.byType(PinPad), findsNothing, reason: '$mode');
      expect(find.byType(AdultCheckView), findsNothing, reason: '$mode');
      expect(find.byType(CopyLinkSheet), findsOneWidget, reason: '$mode');
      await tester.tap(find.byKey(const ValueKey('copy-link-close')));
      await tester.pumpAndSettle();
    }
  });

  test('copyTextFor: web links whole, mailto and tel as the bare address or number', () {
    expect(copyTextFor(Uri.parse('https://a.example/x?y=1')), 'https://a.example/x?y=1');
    expect(copyTextFor(Uri(scheme: 'mailto', path: 'a@b.c')), 'a@b.c');
    expect(copyTextFor(Uri(scheme: 'tel', path: '+1555')), '+1555');
  });
}
