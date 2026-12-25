// What a screen reader finds after a page was covered for a while. Flutter
// went on updating the semantics of covered pages and stopped in the middle
// when something changed in them that was scrolled out of sight (on a phone
// Home ended after its first lines).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/day/day_models.dart';
import 'package:neuropal/home/anchor_editor.dart';
import 'package:neuropal/home/home_screen.dart';
import 'package:neuropal/home/home_sections.dart' show openAnchors;
import 'package:neuropal/library/library_controller.dart';
import 'package:neuropal/shell/places.dart';
import 'package:provider/provider.dart';

import 'helpers/app.dart';
import 'helpers/heard.dart';
import 'helpers/library.dart';

/// Changes that reach Home wherever one is, each in a frame of its own.
Future<void> _aLotHappens(App app) async {
  final library = app.context.read<LibraryController>();
  final day = app.services.day;
  for (var i = 0; i < 4; i++) {
    day.addTask('Task number $i');
    await app.settle();
    day.addAnchor(AnchorInput(title: 'Anchor $i', hour: 12 + i, minute: 0));
    await app.settle();
    day.recordCheckin(NervousState.values[i % 3], 0.3);
    await app.settle();
    app.library.rows = [
      row(textId, 'Ghost imaging, part $i', more: {
        'readingProgress': 0.1 * (i + 1),
        'lastReadAt': '2026-12-2${i + 1}T10:00:00.000Z',
        'wordCount': 9000,
      }),
      row(bookId, 'Un libro', type: 'epub'),
    ];
    await library.refresh(quiet: true);
    await app.settle();
  }
}

void main() {
  for (final (name, size, text) in [
    ('a phone', phone, 1.0),
    ('a small phone', small, 1.0),
    ('a phone at 200 %', phone, 2.0),
    ('a phone lying down', lying, 1.3),
    ('a tablet', tablet, 1.0),
  ]) {
    final covers = <String, void Function(BuildContext home)>{
      'another place': (home) => home.read<Shell>().go(Place.settings),
      'another page': openAnchors,
      'a sheet': showAnchorEditor,
      'the reader': (home) =>
          openReader(home, FakeLibrary().doc(textId)),
      'the calming steps': openCalm,
    };
    for (final MapEntry(key: what, value: cover) in covers.entries) {
      screenTest('$name: Home is whole after $what', (tester) async {
        final semantics = tester.ensureSemantics();
        final app = await App.open(tester, size: size, text: text);
        cover(tester.element(find.byType(HomeScreen)));
        await app.settle();
        await _aLotHappens(app);
        expect(tester.takeException(), isNull);
        await app.back();
        expect(tester.takeException(), isNull);
        expect(obstacles(tester), isEmpty);
        semantics.dispose();
      });
    }
  }
}
