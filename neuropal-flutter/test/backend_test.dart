// Backend address selection, error envelopes, the session header and the
// document API.

import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neuropal/data/backend.dart';
import 'package:neuropal/data/document_source.dart';
import 'package:neuropal/data/server_address.dart';
import 'package:neuropal/data/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fakes.dart';

Future<Backend> makeBackend(
  http.Client client, {
  Map<String, Object> prefs = const {},
  SessionStore? sessions,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  return Backend(
    prefs: await SharedPreferences.getInstance(),
    client: client,
    sessions: sessions,
  );
}

void main() {
  group('the address', () {
    test('what a person types becomes one base, or a reason', () {
      String? base(String typed) => parseServerAddress(typed).base;
      expect(base(' https://api.example.org/ '), 'https://api.example.org');
      expect(base('api.example.org'), 'https://api.example.org');
      expect(base('https://api.example.org/api/'), 'https://api.example.org');
      expect(base('https://example.org:8443/np'), 'https://example.org:8443/np');
      expect(base('192.168.1.20:4000'), 'http://192.168.1.20:4000');
      expect(base('mac-mini.local:4000'), 'http://mac-mini.local:4000');
      expect(base('box.tail1.ts.net'), 'http://box.tail1.ts.net');
      expect(base('100.64.0.1'), 'http://100.64.0.1');
      for (final typed in [
        '', 'ftp://example.org', 'https://', 'not an address', //
        // never a sign-in across the internet in the clear
        'http://api.example.org', 'http://8.8.8.8', 'http://172.32.0.1',
        'http://100.128.0.1', 'http://example.org:4000',
      ]) {
        expect(base(typed), isNull, reason: typed);
        expect(parseServerAddress(typed).problem, isNotEmpty, reason: typed);
      }
    });

    test('a build knows one server, over https', () {
      expect(kDefaultServer, startsWith('https://'));
    });

    test('a server that doesn’t answer is never swapped for one that does', () async {
      final asked = <String>[];
      final client = MockClient((request) async {
        asked.add(request.url.host);
        if (request.url.host == cloudHost) {
          throw http.ClientException('Connection refused', request.url);
        }
        return http.Response('{"status":"ok"}', 200);
      });
      final backend = await makeBackend(client);
      await backend.probe();
      await expectLater(
        backend.postJson('/api/pal/chat', {'message': 'hello'}),
        throwsA(isA<ApiException>()),
      );
      await pumpEventQueue();
      expect(backend.state, BackendState.offline);
      expect(asked.toSet(), {cloudHost});
      expect(backend.offlineMessage(), 'Can’t reach api.ryx007.work (connection refused).');
    });

    test('a typed address is used, kept, and can be given up', () async {
      final backend = await makeBackend(
        fakeBackend(reachableHosts: {homeHost, cloudHost}),
      );
      expect(await backend.setServer('mac-mini.local:4000/'), isNull);
      expect(backend.server, homeBase);
      expect(backend.isOnline, isTrue);
      final again = Backend(prefs: backend.prefs, client: offlineBackend());
      expect(again.server, homeBase);
      expect(await backend.setServer('ftp://what'), isNotNull);
      expect(backend.server, homeBase);
      expect(await backend.setServer(null), isNull);
      expect(backend.server, cloudBase);
      expect(backend.customServer, isNull);
    });

    test('an address typed while the last one is being asked is asked too', () async {
      final slow = Completer<void>();
      final client = MockClient((request) async {
        if (request.url.host == cloudHost) {
          await slow.future;
          throw http.ClientException('Connection refused', request.url);
        }
        return http.Response('{"status":"ok"}', 200);
      });
      final backend = await makeBackend(client);
      final first = backend.probe();
      final saved = backend.setServer(homeBase);
      await pumpEventQueue();
      slow.complete();
      await Future.wait([first, saved]);
      expect(backend.server, homeBase);
      expect(backend.isOnline, isTrue);
    });

    test('offline: it looks again by itself while the app is in front', () {
      fakeAsync((async) {
        var up = false;
        late Backend backend;
        unawaited(
          makeBackend(
            MockClient((request) async {
              if (!up) throw http.ClientException('Connection refused');
              return http.Response('{"status":"ok"}', 200);
            }),
          ).then((b) => (backend = b).watch(true)),
        );
        async.flushMicrotasks();
        expect(backend.state, BackendState.offline);
        up = true;
        async.elapse(const Duration(seconds: 6));
        expect(backend.state, BackendState.online);
        backend.dispose();
      });
    });

    test('a name that can’t be found gets the right hint', () {
      final lookup = http.ClientException('Failed host lookup: x');
      expect(
        Backend.describeNetworkError(lookup, host: cloudHost),
        'name not found (is the phone online?)',
      );
      expect(
        Backend.describeNetworkError(lookup, host: 'box.tail1.ts.net'),
        'name not found (is Tailscale on?)',
      );
    });
  });

  group('the session header', () {
    test('each server gets its own token, and only its own', () async {
      final requests = <http.Request>[];
      final sessions = SessionStore.memory({
        cloudBase: 'cloud-token',
        homeBase: 'mac-token',
      });
      final backend = await makeBackend(
        fakeBackend(
          reachableHosts: {cloudHost, homeHost},
          requests: requests,
          routes: {'GET /api/documents': (_) => jsonResponse([])},
        ),
        sessions: sessions,
      );
      await backend.getJson('/api/documents');
      await backend.getJson('/api/documents', server: homeBase);

      final sent = {
        for (final r in requests)
          if (r.url.path == '/api/documents')
            r.url.host: r.headers['Authorization'],
      };
      expect(sent, {
        cloudHost: 'Bearer cloud-token',
        homeHost: 'Bearer mac-token',
      });
      // The health probe never carries a token.
      expect(
        requests
            .where((r) => r.url.path == '/healthz')
            .map((r) => r.headers['Authorization']),
        everyElement(isNull),
      );
    });

    test('no saved session → no Authorization header', () async {
      final requests = <http.Request>[];
      final backend = await makeBackend(
        fakeBackend(
          requests: requests,
          routes: {'GET /api/documents': (_) => jsonResponse([])},
        ),
      );
      await backend.getJson('/api/documents');
      expect(
        requests.last.headers.containsKey('Authorization'),
        isFalse,
      );
    });

    test('a 401 from a data route is reported; from /api/auth/ it is not', () async {
      final calls = <(String, String?)>[];
      final backend = await makeBackend(
        fakeBackend(
          reachableHosts: {cloudHost},
          routes: {
            'GET /api/documents': (_) =>
                jsonResponse({'error': 'Invalid or expired token'}, 401),
            'POST /api/auth/login': (_) =>
                jsonResponse({'error': 'invalid email or password'}, 401),
          },
        ),
        sessions: SessionStore.memory({cloudBase: 'old'}),
      );
      backend.onUnauthorized = (server, token) => calls.add((server, token));

      await expectLater(
        backend.postJson('/api/auth/login', {'email': 'a@b', 'password': 'x'}),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
      );
      expect(calls, isEmpty); // a wrong password is the form's business

      await expectLater(
        backend.getJson('/api/documents'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)),
      );
      expect(calls, [(cloudBase, 'old')]);
    });

    test('429 carries how long to wait', () async {
      final backend = await makeBackend(
        fakeBackend(
          routes: {
            'POST /api/auth/login': (_) => jsonResponse({
              'error': 'Too many sign-in attempts',
              'retryAfterSec': 90,
            }, 429),
          },
        ),
      );
      await expectLater(
        backend.postJson('/api/auth/login', {}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.status, 'status', 429)
              .having((e) => e.retryAfterSec, 'retryAfterSec', 90),
        ),
      );
    });
  });

  group('requests', () {
    test('error envelopes become ApiException with the message', () async {
      final backend = await makeBackend(
        fakeBackend(
          routes: {
            'GET /api/documents/x/text': (_) =>
                jsonResponse({'error': 'document not found'}, 404),
          },
        ),
      );
      await expectLater(
        backend.getJson('/api/documents/x/text'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.status, 'status', 404)
              .having((e) => e.message, 'message', 'document not found')
              .having((e) => e.unreachable, 'unreachable', isFalse),
        ),
      );
    });

    test('no answer at all → unreachable ApiException', () async {
      final backend = await makeBackend(offlineBackend());
      await expectLater(
        backend.getJson('/api/documents'),
        throwsA(isA<ApiException>().having((e) => e.unreachable, 'unreachable', isTrue)),
      );
    });
  });

  group('ApiDocumentSource', () {
    test('parses the library, text, progress and answers', () async {
      String? patched;
      final backend = await makeBackend(
        fakeBackend(
          routes: {
            'GET /api/documents': (_) => jsonResponse([
              {
                '_id': 'd1',
                'title': 'Sub-shot-noise imaging',
                'type': 'pdf',
                'status': 'embedding',
                'progress': 0.4,
                'readingProgress': 0.25,
                'pageCount': 12,
              },
            ]),
            'GET /api/documents/d1/text': (_) => jsonResponse({
              'id': 'd1',
              'title': 'Sub-shot-noise imaging',
              'text': 'Intro\n\nBody text.',
              'toc': [
                {'title': 'Intro', 'order': 1, 'startParagraph': 0},
              ],
              'source': 'chunks',
            }),
            'GET /api/documents/d1/progress': (_) =>
                jsonResponse({'progress': 0.5, 'lastWordIndex': 42}),
            'PATCH /api/documents/d1/progress': (r) {
              patched = r.body;
              return jsonResponse({'ok': true});
            },
            'POST /api/documents/d1/query': (_) => jsonResponse({
              'answer': r'**Yes.** It is $x$.',
              'citations': [
                {'chunkId': 'c1', 'page': 3, 'excerpt': 'the passage'},
              ],
              'mode': 'rag',
              'model': 'gemini-2.5-flash',
              'provider': 'gemini',
            }),
          },
        ),
      );
      final source = ApiDocumentSource(backend, cloudBase);

      final docs = await source.listDocuments();
      expect(docs.single.id, 'd1');
      expect(docs.single.isProcessing, isTrue);
      expect(docs.single.ingestProgress, 0.4);
      expect(docs.single.readingProgress, 0.25);

      final text = jsonDecode(utf8.decode(await source.getText('d1'))) as Map;
      expect(text['text'], 'Intro\n\nBody text.');

      final progress = await source.getProgress('d1');
      expect((progress! as Map)['lastWordIndex'], 42);

      await source.saveProgress('d1', {'progress': 0.5, 'lastWordIndex': 99});
      expect(patched, '{"progress":0.5,"lastWordIndex":99}');

      final answer = await source.ask('d1', 'Is it?');
      expect(answer.answer, startsWith('**Yes.**'));
      expect(answer.citations.single.page, 3);
    });
  });
}
