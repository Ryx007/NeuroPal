// Another server is another library, another account and another day: what
// the last one showed is gone, and what it still has to hear goes to it.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neuropal/app.dart';
import 'package:neuropal/ask/ask_controller.dart';
import 'package:neuropal/library/library_controller.dart';
import 'package:neuropal/reader/reader_host.dart';
import 'package:neuropal/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fakes.dart';

/// Two servers, each with its own local user and its own document.
http.Client _twoServers(List<String> asked) => MockClient((request) async {
  final host = request.url.host;
  final path = request.url.path;
  asked.add('${request.method} $host$path');
  final id = host == cloudHost ? 'c1' : 'h1';
  if (path == '/healthz') return http.Response('{"status":"ok"}', 200);
  if (path == '/api/auth/config') return jsonResponse({'localMode': true, 'signup': 'closed'});
  if (path == '/api/auth/me') return jsonResponse({'id': 'user-of-$host', 'name': 'Ryx'});
  if (path == '/api/documents') {
    return jsonResponse([
      {'_id': id, 'title': 'Document $id', 'type': 'md', 'status': 'ready'},
    ]);
  }
  if (path == '/api/documents/$id') {
    return jsonResponse({'_id': id, 'title': 'Document $id', 'type': 'md', 'status': 'ready'});
  }
  if (path == '/api/documents/$id/text') {
    return jsonResponse({'text': 'One two three four five six seven eight.'});
  }
  if (path == '/api/documents/$id/progress') {
    return jsonResponse(request.method == 'GET' ? {'positionAt': null} : jsonDecode(request.body));
  }
  return jsonResponse({'error': 'not found: $path'}, 404);
});

void main() {
  testWidgets('the library, the open document and Ask never cross over', (tester) async {
    quietPhone(tester);
    SharedPreferences.setMockInitialValues({});
    final asked = <String>[];
    final services = AppServices(
      prefs: await SharedPreferences.getInstance(),
      engine: FakeSpeechEngine(),
      httpClient: _twoServers(asked),
    );
    await tester.pumpWidget(
      NeuroPalApp(services: services, readingPage: (_, _) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold).first);
    final library = context.read<LibraryController>();
    final reader = context.read<ReaderHost>();
    final ask = context.read<AskController>();
    await library.refresh();
    expect(library.documents.single.id, 'c1');
    reader.open(library.documents.single);
    await tester.pumpAndSettle();
    reader.session!.go(4);
    await tester.pump();
    asked.clear();
    await services.backend.setServer(homeBase);
    await tester.pumpAndSettle();
    expect(reader.session, isNull);
    expect(ask.of('c1').messages, isEmpty);
    await library.refresh();
    expect(library.documents.single.id, 'h1');
    // The place of the document that was open went where it came from.
    expect(asked, contains('PATCH $cloudHost/api/documents/c1/progress'));
    expect(asked.where((a) => a.contains('$homeHost/api/documents/c1')), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
