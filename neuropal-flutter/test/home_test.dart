// Home: how one is, what comes next, the minimum day, what to read on, in
// the order and the sizes the person chose, and quiet when it is too much.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/calm/calm_screen.dart';
import 'package:neuropal/day/day_models.dart';
import 'package:neuropal/home/check_in_slider.dart';
import 'package:neuropal/home/home_logic.dart';
import 'package:neuropal/pal/pal_screen.dart';
import 'package:neuropal/reader/reader_host.dart';
import 'package:neuropal/reader/reader_screen.dart';
import 'package:neuropal/shell/places.dart';
import 'package:provider/provider.dart';

import 'helpers/app.dart';
import 'helpers/library.dart';

const _slider = 'How are you, 0 to 100';

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void _reading(FakeLibrary library) => library.rows = [
  row(
    textId,
    'Ghost imaging',
    more: {
      'wordCount': 6000,
      'readingProgress': 0.5,
      'lastReadAt': '2026-12-23T10:00:00.000Z',
    },
  ),
  row(bookId, 'Un libro', type: 'epub'),
];

/// Thursday 24 December, ten in the morning, wherever the test runs.
void _morning(FakeLibrary library) => library.now = DateTime(2026, 12, 24, 10);

void main() {
  test('what the words say about time', () {
    expect(whenAnchor(35), 'in 35 min');
    expect(whenAnchor(130), 'in 2 h 10 min');
    expect(whenAnchor(0), 'now');
    expect(whenAnchor(-14), 'now');
    expect(whenAnchor(-60), '1 h ago');
    final at = DateTime(2026, 12, 24, 19);
    expect(greeting(at, 'Ryx Example'), 'Good evening, Ryx');
    expect(greeting(at, null), 'Good evening');
  });

  screenTest('checking in: by a word, and changed later', (tester) async {
    final app = await App.open(tester, arrange: _morning);
    final day = app.services.day;
    expect(find.text('Good morning, Ryx'), findsOneWidget);
    expect(find.text('Thursday, 24 December'), findsOneWidget);
    expect(find.text('How are you right now?'), findsOneWidget);
    await app.tap(find.text('A bit off'));
    expect(day.state, NervousState.yellow);
    expect(find.text('How are you right now?'), findsNothing);
    expect(find.text('A bit off since 10:00 AM'), findsOneWidget);
    await app.later(const Duration(minutes: 20));
    await app.tap(find.text('Change'));
    await app.tap(find.text('Okay'));
    expect(find.text('Okay since 10:20 AM'), findsOneWidget);
    // The next day asks again: yesterday's says nothing about now.
    app.library.now = DateTime(2026, 12, 25, 9);
    await app.later(const Duration(minutes: 1));
    expect(find.text('How are you right now?'), findsOneWidget);
  });

  screenTest(
    'with a screen reader the slider only says it, and opens nothing',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await App.open(tester, arrange: _morning);
      final slider = find.semantics.byLabel(_slider);
      for (var i = 0; i < 4; i++) {
        tester.semantics.increase(slider);
        await tester.pump();
      }
      expect(app.services.day.state, isNull, reason: 'a second after the last');
      await tester.pump(kStepSave);
      await app.settle();
      expect(app.services.day.state, NervousState.red);
      expect(find.byType(CalmScreen), findsNothing);
      semantics.dispose();
    },
  );

  screenTest('Overwhelmed opens the calming steps, and Home goes quiet', (
    tester,
  ) async {
    final app = await App.open(tester, arrange: _morning);
    await app.tap(find.text('Overwhelmed'));
    expect(find.byType(CalmScreen), findsOneWidget);
    await app.back();
    expect(find.text('Open the calming steps'), findsOneWidget);
    expect(find.text('Minimum day'), findsNothing);
    await app.tap(find.text('Show the rest of the page'));
    expect(find.text('Minimum day'), findsOneWidget);
  });

  screenTest('the next anchor: done, edited, and what is left over', (
    tester,
  ) async {
    late String meds;
    final app = await App.open(
      tester,
      arrange: _morning,
      before: (s) {
        meds = s.day.addAnchor(
          const AnchorInput(title: 'Morning meds', hour: 8, minute: 15),
        )!;
        s.day.addAnchor(
          const AnchorInput(title: 'Lunch', hour: 12, minute: 30),
        );
      },
    );
    final day = app.services.day;
    expect(find.text('12:30 PM, in 2 h 30 min'), findsOneWidget);
    expect(find.text('8:15 AM, 1 h 45 min ago'), findsOneWidget);
    await app.tap(find.text('Morning meds'));
    expect(day.isAnchorDone(day.anchorById(meds)!), isTrue);
    expect(find.text('Not ticked off yet'), findsNothing);

    await app.tap(named('Edit Lunch'));
    await app.type(field('Name'), 'Late lunch');
    await app.tap(named('Later hour'));
    await app.tap(named('5 minutes later'));
    await app.tap(find.text('Save'));
    expect(find.text('1:35 PM, in 3 h 35 min'), findsOneWidget);
    await app.tap(named('Done: Late lunch'));
    // None is left: Pal has an idea, made on the phone.
    expect(find.text('Pal suggests'), findsOneWidget);
    await app.tap(find.text('Something else'));
    expect(find.text('Pal suggests'), findsOneWidget);
  });

  screenTest('anchors: added at the next full hour, deleted, and back again', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final app = await App.open(tester, arrange: _morning);
    final day = app.services.day;
    await app.tap(find.text('All anchors'));
    await app.tap(find.text('Add an anchor'));
    await app.tap(find.text('Save'));
    expect(find.text('Give the anchor a name.'), findsOneWidget);
    await app.type(field('Name'), 'Walk');
    tester.semantics.increase(find.semantics.byLabel('Hour'));
    await tester.pump();
    await app.tap(find.text('± 15 min'));
    await app.tap(find.text('Move'));
    await app.tap(find.text('Save'));
    final a = day.anchors.single;
    expect((a.title, a.hour, a.minute, a.flex), ('Walk', 12, 0, 15));
    expect(a.kind, AnchorCategory.move);
    expect(find.text('“Walk” is at 12:00 PM.'), findsOneWidget);

    await app.tap(named('Edit Walk'));
    await app.tap(named('Delete Walk'));
    expect(day.anchors, isEmpty);
    await app.tap(find.text('Undo'));
    expect(day.anchors.single.title, 'Walk');
    semantics.dispose();
  });

  screenTest('the minimum day: tick, add, remove and undo', (tester) async {
    final app = await App.open(tester, arrange: _morning);
    final day = app.services.day;
    expect(find.text('0 of 3 done'), findsOneWidget);
    await app.tap(find.text('Take meds'));
    expect(find.text('1 of 3 done'), findsOneWidget);
    await app.tap(named('Edit your minimum day'));
    await app.type(
      find.widgetWithText(TextField, 'Something small for today'),
      'Email the lab',
    );
    await app.tap(find.byTooltip('Add it'));
    expect(day.tasks.last.title, 'Email the lab');
    await app.tap(named('Remove Walk'));
    expect(day.tasks.map((t) => t.title), isNot(contains('Walk')));
    await app.tap(find.text('Undo'));
    expect(day.tasks.map((t) => t.title), contains('Walk'));
  });

  screenTest('Continue reading: where it was left, or the voice at once', (
    tester,
  ) async {
    final app = await App.open(
      tester,
      arrange: (l) {
        _morning(l);
        _reading(l);
      },
    );
    await app.tap(named('Listen to Ghost imaging'));
    expect(find.byType(ReaderScreen), findsOneWidget);
    final host = tester.element(find.byType(ReaderScreen)).read<ReaderHost>();
    expect(host.session!.isSpeaking, isTrue);
  });

  screenTest('nothing begun: no empty place where reading would be', (
    tester,
  ) async {
    await App.open(tester, arrange: _morning);
    expect(find.text('Continue reading'), findsNothing);
  });

  screenTest('the order, the sizes and the rules are the person’s', (
    tester,
  ) async {
    const look =
        '{"v":1,"skin":"signal","home":{"tiles":['
        '{"id":"reading","size":"S","hidden":false},'
        '{"id":"mvd","size":"S","hidden":false},'
        '{"id":"state","size":"S","hidden":false},'
        '{"id":"pal","size":"L","hidden":false},'
        '{"id":"anchor","size":"M","hidden":true},'
        '{"id":"focus","size":"M","hidden":true}],'
        '"rules":[{"scope":"Weekdays","tile":"state","act":"first"}]}}';
    final app = await App.open(
      tester,
      look: look,
      arrange: (l) {
        _morning(l);
        _reading(l);
      },
    );
    expect(find.byType(CheckInSlider), findsNothing, reason: 'S: only words');
    expect(
      _top(tester, 'How are you right now?'),
      lessThan(_top(tester, 'Ghost imaging')),
    );
    expect(
      _top(tester, 'Ghost imaging'),
      lessThan(_top(tester, 'Minimum day')),
    );
    expect(find.text('Focus with Pal'), findsNothing);
    expect(find.text('Stay hydrated'), findsNothing);
    await app.tap(find.text('Minimum day'));
    expect(find.text('Stay hydrated'), findsOneWidget);
    await app.tap(named(RegExp('^Pal: ')));
    expect(find.byType(PalScreen), findsOneWidget);
    expect(app.shell.place, Place.pal);
  });
}
