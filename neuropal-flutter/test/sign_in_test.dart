// Signing in, from the first screen to Home and back out, against a server
// with accounts, one without, and none at all. (How the screen looks and
// sounds in every size is in screens_test.dart.)

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/auth/sign_in_screen.dart';
import 'package:neuropal/data/session_store.dart';
import 'package:neuropal/home/home_screen.dart';
import 'package:neuropal/settings/server_editor.dart';
import 'package:neuropal/settings/settings_screen.dart';
import 'package:neuropal/shell/places.dart';
import 'package:neuropal/widgets/np_buttons.dart';

import 'helpers/app.dart';
import 'helpers/fakes.dart';
import 'helpers/heard.dart';

const email = 'ryx@example.com';

FakeAccountsServer accounts({String signup = 'invite'}) => FakeAccountsServer(
  signup: signup,
  routes: {
    'GET /api/documents': (_) => jsonResponse([
      {'_id': 'a', 'title': 'Ghost imaging review', 'type': 'pdf', 'status': 'ready'},
    ]),
  },
);

Future<App> open(
  WidgetTester tester,
  FakeAccountsServer server, {
  SessionStore? sessions,
}) => App.open(
  tester,
  arrange: (l) => l
    ..server = server.client()
    ..sessions = sessions ?? SessionStore.memory(),
);

Finder get signInButton => find.widgetWithText(NpButton, 'Sign in');

void main() {
  screenTest('a server with accounts and no session: only the sign-in', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, accounts());
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.text('Server: $cloudHost'), findsOneWidget);
    final said = heard(tester).map((h) => h.words.split('\n').first).toList();
    expect(said, containsAllInOrder(['Sign in', 'Email', 'Password', 'Sign in']));
    expect(said, isNot(contains('Library')));
    // The words above a field belong to it.
    await tester.tap(find.text('Email'));
    await tester.pump();
    expect(
      tester.widget<TextField>(field('Email')).focusNode!.hasFocus,
      isTrue,
    );
    handle.dispose();
  });

  screenTest('signing in opens Home, and every request carries the session', (tester) async {
    final server = accounts();
    final app = await open(tester, server);
    await app.type(field('Email'), email);
    await app.type(field('Password'), 'correct horse');
    await app.tap(signInButton);
    expect(find.byType(SignInScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(server.authHeaders('/api/documents').last, 'Bearer tok-1');
    expect(app.services.sessions.tokenFor(cloudBase), 'tok-1');
    await app.go(Place.library);
    expect(find.text('Ghost imaging review'), findsWidgets);
  });

  screenTest('a wrong password says so, aloud too', (tester) async {
    final handle = tester.ensureSemantics();
    final app = await open(tester, accounts());
    await app.type(field('Email'), email);
    await app.type(field('Password'), 'nope');
    await app.tap(signInButton);
    final reason = find.text(
      'That email and password don’t match an account on this server.',
    );
    expect(tester.getSemantics(reason), isSemantics(isLiveRegion: true));
    expect(find.byType(SignInScreen), findsOneWidget);
    handle.dispose();
  });

  screenTest('what is missing stands under its field, and nothing is sent', (tester) async {
    final server = accounts();
    final app = await open(tester, server);
    await app.tap(signInButton);
    expect(find.text('Type your email address.'), findsOneWidget);
    expect(find.text('Type your password.'), findsOneWidget);
    expect(
      tester.widget<TextField>(field('Email')).focusNode!.hasFocus,
      isTrue,
    );
    expect(server.requests.where((r) => r.url.path.endsWith('/login')), isEmpty);
    await app.type(field('Email'), 'ryx@');
    expect(find.text('Type your email address.'), findsNothing);
  });

  screenTest('the password can be shown and hidden again', (tester) async {
    final app = await open(tester, accounts());
    bool hidden() => tester.widget<TextField>(field('Password')).obscureText;
    expect(hidden(), isTrue);
    await app.tap(find.byTooltip('Show the password'));
    expect(hidden(), isFalse);
    await app.tap(find.byTooltip('Hide the password'));
    expect(hidden(), isTrue);
  });

  screenTest('a new account with an invite code', (tester) async {
    final server = accounts();
    final app = await open(tester, server);
    await app.tap(find.text('Create an account'));
    await app.type(field('Email'), 'new@example.com');
    await app.type(field('Password'), 'short');
    await app.tap(find.text('Create account'));
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    expect(find.text('Type the invite code you were given.'), findsOneWidget);
    await app.type(field('Password'), 'long enough');
    await app.type(field('Invite code'), 'wrong');
    await app.tap(find.text('Create account'));
    expect(find.text('That invite code is not right.'), findsOneWidget);
    await app.type(field('Invite code'), 'open-sesame');
    await app.tap(find.text('Create account'));
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(server.accounts['new@example.com'], 'long enough');
  });

  screenTest('open to everybody: no code; closed: no new account', (tester) async {
    final app = await open(tester, accounts(signup: 'open'));
    await app.tap(find.text('Create an account'));
    expect(field('Name'), findsOneWidget);
    expect(field('Invite code'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await open(tester, accounts(signup: 'closed'));
    expect(find.text('Create an account'), findsNothing);
    expect(find.text('This server takes no new accounts.'), findsOneWidget);
  });

  screenTest('a session that ends while the app is open: sign in again', (tester) async {
    final server = accounts();
    final app = await open(
      tester,
      server,
      sessions: SessionStore.memory({cloudBase: server.issue(email)}),
    );
    await app.go(Place.library);
    expect(find.text('Ghost imaging review'), findsWidgets);
    server.expireAll();
    await tester.fling(app.page, const Offset(0, 400), 1500);
    await app.settle();
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(
      find.text('Your session ended. Sign in again to carry on.'),
      findsOneWidget,
    );
    expect(find.text('Ghost imaging review'), findsNothing);
    expect(app.services.sessions.tokenFor(cloudBase), isNull);
    // The same person, most likely.
    expect(tester.widget<TextField>(field('Email')).controller!.text, email);
    await app.type(field('Password'), 'correct horse');
    await app.tap(signInButton);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  screenTest('a server without accounts never asks', (tester) async {
    await App.open(tester, arrange: (l) => l.sessions = SessionStore.memory());
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  screenTest('nor does a server that can’t be reached, with a session', (tester) async {
    await App.open(tester, arrange: (l) => l.online = false);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  screenTest('signing out: the sign-in again, and no session left', (tester) async {
    final server = accounts();
    final app = await open(
      tester,
      server,
      sessions: SessionStore.memory({cloudBase: server.issue(email)}),
    );
    openSettings(app.context, SettingsTopic.account);
    await app.settle();
    expect(find.textContaining(email), findsOneWidget);
    await app.tap(find.text('Sign out'));
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(app.services.sessions.tokenFor(cloudBase), isNull);
  });

  screenTest('another server, or none at all', (tester) async {
    final app = await open(tester, accounts());
    await app.tap(named('Change the server'));
    expect(find.byType(ServerEditor), findsOneWidget);
    await app.back();
    expect(find.byType(ServerEditor), findsNothing);
    await app.tap(find.text('Look around without a server'));
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
