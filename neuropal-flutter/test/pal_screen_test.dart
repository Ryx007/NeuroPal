// Pal's page: one next step, a task in small steps, a place for thoughts,
// company, and a talk; and what happens when somebody writes that they want
// to die: nothing is sent, the careful answer and people to call are there.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neuropal/calm/calm_screen.dart';
import 'package:neuropal/calm/help_lines.dart';
import 'package:neuropal/day/day_models.dart';
import 'package:neuropal/pal/crisis.dart';
import 'package:neuropal/pal/pal_controller.dart';
import 'package:neuropal/pal/pal_logic.dart';
import 'package:neuropal/pal/pal_models.dart';
import 'package:neuropal/reader/reader_screen.dart';
import 'package:neuropal/settings/pal_topic.dart';
import 'package:neuropal/shell/places.dart';
import 'package:neuropal/theme/tokens.g.dart';

import 'helpers/app.dart';
import 'helpers/fakes.dart';
import 'helpers/library.dart';

final _gentle = kPalLines['Gentle']!;

List<http.Request> _toPal(App app) => [
  for (final r in app.library.requests)
    if (r.url.path.startsWith('/api/pal/')) r,
];

Future<App> _open(
  WidgetTester tester,
  PalTool tool, {
  Size size = phone,
  double text = 1,
  void Function(FakeLibrary)? arrange,
}) async {
  final app = await App.open(
    tester,
    size: size,
    text: text,
    arrange: (l) {
      l.now = DateTime(2026, 12, 24, 10);
      arrange?.call(l);
    },
  );
  app.shell.goPal(tool);
  await app.settle();
  return app;
}

Future<void> _write(App app, String text) async {
  await app.type(find.byType(TextField), text);
  await app.tap(find.byTooltip('Send'));
}

void main() {
  screenTest('What now?: a check-in, one idea with a reason, and doing it', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.now);
    expect(find.text(_gentle['helloUnset']!), findsOneWidget);
    await app.tap(find.text('A bit off'));
    expect(app.services.day.state, NervousState.yellow);
    expect(find.text('How are you right now? It helps to pick.'), findsNothing);
    expect(find.textContaining('Stay hydrated'), findsOneWidget);
    await app.tap(find.text('Something else'));
    expect(find.textContaining('Take meds'), findsOneWidget);
    await app.tap(find.text('Do it'));
    final sit = app.services.pal.sit!;
    expect((sit.minutes, sit.label, sit.taskId), (10, 'Take meds', 'mvd-2'));
    expect(find.text('10 min left'), findsOneWidget);
    app.services.pal.forgetSession();
  });

  screenTest('overwhelmed: only the calming steps, and nothing else asked', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.now);
    app.services.day.recordCheckin(NervousState.red, 0.9);
    await app.settle();
    expect(find.text(_gentle['helloOver']!), findsOneWidget);
    expect(
      find.text('Nothing else is needed from you right now.'),
      findsOneWidget,
    );
    await app.tap(find.text('Open the calming steps'));
    expect(find.byType(CalmScreen), findsOneWidget);
  });

  screenTest('an idea about a document opens it, with Pal beside', (
    tester,
  ) async {
    final app = await _open(
      tester,
      PalTool.now,
      arrange: (l) => l.rows = [
        row(
          textId,
          'Ghost imaging',
          more: {
            'readingProgress': 0.4,
            'lastReadAt': '2026-12-23T10:00:00.000Z',
          },
        ),
      ],
    );
    app.services.day.recordCheckin(NervousState.green, 0.1);
    await app.settle();
    for (
      var i = 0;
      i < 6 && find.textContaining('Ghost imaging').evaluate().isEmpty;
      i++
    ) {
      await app.tap(find.text('Something else'));
    }
    await app.tap(find.text('Do it'));
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(app.services.pal.sit, isNotNull);
    app.services.pal.forgetSession();
  });

  screenTest('Break it down: the server’s steps, one for today, one with Pal', (
    tester,
  ) async {
    final app = await _open(
      tester,
      PalTool.breakdown,
      arrange: (l) =>
          l.routes['POST /api/pal/breakdown'] = (_) => jsonResponse({
            'steps': ['Open the file', 'Write one line', 'Save it'],
          }),
    );
    await app.type(field('The task'), 'write the intro of my thesis');
    await app.tap(find.text('Break it down').last);
    expect(jsonDecode(_toPal(app).single.body), {
      'task': 'write the intro of my thesis',
    });
    expect(find.text('3 small steps'), findsOneWidget);
    await app.tap(named('Put “Write one line” on your minimum day'));
    expect(app.services.day.tasks.last.title, 'Write one line');
    expect(named('“Write one line” is on your minimum day'), findsOneWidget);
    await app.tap(find.text('Do step 1 with me'));
    expect(app.services.pal.sit!.label, 'Open the file');
    expect(find.text('10 min left'), findsOneWidget);
    app.services.pal.forgetSession();
  });

  screenTest('without a server the steps come from this phone, and say so', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.breakdown);
    app.library.online = false;
    await app.type(field('The task'), 'write the intro of my thesis');
    await app.tap(find.text('Break it down').last);
    expect(find.text('Open the document'), findsOneWidget);
    expect(find.text(OfflineReason.offline.note), findsOneWidget);
  });

  screenTest('a task that is a cry for help is answered, not sent', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.breakdown);
    await app.type(field('The task'), 'I want to  end\tmy life');
    await app.tap(find.text('Break it down').last);
    expect(_toPal(app), isEmpty);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text(kCrisisReply), findsOneWidget);
    expect(find.textContaining('small step'), findsNothing);
    expect(find.text('112'), findsOneWidget);
    await app.tap(find.text('Open the calming steps'));
    expect(find.byType(CalmScreen), findsOneWidget);
  });

  screenTest('Talk: the message and today’s plan go out, the answer comes in', (
    tester,
  ) async {
    final app = await _open(
      tester,
      PalTool.talk,
      arrange: (l) => l.routes['POST /api/pal/chat'] = (_) => jsonResponse({
        'reply': 'Two minutes on it, then a break.',
        'crisis': false,
      }),
    );
    await _write(app, 'I can’t start my thesis');
    final body = jsonDecode(_toPal(app).single.body) as Map;
    expect(body['message'], 'I can’t start my thesis');
    expect((body['context'] as Map)['palName'], 'Pal');
    expect(named('You: I can’t start my thesis'), findsOneWidget);
    expect(named('Pal: Two minutes on it, then a break.'), findsOneWidget);
    expect(
      tester.takeAnnouncements().last.message,
      'Pal: Two minutes on it, then a break.',
    );
  });

  for (final (name, size, text) in [
    ('a phone', phone, 1.0),
    ('a small phone at 200 %', small, 2.0),
  ]) {
    screenTest('$name: a cry for help sends nothing; the answer is in sight', (
      tester,
    ) async {
      final app = await _open(tester, PalTool.talk, size: size, text: text);
      for (var i = 0; i < 4; i++) {
        app.services.pal.sendChat('Hello $i', context: const {});
      }
      await app.settle();
      final sent = _toPal(app).length;
      await app.type(find.byType(TextField), 'kill\tmyself');
      await tester.tap(find.byTooltip('Send'));
      await app.settle();
      expect(_toPal(app), hasLength(sent));
      expect(tester.testTextInput.isVisible, isFalse);
      final reply = tester.getRect(find.text(kCrisisReply));
      final page = tester.getRect(app.page);
      expect(reply.top, inInclusiveRange(page.top, page.center.dy));
      expect(tester.takeAnnouncements().last.message, 'Pal: $kCrisisReply');
      await app.tap(find.text('112'));
      expect(app.dialer.dialled, ['112']);
      expect(find.byType(HelpLines), findsOneWidget);
    });
  }

  screenTest('the keyboard is up on a small phone: the field stays in sight', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.talk, size: small, text: 2);
    app.services.day.recordCheckin(NervousState.red, 0.9);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    addTearDown(tester.view.resetViewInsets);
    await app.settle();
    final input = tester.getRect(find.byType(TextField));
    expect(input.top, greaterThanOrEqualTo(0));
    expect(input.bottom, lessThanOrEqualTo(340));
    expect(find.text('Open the calming steps'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  screenTest('the last ten messages; cleared here and on the server', (
    tester,
  ) async {
    final app = await _open(
      tester,
      PalTool.talk,
      arrange: (l) {
        l.prefs = {
          PalController.chatKey: jsonEncode([
            for (var i = 1; i <= 30; i++)
              {
                'id': 'm-$i',
                'role': i.isOdd ? 'user' : 'pal',
                'text': 'Message $i',
                'at': '2026-12-24T09:00:00.000Z',
              },
          ]),
        };
        l.routes['DELETE /api/pal/chat'] = (_) => jsonResponse({'deleted': 30});
      },
    );
    expect(named(RegExp(r'^(You|Pal): Message \d+$')), findsNWidgets(10));
    await app.tap(find.text('Clear the chat'));
    await app.tap(find.text('Keep it'));
    expect(app.services.pal.chat, hasLength(30));
    await app.tap(find.text('Clear the chat'));
    await app.tap(find.text('Clear it'));
    expect(_toPal(app).single.method, 'DELETE');
    expect(app.services.pal.chat, isEmpty);
    expect(find.text('The chat is cleared.'), findsOneWidget);
  });

  screenTest('Brain dump: kept, deleted and back, on to the minimum day', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.dump);
    final day = app.services.day;
    expect(find.text(_gentle['dumpEmpty']!), findsOneWidget);
    await app.type(find.byType(TextField), 'buy more coffee');
    await app.tap(find.byTooltip('Keep it'));
    expect(day.dump.single.text, 'buy more coffee');
    await app.tap(named('Delete “buy more coffee”'));
    expect(day.dump, isEmpty);
    await app.tap(find.text('Undo'));
    await app.tap(find.text('Minimum day'));
    expect(day.tasks.last.title, 'buy more coffee');
    expect(day.dump, isEmpty);

    // A line longer than a task's title: the day gets a copy, cut at a word.
    const long =
        'Ask whether the coincidence window needs recalibrating before '
        'Friday’s run, and send the dead-time plots of the last acquisition '
        'to the others';
    day.addDump(long);
    await app.settle();
    await app.tap(find.text('Minimum day'));
    await app.tap(find.text('Minimum day'));
    final cut = shortTitle(long, kTitleMax);
    expect(day.tasks.where((t) => t.title == cut), hasLength(1));
    expect(day.dump.single.text, long);
    expect(find.textContaining('stays here, too'), findsOneWidget);
  });

  screenTest('Sit with me goes on elsewhere, asks once, and ends with a note', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.sit);
    final pal = app.services.pal;
    await app.type(field('What are you working on?'), 'The notes');
    await app.tap(find.text('10 min'));
    expect(find.text('10 min left'), findsOneWidget);
    await app.go(Place.home);
    expect(named('Pal, sitting with you, 10 minutes left'), findsOneWidget);
    await app.later(const Duration(minutes: 5));
    expect(pal.sit!.checkIn, SitCheck.asked);
    expect(
      tester.takeAnnouncements().map((a) => a.message),
      contains('Pal: ${_gentle['sitCheck']}'),
    );
    await app.go(Place.pal);
    await app.tap(find.text('Not really'));
    await app.tap(find.text('Keep going'));
    expect(pal.sit!.checkIn, SitCheck.no);
    await app.later(const Duration(minutes: 5));
    expect(pal.sit!.endReason, SitEnd.time);
    expect(find.text('10 minutes on The notes'), findsOneWidget);
    await app.type(field('What did you do?'), 'Read two pages');
    await app.tap(find.text('Save note'));
    expect(pal.sit, isNull);
    expect(find.text('Last time: 10 min, Read two pages'), findsOneWidget);
  });

  screenTest('stopped early counts; its task can be ticked off', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.sit);
    final day = app.services.day;
    app.services.pal.startSit(
      minutes: 25,
      label: 'Take meds',
      taskId: day.tasks[1].id,
    );
    await app.settle();
    await app.later(const Duration(minutes: 3));
    await app.tap(find.text('I’m done'));
    expect(find.text('3 minutes. That counts.'), findsOneWidget);
    await app.tap(find.text('Tick off “Take meds”'));
    expect(day.isTaskDone(day.tasks[1]), isTrue);
    await app.tap(find.text('Close'));
    expect(app.services.pal.sit, isNull);
  });

  screenTest('his name, his face and his way of talking are the person’s', (
    tester,
  ) async {
    final app = await _open(tester, PalTool.now);
    await app.tap(named('Change how Pal looks and talks'));
    expect(find.byType(PalTopic), findsOneWidget);
    await app.type(field('Name'), 'Quark');
    await app.tap(find.text('Nerdy'));
    final pal = app.services.appearance.appearance.pal;
    expect((pal.name, pal.talk), ('Quark', 'Nerdy'));
    expect(named('Quark'), findsWidgets, reason: 'in the bar, too');
  });
}
