// The calming steps: with no session and no network, one at a time, and
// people to call always one tap away.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/auth/sign_in_screen.dart';
import 'package:neuropal/calm/calm_screen.dart';
import 'package:neuropal/data/session_store.dart';
import 'package:neuropal/shell/places.dart';

import 'helpers/app.dart';
import 'helpers/fakes.dart';

void main() {
  screenTest('from Sign-in: the four steps, and nothing is sent', (
    tester,
  ) async {
    final server = FakeAccountsServer();
    final app = await App.open(
      tester,
      arrange: (l) => l
        ..server = server.client()
        ..sessions = SessionStore.memory(),
    );
    final before = server.requests.length;
    await app.tap(named('Calm, open the calming steps'));
    expect(find.byType(CalmScreen), findsOneWidget);
    expect(find.text('Temperature'), findsOneWidget);
    expect(find.textContaining('heart condition'), findsOneWidget);
    for (final step in kCalmSteps.skip(1)) {
      await app.tap(find.text('Next'));
      expect(find.text(step.title), findsOneWidget);
      expect(tester.takeAnnouncements().last.message, contains(step.body));
    }
    await app.tap(find.text('Back'));
    expect(find.text('Paced breathing'), findsOneWidget);
    await app.tap(find.text('Next'));
    await app.tap(find.text('I’m OK for now'));
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(server.requests.length, before);
  });

  screenTest('breathing says itself aloud where nothing may move', (
    tester,
  ) async {
    final app = await App.open(tester);
    openCalm(app.context);
    await app.settle();
    await app.tap(find.text('Next'));
    await app.tap(find.text('Next'));
    tester.takeAnnouncements();
    await tester.tap(find.text('Breathe with me'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(
      [for (final a in tester.takeAnnouncements()) a.message],
      ['Breathe in', 'Hold', 'Breathe out', 'Breathe in'],
    );
    await app.tap(find.text('Stop'));
  });

  screenTest('Talk to someone: a tap calls; without a phone it says so', (
    tester,
  ) async {
    final app = await App.open(tester);
    openCalm(app.context);
    await app.settle();
    await app.tap(find.text('Talk to someone'));
    await app.tap(find.text('112'));
    expect(app.dialer.dialled, ['112']);
    app.dialer.canCall = false;
    await app.tap(find.text('02 2327 2327'));
    expect(app.dialer.dialled, ['112', '+390223272327']);
    expect(
      find.text(
        'This device can’t make calls. Dial 02 2327 2327 on another phone.',
      ),
      findsOneWidget,
    );
    await app.tap(find.text('The steps'));
    expect(find.text('Temperature'), findsOneWidget);
  });

  screenTest('the screen stays on while they are open', (tester) async {
    final asked = <Object?>[];
    const channel = MethodChannel('neuropal/phone');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'keepAwake') asked.add((call.arguments as Map)['on']);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final app = await App.open(tester);
    openCalm(app.context);
    await app.settle();
    expect(asked, [true]);
    await app.back();
    expect(asked, [true, false]);
  });
}
