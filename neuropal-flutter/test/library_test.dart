// The library: found, sorted and shown as one likes, there without the
// server, asked for only while somebody looks, and what can be done with a
// document or with several.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/library/document_facts.dart';
import 'package:neuropal/library/library_controller.dart';
import 'package:neuropal/reader/reader_host.dart';
import 'package:neuropal/reader/reader_screen.dart';
import 'package:neuropal/shell/places.dart';
import 'package:provider/provider.dart';

import 'helpers/app.dart';
import 'helpers/fakes.dart';
import 'helpers/library.dart';

Map<String, Object?> _read(double part, String at) => {
  'readingProgress': part,
  'lastReadAt': '${at}T10:00:00.000Z',
  'wordCount': 18000,
};

void _five(FakeLibrary library) => library.rows = [
  row('a', 'Zeta functions', more: _read(0.5, '2026-12-20')),
  row('b', 'Étude on light', type: 'epub', more: _read(0.1, '2026-12-23')),
  row('c', 'Correlations', more: _read(1, '2026-12-01')),
  row('d', 'My notes', type: 'md'),
  row('e', 'An old scan', type: 'djvu', status: 'failed'),
];

/// The titles as they stand, from the top left.
List<String> _titles(WidgetTester tester, List<String> known) {
  final at = {
    for (final t in known)
      if (named(RegExp('^$t,')).evaluate().isNotEmpty)
        t: tester.getTopLeft(named(RegExp('^$t,'))),
  };
  return at.keys.toList()..sort((a, b) {
    final (p, q) = (at[a]!, at[b]!);
    return p.dy == q.dy ? p.dx.compareTo(q.dx) : p.dy.compareTo(q.dy);
  });
}

const _all = [
  'Zeta functions',
  'Étude on light',
  'Correlations',
  'My notes',
  'An old scan',
];

Future<App> _open(
  WidgetTester tester, {
  Size size = const Size(412, 2400),
  void Function(FakeLibrary)? arrange,
}) async {
  final app = await App.open(
    tester,
    size: size,
    arrange: (l) {
      _five(l);
      arrange?.call(l);
    },
  );
  await app.go(Place.library);
  return app;
}

int _asked(App app) =>
    app.library.requests.where((r) => r.url.path == '/api/documents').length;

/// Through the menu of [title].
Future<void> _menu(App app, String title, String what) async {
  await app.tap(named('More: $title'));
  await app.tap(find.text(what));
}

void main() {
  screenTest('found by any word, without its accents; sorted; kept as chosen', (
    tester,
  ) async {
    final app = await _open(tester);
    expect(_titles(tester, _all).first, 'Étude on light', reason: 'last read');
    await app.type(find.byType(TextField), 'etude');
    expect(_titles(tester, _all), ['Étude on light']);
    expect(find.text('Read'), findsNothing, reason: 'only what was looked for');
    await app.type(find.byType(TextField), 'nothing like it');
    await app.tap(find.text('Show everything'));
    expect(_titles(tester, _all), hasLength(5));

    await app.tap(named(RegExp('^Showing ')));
    await app.tap(named('Title'));
    await app.back();
    expect(_titles(tester, _all), [
      'An old scan', 'Correlations', 'Étude on light', 'My notes', //
      'Zeta functions',
    ]);
    await app.tap(named('Show as a list'));
    final again = LibraryController(app.services);
    addTearDown(again.dispose);
    expect((again.order, again.covers), (LibraryOrder.title, false));

    await app.tap(named(RegExp('^Showing ')));
    await app.tap(named('Finished'));
    await app.back();
    expect(_titles(tester, _all), ['Correlations']);
  });

  screenTest(
    'without the server the list is as it was, and opens what is kept',
    (tester) async {
      final app = await _open(tester);
      app.library.online = false;
      // The app is started again.
      await tester.pumpWidget(const SizedBox());
      final services = (await tester.runAsync(app.library.services))!;
      final later = App(tester, app.library, services);
      await later.start();
      await later.go(Place.library);
      expect(_titles(tester, _all), hasLength(5));
      await later.later(const Duration(seconds: 3));
      expect(find.text('Can’t reach your server'), findsOneWidget);
    },
  );

  screenTest('the first time and no server: why, and Try again', (
    tester,
  ) async {
    final app = await _open(tester, arrange: (l) => l.online = false);
    expect(find.text('Try again'), findsWidgets);
    app.library.online = true;
    await app.tap(
      find.widgetWithText(TextButton, 'Try again').evaluate().isEmpty
          ? find.text('Try again').first
          : find.widgetWithText(TextButton, 'Try again'),
    );
    await app.settle();
    expect(_titles(tester, _all), hasLength(5));
  });

  screenTest('nothing yet: what goes in, and the way to add it', (
    tester,
  ) async {
    await _open(tester, arrange: (l) => l.rows = []);
    expect(find.textContaining('PDF'), findsOneWidget);
    expect(named('Add a document'), findsOneWidget);
  });

  screenTest('asked for again only while something is prepared and looked at', (
    tester,
  ) async {
    final app = await _open(
      tester,
      arrange: (l) => l.rows = [
        row('p', 'New paper', status: 'embedding', more: {'progress': 0.4}),
      ],
    );
    expect(find.textContaining('40%'), findsOneWidget);
    var n = _asked(app);
    await tester.pump(LibraryController.pollInterval);
    await app.settle();
    expect(_asked(app), n + 1);
    // Elsewhere: quiet.
    await app.go(Place.home);
    n = _asked(app);
    await tester.pump(const Duration(seconds: 30));
    expect(_asked(app), n);
    // Ready: quiet, too.
    app.library.rows = [row('p', 'New paper')];
    await app.go(Place.library);
    expect(find.text('Not started'), findsOneWidget);
    n = _asked(app);
    await tester.pump(const Duration(seconds: 30));
    expect(_asked(app), n);
  });

  screenTest('Read and Listen on the card go to the place', (tester) async {
    final app = await App.open(
      tester,
      arrange: (l) => l.rows = [
        row(textId, 'Ghost imaging', more: _read(0.3, '2026-12-23')),
      ],
    );
    await app.go(Place.library);
    await app.tap(named('Listen to Ghost imaging'));
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(
      tester
          .element(find.byType(ReaderScreen))
          .read<ReaderHost>()
          .session!
          .isSpeaking,
      isTrue,
    );
  });

  screenTest('the menu: a new title, finished and back, deleted for good', (
    tester,
  ) async {
    final sent = <String>[];
    final app = await _open(
      tester,
      arrange: (l) => l.routes.addAll({
        'PATCH /api/documents/a': (r) {
          sent.add('title ${(jsonDecode(r.body) as Map)['title']}');
          return jsonResponse(row('a', 'Zeta, renamed'));
        },
        'PATCH /api/documents/a/progress': (r) {
          sent.add('progress ${(jsonDecode(r.body) as Map)['progress']}');
          return jsonResponse({'progress': 1});
        },
        'DELETE /api/documents/a': (_) {
          sent.add('delete');
          l.rows = l.rows.skip(1).toList();
          return jsonResponse({'ok': true});
        },
      }),
    );
    await _menu(app, 'Zeta functions', 'Rename');
    await app.type(find.byType(TextField).last, 'Zeta, renamed');
    await app.tap(find.text('Save'));
    expect(named(RegExp('^Zeta, renamed,')), findsOneWidget);
    await _menu(app, 'Zeta, renamed', 'Mark as finished');
    expect(sent, ['title Zeta, renamed', 'progress 1']);
    await _menu(app, 'Zeta, renamed', 'Delete');
    expect(
      find.textContaining('It goes from all your devices'),
      findsOneWidget,
    );
    await app.tap(find.text('Keep'));
    expect(sent, hasLength(2));
    await _menu(app, 'Zeta, renamed', 'Delete');
    await app.tap(find.text('Delete'));
    expect(sent.last, 'delete');
    expect(named(RegExp('^Zeta, renamed,')), findsNothing);
  });

  screenTest('several at once', (tester) async {
    final gone = <String>[];
    final app = await _open(
      tester,
      arrange: (l) => l.routes.addAll({
        for (final id in ['a', 'c'])
          'DELETE /api/documents/$id': (_) {
            gone.add(id);
            l.rows = [
              for (final r in l.rows)
                if (r['_id'] != id) r,
            ];
            return jsonResponse({'ok': true});
          },
      }),
    );
    await app.tap(named('Select several documents'));
    await app.tap(named(RegExp('^Zeta functions,')));
    await app.tap(named(RegExp('^Correlations,')));
    expect(find.text('2 chosen'), findsOneWidget);
    await app.tap(find.text('Delete'));
    await app.tap(find.text('Delete').last);
    expect(gone, unorderedEquals(['a', 'c']));
    expect(_titles(tester, _all), hasLength(3));
  });
}
