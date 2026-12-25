// Every screen, in both skins, for a finger, a screen reader and large text:
//   * everything that can be read can be heard, one thing at a stop;
//   * every control has a name and is at least 48 × 48;
//   * words stand out from what is behind them;
//   * at 200 % on a small phone nothing is cut off and nothing overflows.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/app.dart';
import 'helpers/heard.dart';
import 'helpers/tour.dart';

/// The breathing guide says its words aloud, one by one, by itself; “Aa” is
/// the picture on “Display options”.
const _onlySeen = ['breathe in', '1', 'aa'];

void main() {
  for (final (name, look, size) in [
    ('Signal on a phone', signalLook, phone),
    ('Classic light on a tablet', lightLook, tablet),
  ]) {
    Future<void> check(WidgetTester tester, String screen) async {
      expect(obstacles(tester, silent: _onlySeen), isEmpty, reason: screen);
      await expectLater(
        tester,
        meetsGuideline(textContrastGuideline),
        reason: screen,
      );
    }

    screenTest('$name: heard, named and large enough to hit', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await openFull(tester, look: look, size: size);
      await tour(app, (screen) => check(tester, screen));
      semantics.dispose();
    });

    screenTest('$name: signing in', (tester) async {
      final semantics = tester.ensureSemantics();
      await tourSignIn(
        tester,
        (screen) => check(tester, screen),
        look: look,
        size: size,
      );
      semantics.dispose();
    });
  }

  for (final (name, look) in [('Signal', signalLook), ('Classic', lightLook)]) {
    for (final (what, size) in [
      ('a small phone', const Size(360, 640)),
      ('a phone lying down', lying),
    ]) {
      screenTest('$name at 200 % on $what', (tester) async {
        Future<void> check(String screen) async =>
            expect(tester.takeException(), isNull, reason: screen);
        final app = await openFull(tester, look: look, size: size, text: 2);
        await tour(app, check);
        await tester.pumpWidget(const SizedBox());
        await tourSignIn(tester, check, look: look, size: size, text: 2);
      });
    }
  }
}
