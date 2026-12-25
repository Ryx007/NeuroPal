// The ways around the app: the bar and what it becomes in a wide window, what
// Back does, what stays when one goes elsewhere and comes back, the messages
// at the bottom.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/calm/calm_screen.dart';
import 'package:neuropal/home/anchors_page.dart';
import 'package:neuropal/home/home_screen.dart';
import 'package:neuropal/library/library_screen.dart';
import 'package:neuropal/pal/pal_screen.dart';
import 'package:neuropal/reader/reader_host.dart';
import 'package:neuropal/reader/reader_screen.dart';
import 'package:neuropal/settings/settings_screen.dart';
import 'package:neuropal/shell/places.dart';
import 'package:neuropal/shell/toasts.dart';
import 'package:provider/provider.dart';

import 'helpers/app.dart';
import 'helpers/heard.dart';
import 'helpers/library.dart';

const _calm = 'Calm: open the calming steps';

void main() {
  for (final (name, size) in [
    ('a phone', phone),
    ('a phone lying down', lying),
    ('a tablet', tablet),
    ('a wide window', wide),
  ]) {
    screenTest('$name: every place is one tap away, and has its name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final app = await App.open(tester, size: size);
      final names = [
        for (final stop in heard(tester)) stop.words.split('\n').first,
      ];
      for (final n in ['Home', 'Library', 'Pal', 'Settings', _calm]) {
        expect(names, contains(n));
      }
      for (final (n, screen) in [
        ('Library', LibraryScreen),
        ('Pal', PalScreen),
        ('Settings', SettingsScreen),
        ('Home', HomeScreen),
      ]) {
        await app.tap(named(n).last);
        expect(find.byType(screen), findsOneWidget);
      }
      await app.tap(named(_calm));
      expect(find.byType(CalmScreen), findsOneWidget);
      semantics.dispose();
    });
  }

  screenTest('Back: out of the page, then Home, then out of the app', (
    tester,
  ) async {
    final app = await App.open(tester);
    await app.tap(find.text('All anchors'));
    expect(find.byType(AnchorsPage), findsOneWidget);
    await app.back();
    expect(find.byType(AnchorsPage), findsNothing);

    await app.go(Place.settings);
    openSettings(app.context, SettingsTopic.account);
    await app.settle();
    await app.back();
    expect(app.shell.place, Place.settings);
    expect(find.text('Reading voice'), findsOneWidget);
    await app.back();
    expect(app.shell.place, Place.home);
    // Nothing is left to go back to: Android takes over.
    final scope = find.byWidgetPredicate((w) => w is PopScope).first;
    expect(tester.widget<PopScope>(scope).canPop, isTrue);
  });

  screenTest('a place is as it was left; its own item leads to its top', (
    tester,
  ) async {
    final app = await App.open(tester);
    openAnchors(app);
    await app.settle();
    await app.go(Place.library);
    expect(find.byType(AnchorsPage), findsNothing);
    await app.go(Place.home);
    expect(find.byType(AnchorsPage), findsOneWidget);
    await app.tap(named('Home').last);
    expect(find.byType(AnchorsPage), findsNothing);
  });

  screenTest('what just happened can be taken back for six seconds', (
    tester,
  ) async {
    final app = await App.open(tester);
    final toasts = app.context.read<Toasts>();
    var back = 0;
    toasts.show('Deleted.', undo: () => back++);
    await tester.pump();
    expect(
      tester.takeAnnouncements().last.message,
      'Deleted. Undo is available.',
    );
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect((back, find.text('Deleted.').evaluate().length), (1, 0));

    toasts.show('Saved.');
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Saved.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Saved.'), findsNothing);
  });

  screenTest('the voice goes on elsewhere; Calm makes it wait', (tester) async {
    final app = await App.open(tester);
    openReader(app.context, app.library.doc(textId), listen: true);
    await app.settle();
    app.library.engine.reach(3);
    final host = app.context.read<ReaderHost>();
    expect(host.session!.isSpeaking, isTrue);
    await app.back();
    await app.back();
    expect(find.byType(ReaderScreen), findsNothing);
    expect(named(RegExp('^Back to “Ghost imaging”')), findsOneWidget);
    await app.tap(named(_calm));
    expect(host.session!.isSpeaking, isFalse);
    await app.back();
    await app.tap(named(RegExp('^Back to “Ghost imaging”')));
    expect(find.byType(ReaderScreen), findsOneWidget);
  });

  screenTest('without the server it says so once, and goes on', (tester) async {
    final app = await App.open(tester);
    app.library.online = false;
    await tester.runAsync(app.services.backend.retry);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Can’t reach your server'), findsNothing);
    await app.later(const Duration(seconds: 3));
    expect(find.text('Can’t reach your server'), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
    app.library.online = true;
    await tester.runAsync(app.services.backend.retry);
    await app.settle();
    expect(find.text('Can’t reach your server'), findsNothing);
  });
}

void openAnchors(App app) =>
    app.shell.open(Place.home, (_) => const AnchorsPage());
