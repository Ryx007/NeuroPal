// A walk through every screen of the app, with a day and a library that look
// like somebody's. The pictures (tool/screenshots_test.dart) and the check of
// what a screen reader finds (screens_test.dart) take the same way.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/calm/calm_screen.dart';
import 'package:neuropal/data/session_store.dart';
import 'package:neuropal/day/day_models.dart';
import 'package:neuropal/day/day_store.dart';
import 'package:neuropal/home/home_sections.dart';
import 'package:neuropal/pal/crisis.dart';
import 'package:neuropal/pal/pal_logic.dart';
import 'package:neuropal/reader/reader_host.dart';
import 'package:neuropal/reader/reading_page.dart';
import 'package:neuropal/settings/settings_screen.dart';
import 'package:neuropal/shell/app_shell.dart' show kRailFrom;
import 'package:neuropal/shell/places.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'fakes.dart';
import 'library.dart';

const _prose =
    'Ghost imaging takes a picture with light that never touched the object. '
    'It reads the intensity fluctuations of two beams that were born together, '
    'and finds the image in how they agree. One beam meets the object and '
    'falls on a detector that sees no detail at all; the other meets nothing '
    'and is recorded point by point. Neither record holds a picture. Their '
    'correlation does. ';

void _fill(FakeLibrary library) {
  final now = library.now;
  String days(int n) =>
      now.subtract(Duration(days: n)).toUtc().toIso8601String();
  Map<String, Object?> read(double part, int ago) => {
    'readingProgress': part,
    'lastReadAt': days(ago),
    'wordCount': 21000,
  };
  library
    ..now = DateTime(2026, 12, 25, 9, 40)
    ..rows = [
      row(
        textId,
        'Ghost imaging: from quantum to classical to computational',
        more: read(0.42, 0),
      ),
      row(
        bookId,
        'The quantum theory of light',
        type: 'epub',
        more: read(0.08, 2),
      ),
      row(
        'c',
        'Correlation plenoptic imaging with entangled photons',
        more: read(1, 9),
      ),
      row(
        'd',
        'Notes for the oral exam',
        type: 'docx',
        more: {'wordCount': 4200},
      ),
      row(
        'e',
        'Two-photon imaging and quantum holography',
        status: 'embedding',
        more: {'progress': 0.45},
      ),
      row('f', 'Sub-Rayleigh resolution', more: {'wordCount': 9000}),
      row(
        'g',
        'Scan of an old thesis',
        status: 'failed',
        type: 'djvu',
        more: {'ingestError': 'no text'},
      ),
      row('h', 'Handbook of single-photon detectors', more: read(0.71, 4)),
    ];
  library.routes['GET /api/documents/$textId/text'] = (_) => jsonResponse({
    ...textAnswer,
    'text': [for (var i = 0; i < 9; i++) _prose * 3].join('\n\n'),
    'toc': [
      for (final (i, t) in const [
        'Introduction', 'Two beams, one source', 'Correlation functions', //
        'What the bucket detector sees', 'Refocusing after the fact',
        'Noise and visibility', 'Results', 'Discussion', 'Appendix A',
      ].indexed)
        {'title': t, 'startParagraph': i},
    ],
    'pageMap': [
      for (var i = 0; i < 9; i++) {'page': i + 1, 'startParagraph': i},
    ],
    'pageCount': 9,
  });
  library.places[textId] = {
    'progress': 0.42,
    'lastWordIndex': 800,
    'positionAt': days(0),
    'lastOpenedAt': days(0),
  };
  library.routes['POST /api/pal/chat'] = (_) => jsonResponse({
    'reply':
        'Then let’s make it smaller. Open the file and read only the last '
        'sentence you wrote. That counts as starting.',
    'crisis': false,
  });
}

void _aDay(DayStore day) {
  day
    ..addAnchor(
      const AnchorInput(
        title: 'Morning meds',
        subtitle: 'With water',
        hour: 8,
        minute: 15,
        category: AnchorCategory.medication,
      ),
    )
    ..addAnchor(
      const AnchorInput(
        title: 'Coffee, then email',
        hour: 10,
        minute: 15,
        flexMinutes: 15,
      ),
    )
    ..addAnchor(const AnchorInput(title: 'Lunch', hour: 13, minute: 0))
    ..toggleTask(day.tasks.first.id)
    ..addTask('Email the lab about the detector array')
    ..addDump('Ask about the dead time of the new detector')
    ..addDump('Is the pump laser stable enough for a night run?');
}

/// The app with that day and that library.
Future<App> openFull(
  WidgetTester tester, {
  required String look,
  required Size size,
  double text = 1,
  ReadingPageBuilder? page,
}) => App.open(
  tester,
  look: look,
  size: size,
  text: text,
  arrange: _fill,
  before: (s) => _aDay(s.day),
  page: page,
);

/// Goes everywhere and calls [at] on each screen.
Future<void> tour(App app, Future<void> Function(String screen) at) async {
  final tester = app.tester;
  final day = app.services.day;
  final beside =
      tester.view.physicalSize.width / tester.view.devicePixelRatio >=
      kRailFrom;
  Future<void> look(String screen) async {
    await app.settle();
    await at(screen);
  }

  await look('home');
  day.recordCheckin(NervousState.yellow, 0.5);
  await tester.drag(app.page, const Offset(0, -900));
  await look('home-below');
  day.recordCheckin(NervousState.red, 0.9);
  await look('home-overwhelmed');
  day.recordCheckin(NervousState.green, 0.2);
  openAnchors(app.context);
  await look('anchors');
  await app.tap(named('Edit Lunch'));
  await look('anchor-editor');
  await app.back();
  await app.back();

  await app.go(Place.library);
  await look('library');
  final document = named(RegExp('^The quantum theory of light,'));
  await app.reach(document);
  await look('library-below');
  await tester.longPress(document);
  await look('document-menu');
  await app.back();

  for (final tool in PalTool.values) {
    app.shell.goPal(tool);
    await app.settle();
    if (tool == PalTool.sit) {
      await look('pal-sit-choose');
      app.services.pal.startSit(minutes: 25, label: 'The introduction');
    }
    if (tool == PalTool.talk) {
      app.services.pal.forgetSession();
      await app.type(find.byType(TextField), 'I can’t start my thesis');
      await app.tap(find.byTooltip('Send'));
    }
    await look('pal-${tool.name}');
  }
  await app.type(find.byType(TextField), 'I want to die');
  await app.tap(find.byTooltip('Send'));
  expect(find.text(kCrisisReply), findsOneWidget);
  await look('pal-careful');

  await app.go(Place.settings);
  await look('settings');
  for (final topic in SettingsTopic.values) {
    if (beside) {
      await app.tap(find.text(topic.title).first);
    } else {
      openSettings(app.context, topic);
    }
    await look('settings-${topic.name}');
    if (!beside) await app.back();
  }

  openCalm(app.context);
  await look('calm');
  for (var i = 0; i < kCalmSteps.length - 2; i++) {
    await app.tap(find.text('Next'));
  }
  await app.tap(find.text('Breathe with me'));
  await look('calm-breathing');
  await app.tap(find.text('Talk to someone'));
  await look('calm-people');
  await app.back();

  openReader(app.context, app.library.doc(textId));
  await look('reader');
  final session = app.context.read<ReaderHost>().session!;
  session.setSkim(true);
  await look('reader-skim');
  for (final panel in const ['contents', 'display', 'ask']) {
    session.onOpen!(panel);
    await look('reader-$panel');
    await app.back();
  }
  session.listen();
  await app.settle();
  app.library.engine.reach(6);
  await look('reader-listening');
  await app.back();
  await app.back();
  await app.go(Place.home);
  await look('home-while-listening');
}

/// The same app on a server that wants a sign-in.
Future<void> tourSignIn(
  WidgetTester tester,
  Future<void> Function(String screen) at, {
  required String look,
  required Size size,
  double text = 1,
}) async {
  final app = await App.open(
    tester,
    look: look,
    size: size,
    text: text,
    arrange: (l) => l
      ..server = FakeAccountsServer().client()
      ..sessions = SessionStore.memory(),
  );
  await at('sign-in');
  await app.tap(find.text('Sign in').last);
  await at('sign-in-problems');
  await app.tap(find.text('Create an account'));
  await at('create-account');
}
