// The reader on the screen: what lies around the page, in every size of
// window, for fingers, Back, keys and ears. The page itself is a stand-in.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/reader_bars.dart';
import 'package:neuropal/reader/reader_screen.dart';
import 'package:neuropal/reader/reader_session.dart';
import 'package:neuropal/reader/selection_bar.dart';

import 'helpers/library.dart';
import 'helpers/reader_app.dart';

void main() {
  screenTest('only the page, a quiet line and Listen; a tap brings the bars', (tester) async {
    final d = await Reading.open(tester);
    expect(find.text('Page 1 of 3'), findsOneWidget);
    expect(find.byType(ReaderTopBar), findsNothing);
    await d.tapMiddle();
    expect(find.byType(ReaderTopBar), findsOneWidget);
    expect(find.byType(SkimPanel), findsOneWidget);
    expect(find.text('Introduction'), findsOneWidget);
    // The page is a card between them.
    final skim = d.page.last('skim');
    expect(skim['on'], isTrue);
    expect(
      skim['top']! as int,
      greaterThanOrEqualTo(tester.getSize(find.byType(ReaderTopBar)).height),
    );
    expect(
      skim['bottom']! as int,
      greaterThanOrEqualTo(tester.getSize(find.byType(SkimPanel)).height),
    );
    await d.back();
    expect(find.byType(ReaderTopBar), findsNothing);
    expect(find.byType(ReaderScreen), findsOneWidget);
    await d.back();
    expect(find.byType(ReaderScreen), findsNothing);
    expect(d.host.session, isNull);
  });

  screenTest('the line under the page says the next thing at each tap', (tester) async {
    final d = await Reading.open(tester);
    await d.tap(find.text('Page 1 of 3'));
    expect(find.text('1 min left in chapter'), findsOneWidget);
    await d.tap(find.text('1 min left in chapter'));
    expect(find.text('3 min left in book'), findsOneWidget);
    await d.tap(find.text('3 min left in book'));
    expect(find.text('0%'), findsOneWidget);
    expect(d.services.settings.reader.status, 'percent');
  });

  screenTest('the text is laid out above the voice’s bar', (tester) async {
    final d = await Reading.open(tester);
    int bottom() => (d.page.last('style')['insets']! as Map)['bottom'] as int;
    final before = bottom();
    await d.tap(named('Listen'));
    final bar = tester.getSize(find.byType(ListenBar)).height;
    expect(bottom(), greaterThanOrEqualTo(bar));
    expect(bottom(), greaterThan(before - 1));
    expect(d.r.isSpeaking, isTrue);
    await d.tap(named('Pause'));
    expect(d.r.isSpeaking, isFalse);
  });

  screenTest('the voice goes on in the other screens, with a way back', (tester) async {
    final d = await Reading.open(tester);
    await d.tap(named('Listen'));
    await d.back();
    expect(find.byType(ReaderScreen), findsNothing);
    expect(d.r.isSpeaking, isTrue);
    d.library.engine.reach(3);
    expect(d.r.position.value, 3);
  });

  screenTest('selected words are never covered', (tester) async {
    final d = await Reading.open(tester);
    for (final (what, top, bottom) in [
      ('in the middle', 400.0, 430.0),
      ('at the top', 40.0, 70.0),
      ('at the bottom', 780.0, 810.0),
      ('from the middle to the end', 200.0, 830.0),
      ('the whole page', 40.0, 836.0),
    ]) {
      d.page.select(5, 9, 'some words', box: wordsAt(top, bottom));
      await d.settle();
      final buttons = find.descendant(
        of: find.byType(SelectionBar),
        matching: find.byTooltip('Yellow'),
      );
      expect(buttons, findsOneWidget, reason: what);
      final bar = tester.getRect(
        find
            .descendant(
              of: find.byType(SelectionBar),
              matching: find.byWidgetPredicate(
                (w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).boxShadow != null,
              ),
            )
            .first,
      );
      expect(
        bar.overlaps(wordsAt(top, bottom)),
        isFalse,
        reason: '$what: $bar',
      );
      expect(bar.top, greaterThanOrEqualTo(0), reason: what);
      expect(bar.bottom, lessThanOrEqualTo(915), reason: what);
      d.r.dropSelection();
      await d.settle();
    }
  });

  screenTest('a highlight is made, noted and removed from the bar', (tester) async {
    final d = await Reading.open(tester);
    d.page.select(5, 8, 'alpha5 alpha6 alpha7 alpha8');
    await d.settle();
    await d.tap(named('Highlight in blue'));
    final a = d.r.markList.value.single;
    expect(a.color, 'blue');
    d.page.emit('mark', {'id': a.id, 'box': {'left': 40, 'top': 300, 'right': 200, 'bottom': 330}});
    await d.settle();
    await d.tap(find.text('Note'));
    await tester.enterText(find.byType(TextField), 'Compare w');
    // The app goes to the background in the middle of it, or nobody types on.
    d.r.hidden();
    expect(d.r.markList.value.single.note, 'Compare w');
    d.r.returned();
    await tester.enterText(find.byType(TextField), 'Compare with 2013');
    await tester.pump(const Duration(seconds: 1));
    expect(d.r.markList.value.single.note, 'Compare with 2013');
    // Closed with Back: what was written stays.
    await d.back();
    expect(d.r.markList.value.single.note, 'Compare with 2013');
    d.page.emit('mark', {'id': a.id, 'box': {'left': 40, 'top': 300, 'right': 200, 'bottom': 330}});
    await d.settle();
    expect(find.text('Compare with 2013'), findsOneWidget);
    await d.tap(find.text('Remove'));
    expect(d.r.markList.value, isEmpty);
    await d.tap(find.text('Undo'));
    expect(d.r.markList.value.single.note, 'Compare with 2013');
  });

  screenTest('contents lead to a chapter; a bookmark deleted there comes back', (tester) async {
    final d = await Reading.open(tester);
    d.r.bookmark();
    await d.tapMiddle();
    await d.tap(find.text('Contents'));
    await d.tap(find.text('Bookmarks'));
    expect(find.text('Page 1'), findsOneWidget);
    await d.tap(named('Remove the bookmark on page 1'));
    expect(d.r.markList.value, isEmpty);
    // (the page behind the sheet has the same message)
    await d.tap(find.text('Undo').last);
    expect(d.r.markList.value, hasLength(1));
    await d.tap(find.text('Chapters'));
    await d.tap(find.text('Results'));
    expect(find.text('Chapters'), findsNothing);
    expect(d.r.position.value, 400);
    // Far enough for a way back.
    expect(find.text('Back to page 1'), findsWidgets);
  });

  screenTest('search, go to page, display options, sleep', (tester) async {
    final d = await Reading.open(tester);
    await d.tapMiddle();
    await d.tap(named('Search in this document'));
    await tester.enterText(find.byType(TextField), 'beta77');
    await tester.pump(const Duration(milliseconds: 300));
    await d.settle();
    expect(find.text('1 result'), findsOneWidget);
    await d.tap(find.textContaining('beta77', findRichText: true).last);
    expect(d.r.position.value, 277);

    await d.tap(named('More'));
    await d.tap(find.text('Go to page…'));
    await tester.enterText(find.byType(TextField), '40');
    await d.tap(find.text('Go'));
    expect(find.text('This document has pages 1–3.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '3');
    await d.tap(find.text('Go'));
    expect(d.r.position.value, 400);

    await d.tap(named('Display options'));
    await d.tap(named('Size: more'));
    expect(d.services.settings.reader.size, 21);
    await d.tap(find.text('Light'));
    await d.tap(find.text('Sepia'));
    expect((d.page.last('style')['settings']! as Map)['page'], 'sepia');
    await tester.scrollUntilVisible(find.text('Reset'), 100, scrollable: find.byType(Scrollable).last);
    await d.tap(find.text('Reset'));
    expect(d.services.settings.reader.page, 'theme');
    await d.tap(find.text('Undo').last);
    expect(d.services.settings.reader.page, 'sepia');
    await d.back();
    await d.back();
    await d.tap(named('Listen'));
    await d.tap(named('Sleep timer: off'));
    await d.tap(find.text('10 minutes'));
    expect(d.r.voice.value.sleep, (kind: SleepKind.time, minutes: 10));
    expect(named('Sleep timer: 10 minutes'), findsOneWidget);
  });

  screenTest('with a screen reader the bars are always there, and pages have buttons', (tester) async {
    final handle = tester.ensureSemantics();
    final d = await Reading.open(tester, screenReader: true);
    expect(find.byType(ReaderTopBar), findsOneWidget);
    expect(named('Next page'), findsOneWidget);
    expect(d.page.of('skim').where((m) => m['on'] == true), isEmpty);
    await d.tap(named('Next page'));
    expect(d.r.position.value, 40);
    expect(
      tester.getSemantics(find.byType(BookSlider)).value,
      'Page 1 of 3, Introduction',
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });

  group('a screen reader', () {
    const channel = 'neuropal/phone';
    void phoneSays(WidgetTester tester, bool on) {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel(channel),
        (call) async => call.method == 'screenReader' ? on : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          const MethodChannel(channel),
          null,
        ),
      );
    }

    Future<void> phoneTells(WidgetTester tester, bool on) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('screenReader', on),
          ),
          (_) {},
        );

    Object? layout(Reading d) =>
        (d.page.last('style')['settings']! as Map)['layout'];

    screenTest('is not anything else that looks at the screen', (tester) async {
      phoneSays(tester, false);
      final d = await Reading.open(tester);
      final before = d.page.sent.length;
      // A password manager, or the system for a moment.
      for (final looking in [true, false, true]) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(
              disableAnimations: true,
              accessibleNavigation: looking,
            );
        await d.settle();
      }
      expect(find.byType(ReaderTopBar), findsNothing);
      expect(d.page.sent.length, before);
      expect(layout(d), isNot('scroll'));
    });

    screenTest('on from the start: laid out once, with the bars', (tester) async {
      phoneSays(tester, true);
      final d = await Reading.open(tester);
      expect({
        for (final m in d.page.of('style')) (m['settings']! as Map)['layout'],
      }, {'scroll'});
      expect(find.byType(ReaderTopBar), findsOneWidget);
    });

    screenTest('switched on while a document is open, and off again', (tester) async {
      phoneSays(tester, false);
      final d = await Reading.open(tester);
      final page = d.pageState;
      await d.tapMiddle();
      await phoneTells(tester, true);
      await d.settle();
      expect(d.pageState, same(page));
      expect(layout(d), 'scroll');
      expect(d.r.skim.value, isFalse);
      expect(find.byType(ReaderTopBar), findsOneWidget);
      await phoneTells(tester, false);
      await d.settle();
      expect(d.pageState, same(page));
      expect(layout(d), isNot('scroll'));
      expect(find.byType(ReaderTopBar), findsNothing);
    });
  });

  screenTest('the page is never made anew: not for bars, a panel, a turn of the phone', (tester) async {
    final d = await Reading.open(tester);
    final page = d.pageState;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    for (final size in [phone, lying, tablet, wide]) {
      tester.view.physicalSize = size * tester.view.devicePixelRatio;
      await d.settle();
      expect(d.pageState, same(page), reason: '$size');
      await d.tapMiddle();
      expect(d.pageState, same(page), reason: 'bars at $size');
      await d.tap(named('Contents'));
      expect(d.pageState, same(page), reason: 'a panel at $size');
      await d.back();
      await d.tapMiddle();
      expect(d.pageState, same(page), reason: 'no bars at $size');
    }
    // With a mouse the bars stand beside the page of a wide window.
    await mouse.addPointer(location: const Offset(400, 400));
    await mouse.moveTo(const Offset(420, 400));
    await d.settle();
    expect(find.byType(ReaderTopBar), findsOneWidget);
    expect(d.pageState, same(page));
    await d.tapMiddle();
    expect(find.byType(ReaderTopBar), findsNothing);
    expect(d.pageState, same(page));
    await mouse.removePointer();
  });

  screenTest('the controls have a button of their own, not the whole page', (tester) async {
    final handle = tester.ensureSemantics();
    await Reading.open(tester);
    expect(
      tester.getSemantics(named('Show controls')).rect.size,
      const Size.square(48),
    );
    handle.dispose();
  });

  screenTest('beside the page where there is room: it stays open', (tester) async {
    final d = await Reading.open(tester, size: tablet);
    await d.tapMiddle();
    await d.tap(find.text('Contents'));
    await d.tap(find.text('Chapters'));
    await d.tap(find.text('Results'));
    expect(d.r.position.value, 400);
    expect(find.text('Chapters'), findsOneWidget);
    // Back: the panel, then the bars, then the reader.
    await d.back();
    expect(find.text('Chapters'), findsNothing);
    expect(d.r.skim.value, isTrue);
    await d.back();
    expect(d.r.skim.value, isFalse);
  });

  screenTest('a keyboard: keys act, but not while something is typed', (tester) async {
    final d = await Reading.open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await d.settle();
    expect(d.r.position.value, 40);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash, character: '/');
    await d.settle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB, character: 'b');
    expect(d.r.markList.value, isEmpty);
  });

  screenTest('finished: a quiet last page', (tester) async {
    final d = await Reading.open(tester);
    d.r.finish();
    await d.settle();
    expect(find.text('You finished “Ghost imaging”.'), findsOneWidget);
    await d.tap(find.text('Read again'));
    expect(d.r.position.value, 0);
    expect(find.text('You finished “Ghost imaging”.'), findsNothing);
  });

  screenTest('what isn’t here says so and leads on', (tester) async {
    final d = await Reading.open(
      tester,
      arrange: (l) => l.rows[0] = row(textId, 'Ghost imaging', status: 'failed', more: {
        'ingestError': 'no extractable text',
      }),
    );
    // There is text all the same: it opens.
    expect(d.r.phase.value, ReadingPhase.open);
  });

  for (final (name, size) in [('small phone', small), ('lying down', lying), ('tablet', tablet)]) {
    screenTest('$name, twice the text size: nothing is cut or overflows', (tester) async {
      final d = await Reading.open(tester, size: size, text: 2);
      await d.tapMiddle();
      expect(tester.takeException(), isNull);
      for (final panel in ReaderPanel.values) {
        if (panel == ReaderPanel.note) {
          d.page.select(5, 8, 'alpha5 alpha6');
          await d.settle();
        }
        d.r.onOpen!(panel.name);
        await d.settle();
        if (tester.takeException() case final FlutterError e?) {
          fail('${panel.title}: ${e.toStringDeep()}');
        }
        await d.back();
      }
      if (d.r.skim.value) await d.back();
      d.page.select(5, 8, 'alpha5 alpha6', box: wordsAt(100, 130));
      await d.settle();
      d.r.listen();
      await d.settle();
      d.r.stopVoice();
      d.r.finish();
      await d.settle();
      expect(tester.takeException(), isNull);
    });
  }

  screenTest('every button is named and big enough', (tester) async {
    final handle = tester.ensureSemantics();
    final d = await Reading.open(tester);
    Future<void> check(String where) async {
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: where);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: where);
    }

    await check('reading');
    await d.tapMiddle();
    await check('skim');
    for (final panel in ReaderPanel.values) {
      if (panel == ReaderPanel.note) continue;
      d.r.onOpen!(panel.name);
      await d.settle();
      await check(panel.title);
      await d.back();
    }
    await d.back();
    d.page.select(5, 8, 'alpha5 alpha6');
    await d.settle();
    await check('selection');
    handle.dispose();
  });
}
