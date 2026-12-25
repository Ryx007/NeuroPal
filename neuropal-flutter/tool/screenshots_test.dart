// Draws every screen to PNG files with the app's own fonts: in both skins,
// light and dark, on a phone, a tablet and a phone lying down, and with
// large text.
//
//   flutter test tool/screenshots_test.dart
//   → build/screenshots/*.png        (build/ is git-ignored)
//
// It lives in tool/, so the normal test run never writes them.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers/app.dart';
import '../test/helpers/painted_page.dart';
import '../test/helpers/tour.dart';

const classicDark =
    '{"v":1,"skin":"classic","classic":{"theme":"dark","accent":"ruby"}}';
const concrete =
    '{"v":1,"skin":"signal","signal":{"acc":"#E5261F","base":"Concrete","motion":"Calm","field":"Grid","brutality":3,"corners":"Sharp","texture":"None","type":"Condensed"}}';

const _looks = [
  ('signal-phone', signalLook, phone, 1.0),
  ('light-phone', lightLook, phone, 1.0),
  ('dark-lying', classicDark, lying, 1.0),
  ('concrete-tablet', concrete, tablet, 1.0),
  ('dark-wide', signalLook, wide, 1.0),
  ('big-phone', classicDark, Size(360, 740), 2.0),
];

Future<void> _loadFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

void main() {
  autoUpdateGoldenFiles = true;
  setUpAll(_loadFonts);

  for (final (name, look, size, text) in _looks) {
    var n = 0;
    Future<void> picture(WidgetTester tester, String screen) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../build/screenshots/$name-${'${n++}'.padLeft(2, '0')}-$screen.png',
      ),
    );

    screenTest(name, (tester) async {
      final app = await openFull(
        tester,
        look: look,
        size: size,
        text: text,
        page: (session, _) => PaintedPage(session: session),
      );
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = size * 2;
      await tour(app, (screen) => picture(tester, screen));
    });

    screenTest('$name, signing in', (tester) async {
      n = 80;
      await tourSignIn(
        tester,
        (screen) => picture(tester, screen),
        look: look,
        size: size,
        text: text,
      );
    });
  }
}
