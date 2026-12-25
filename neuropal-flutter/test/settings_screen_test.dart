// Settings: what is set stands at the right, looks apply at once and can be
// taken back, and the account goes with everything in it.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/auth/sign_in_screen.dart';
import 'package:neuropal/data/session_store.dart';
import 'package:neuropal/settings/settings_screen.dart';
import 'package:neuropal/shell/places.dart';
import 'package:neuropal/theme/appearance.dart';
import 'package:neuropal/widgets/np_controls.dart';

import 'helpers/app.dart';
import 'helpers/fakes.dart';
import 'helpers/library.dart';

/// The app with one of the topics open, as on a phone.
Future<App> _open(
  WidgetTester tester,
  SettingsTopic topic, {
  void Function(FakeLibrary)? arrange,
}) async {
  final app = await App.open(
    tester,
    size: const Size(412, 2600),
    arrange: arrange,
  );
  openSettings(app.context, topic);
  await app.settle();
  return app;
}

void main() {
  screenTest('a phone: each topic says what is set, and opens its page', (tester) async {
    final app = await App.open(tester);
    await app.go(Place.settings);
    final rows = {
      for (final row in tester.widgetList<NpRow>(find.byType(NpRow)))
        row.title: row.value,
    };
    expect(rows, {
      'Look': 'Classic, Dark',
      'Your Pal': 'Pal',
      'Reading voice': '180 words/min',
      'Sync your day': 'On',
      'Account': 'No account',
      'Advanced': cloudHost,
    });
    await app.tap(find.text('Reading voice'));
    expect(find.text('Look'), findsNothing);
    await app.back();
    expect(find.text('Look'), findsOneWidget);
  });

  screenTest('where there is room the topic stands beside the list', (tester) async {
    final app = await App.open(tester, size: wide);
    await app.go(Place.settings);
    expect(find.text('Start from'), findsNothing); // Classic has "Light"
    expect(find.text('Light'), findsWidgets);
    await app.tap(find.text('Advanced'));
    expect(find.text('Keep what I read'), findsOneWidget);
    expect(find.text('Look'), findsOneWidget);
  });

  screenTest('a look is there at once, is kept, and can be taken back', (tester) async {
    final app = await _open(tester, SettingsTopic.look);
    Appearance look() => app.services.appearance.appearance;
    Map<String, Object?> set() => look().toJson()..remove('updatedAt');
    final before = set();
    await app.tap(find.text('Signal'));
    expect(look().isSignal, isTrue);
    await app.tap(find.text('Warm').last);
    expect(look().signal.base, 'Warm');
    await app.tap(find.text('Heavy'));
    expect(look().signal.brutality, 3);
    final kept = jsonDecode(
      app.services.prefs.getString('np.appearance')!,
    ) as Map;
    expect((kept['signal'] as Map)['brutality'], 3);
    for (var i = 0; i < 3; i++) {
      await app.tap(find.text('Undo the last change'));
    }
    expect(set(), before);
    expect(find.text('Undo the last change'), findsNothing);
  });

  screenTest('high contrast keeps its own colours', (tester) async {
    final app = await _open(tester, SettingsTopic.look);
    expect(find.text('Colour'), findsOneWidget);
    await app.tap(find.text('High contrast'));
    expect(find.text('Colour'), findsNothing);
  });

  screenTest('Pal: a name and a way of talking', (tester) async {
    final app = await _open(tester, SettingsTopic.pal);
    await app.type(field('Name'), 'Momo');
    await app.tap(find.text('Direct'));
    final pal = app.services.appearance.appearance.pal;
    expect((pal.name, pal.talk), ('Momo', 'Direct'));
  });

  screenTest('what is kept on the phone can be removed', (tester) async {
    final app = await App.open(tester, size: const Size(412, 2600));
    openReader(app.context, app.library.doc(textId));
    await app.settle();
    // The copy is made a moment after the page is up.
    await app.later(const Duration(seconds: 2));
    await app.back();
    openSettings(app.context, SettingsTopic.advanced);
    await app.settle();
    expect(find.textContaining(RegExp('^1 document, ')), findsOneWidget);
    await app.tap(find.text('Remove them from this phone'));
    expect(find.text('Remove them from this phone'), findsNothing);
    expect(find.textContaining(RegExp('^1 document, ')), findsNothing);
  });

  screenTest('the account goes with everything in it', (tester) async {
    final server = FakeAccountsServer(
      routes: {
        'POST /api/auth/delete-account': (r) =>
            (jsonDecode(r.body) as Map)['password'] == 'correct horse'
            ? jsonResponse({'deleted': true})
            : jsonResponse({'error': 'wrong password'}, 403),
      },
    );
    final app = await _open(
      tester,
      SettingsTopic.account,
      arrange: (l) => l
        ..server = server.client()
        ..sessions = SessionStore.memory({
          cloudBase: server.issue('ryx@example.com'),
        }),
    );
    await app.tap(find.text('Delete account'));
    await app.tap(find.text('Delete my account'));
    expect(find.text('Type your password first.'), findsOneWidget);
    await app.type(field('Your password'), 'nope');
    await app.tap(find.text('Delete my account'));
    expect(find.text('That isn’t your password.'), findsOneWidget);
    await app.type(field('Your password'), 'correct horse');
    await app.tap(find.text('Delete my account'));
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(app.library.vault.files, isEmpty);
    expect(app.services.sessions.tokenFor(cloudBase), isNull);
  });
}
