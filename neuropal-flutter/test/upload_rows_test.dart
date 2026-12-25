// "Add" in the library: a file on its way with progress and Stop, Try again,
// the document's own card when it has arrived, a file that can't be read,
// and what becomes of an upload when the person signs out.

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/auth/sign_in_screen.dart';
import 'package:neuropal/library/library_controller.dart';
import 'package:neuropal/shell/places.dart';
import 'package:provider/provider.dart';

import 'helpers/app.dart';
import 'helpers/fakes.dart';
import 'helpers/library.dart';

const _mb = 1024 * 1024;

Future<(App, FakeUploadServer)> _open(
  WidgetTester tester, {
  Map<String, Handler> routes = const {},
  Map<String, Object> prefs = const {},
}) async {
  late FakeUploadServer server;
  final app = await App.open(
    tester,
    arrange: (l) {
      l
        ..rows = []
        ..prefs = prefs
        ..routes.addAll(routes);
      server = FakeUploadServer(routes: l.routes);
      l.server = server.client();
    },
  );
  await app.go(Place.library);
  return (app, server);
}

/// The fake server reads the file in small steps.
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(done(), isTrue);
}

void main() {
  screenTest('on its way, stopped, tried again, and there', (tester) async {
    final handle = tester.ensureSemantics();
    final (app, server) = await _open(tester);
    app.picker.next = fakePicked('Quantum optics notes.pdf', _mb);
    server.pauseAfter = 300 * 1024;
    await tester.tap(named('Add a document').first);
    await _until(tester, () => server.paused.isCompleted);
    await tester.pump();
    final bar = tester.getSemantics(named('Uploading Quantum optics notes.pdf'));
    expect(int.parse(bar.value.replaceAll('%', '')), inInclusiveRange(15, 40));

    await tester.tap(named('Stop Quantum optics notes.pdf'));
    await _until(
      tester,
      () => find.text('Stopped. Nothing was added.').evaluate().isNotEmpty,
    );
    expect(server.aborts, 1);

    server.pauseAfter = null;
    app.library.rows = [
      row('up1', 'Quantum optics notes', status: 'pending'),
    ];
    await tester.tap(named('Try again: Quantum optics notes.pdf'));
    await _until(tester, () => server.uploads.length == 2);
    await app.settle();
    expect(find.text('Quantum optics notes.pdf'), findsNothing);
    expect(named(RegExp('^Quantum optics notes,')), findsOneWidget);
    handle.dispose();
  });

  screenTest('a file it can’t read is one sentence, and nothing is sent', (tester) async {
    final (app, server) = await _open(tester);
    app.picker.next = fakePicked('holiday.jpg', 2048);
    await app.tap(named('Add a document').first);
    expect(
      find.textContaining('NeuroPal can’t read .jpg files yet.'),
      findsOneWidget,
    );
    expect(server.uploads, isEmpty);
    await app.tap(named('Forget holiday.jpg'));
    expect(find.text('holiday.jpg'), findsNothing);
  });

  screenTest('signing out stops it, and forgets its name', (tester) async {
    final (app, server) = await _open(
      tester,
      routes: {
        'GET /api/auth/config': (_) =>
            jsonResponse({'localMode': false, 'signup': 'invite'}),
        'GET /api/auth/me': (_) =>
            jsonResponse({'id': 'u1', 'email': 'ryx@example.com'}),
      },
    );
    app.picker.next = fakePicked('private.txt', _mb);
    server.pauseAfter = 200 * 1024;
    await tester.tap(named('Add a document').first);
    await _until(tester, () => server.paused.isCompleted);
    expect(server.uploads.single.headers['Authorization'], 'Bearer tok');
    await app.services.auth.signOut();
    await app.settle();
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(server.aborts, 1);
    final uploads = app.context.read<LibraryController>().uploads;
    expect(uploads.busy, isFalse);
    expect(uploads.items, isEmpty);
    expect(uploads.status, isNull);
  });
}
