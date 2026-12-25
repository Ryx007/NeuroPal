// A small library on a fake server: a text of three chapters and a book of
// four sections (one of them without a word), with their places, marks and
// recaps, as the real one answers.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:neuropal/data/file_vault.dart';
import 'package:neuropal/data/models.dart';
import 'package:neuropal/data/session_store.dart';
import 'package:neuropal/reader/reader_session.dart';
import 'package:neuropal/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';
import 'reading.dart';

/// [n] sentences of ten words, each word different: "Alpha0 alpha1 … alpha9.
/// Alpha10 …".
String sentences(int n, String word) => [
  for (var i = 0; i < n; i++)
    '${word[0].toUpperCase()}${word.substring(1)}${i * 10} '
        '${[for (var k = 1; k < 10; k++) '$word${i * 10 + k}'].join(' ')}.',
].join(' ');

const textId = 'text1';
const bookId = 'book1';

/// 600 words: three chapters of one 200-word paragraph, on pages 1–3. (The
/// reading page gets a text this short as one piece.)
final Map<String, Object?> textAnswer = {
  'title': 'Ghost imaging',
  'text': ['alpha', 'beta', 'gamma'].map((w) => sentences(20, w)).join('\n\n'),
  'toc': [
    {'title': 'Introduction', 'startParagraph': 0},
    {'title': 'Correlations', 'startParagraph': 1},
    {'title': 'Results', 'startParagraph': 2},
  ],
  'pageMap': [
    {'page': 1, 'startParagraph': 0},
    {'page': 2, 'startParagraph': 1},
    {'page': 3, 'startParagraph': 2},
  ],
  'pageCount': 3,
};

String _section(String body) =>
    '<html xmlns="http://www.w3.org/1999/xhtml"><body>$body</body></html>';

/// Section 1 is only a picture; section 2 has a note number that counts and
/// isn't spoken.
final List<String> bookSections = [
  _section('<p>${sentences(8, 'one')}</p>'),
  _section('<p><img src="plate.png" alt="A plate"/></p>'),
  _section(
    '<p>Two begins<sup><a href="#n1">7</a></sup> here. ${sentences(8, 'two')}</p>',
  ),
  _section('<p>${sentences(8, 'three')}</p>'),
];

final Map<String, Object?> bookManifest = {
  'spine': [
    {'href': 'c0.xhtml', 'title': 'One', 'words': 80},
    {'href': 'c1.xhtml', 'title': null, 'words': 1},
    {'href': 'c2.xhtml', 'title': 'Two', 'words': 84},
    {'href': 'c3.xhtml', 'title': 'Three', 'words': 80},
  ],
  'totalWords': 245,
  'toc': [
    {'title': 'One', 'href': 'c0.xhtml', 'chapter': 0, 'word': 0},
    {'title': 'Two', 'href': 'c2.xhtml', 'chapter': 2, 'word': 0},
    {'title': 'Three', 'href': 'c3.xhtml', 'chapter': 3, 'word': 0},
  ],
  'pageList': <Object?>[],
  'meta': {
    'authors': ['Ada Example'],
    'language': 'it',
  },
};

Map<String, Object?> row(
  String id,
  String title, {
  String type = 'pdf',
  String status = 'ready',
  Map<String, Object?> more = const {},
}) => {
  '_id': id,
  'title': title,
  'type': type,
  'status': status,
  'ingestFinishedAt': '2026-12-01T10:00:00.000Z',
  'createdAt': '2026-12-01T09:00:00.000Z',
  'meta': {
    'authors': ['M. Example'],
  },
  ...more,
};

/// The server: what it knows, and what it was told.
class FakeLibrary {
  FakeLibrary() {
    routes.addAll({
      'GET /api/documents': (_) => jsonResponse(rows),
      'GET /api/documents/$textId': (_) => jsonResponse(rows.first),
      'GET /api/documents/$bookId': (_) => jsonResponse(rows[1]),
      'GET /api/documents/$textId/text': (_) => jsonResponse(textAnswer),
      'GET /api/documents/$bookId/epub-manifest': (_) =>
          jsonResponse(bookManifest),
      'GET /api/documents/$bookId/ticket': (_) =>
          jsonResponse({'ticket': null}),
      for (var i = 0; i < bookSections.length; i++)
        'GET /api/documents/$bookId/epub/c$i.xhtml': (_) => http.Response(
          bookSections[i],
          200,
          headers: {'content-type': 'application/xhtml+xml; charset=utf-8'},
        ),
    });
    for (final id in [textId, bookId]) {
      routes.addAll({
        'GET /api/documents/$id/progress': (_) =>
            jsonResponse(places[id] ?? {'progress': 0}),
        'PATCH /api/documents/$id/progress': (r) {
          final body = (jsonDecode(r.body) as Map).cast<String, Object?>();
          sent.add(body);
          // An older place never replaces a newer one.
          final known = '${places[id]?['positionAt'] ?? ''}';
          if (known.compareTo('${body['at']}') <= 0) {
            places[id] = {...body, 'positionAt': body['at']};
          }
          return jsonResponse(places[id]);
        },
        'POST /api/documents/$id/annotations/sync': (r) {
          final items = (jsonDecode(r.body) as Map)['items'] as List;
          marks.addAll(items.cast<Map<String, Object?>>());
          return jsonResponse({
            'items': {for (final m in marks) m['id']: m}.values.toList(),
            'now': '2026-12-24T10:00:00.000Z',
          });
        },
      });
    }
  }

  List<Map<String, Object?>> rows = [
    row(textId, 'Ghost imaging', more: {'pageCount': 3, 'wordCount': 600}),
    row(bookId, 'Un libro', type: 'epub', more: {'wordCount': 245}),
  ];
  final Map<String, Handler> routes = {};

  /// The answer to `GET …/progress`.
  final Map<String, Map<String, Object?>> places = {};

  /// Every place that was sent.
  final List<Map<String, Object?>> sent = [];

  /// Every bookmark and highlight that was sent.
  final List<Map<String, Object?>> marks = [];

  /// Without a connection when false.
  bool online = true;
  DateTime now = DateTime.utc(2026, 12, 24, 10);
  final FakeSpeechEngine engine = FakeSpeechEngine();
  final MemoryVault vault = MemoryVault();

  /// Every request that reached the server.
  final List<http.Request> requests = [];

  /// Another server than this one (one with accounts, one that takes files).
  http.Client? server;
  SessionStore sessions = signedIn();

  /// What the phone remembers when the app starts the first time.
  Map<String, Object> prefs = const {};

  http.Client get client =>
      _Switch(this, server ?? fakeBackend(routes: routes, requests: requests));

  bool _known = false;

  /// The app on this phone; asked for again, after a restart.
  Future<AppServices> services() async {
    if (!_known) SharedPreferences.setMockInitialValues(prefs);
    _known = true;
    final services = AppServices(
      prefs: await SharedPreferences.getInstance(),
      engine: engine,
      sessions: sessions,
      files: vault,
      httpClient: client,
      clock: () => now,
    );
    await services.auth.check();
    return services;
  }

  DocumentSummary doc(String id) =>
      DocumentSummary.fromJson(rows.firstWhere((r) => r['_id'] == id).cast());
}

class _Switch extends http.BaseClient {
  _Switch(this.library, this.inner);
  final FakeLibrary library;
  final http.Client inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => library.online
      ? inner.send(request)
      : throw http.ClientException('No connection', request.url);
}

const plainDress = PageDress(
  background: '#111113',
  text: '#EDEDED',
  dim: '#A0A0A8',
  link: '#FF8A7A',
  accent: '#FF3B30',
  accentInk: '#1A0503',
  desk: '#1C1C1F',
  dark: true,
  signal: true,
  still: true,
);

/// A document open in a session with a page.
class OpenDocument {
  OpenDocument(this.session, this.page);
  final ReaderSession session;
  final FakePage page;

  static Future<OpenDocument> of(
    FakeLibrary library,
    AppServices services,
    String id, {
    bool listen = false,
    int screen = 40,
  }) async {
    final session = ReaderSession(
      services,
      library.doc(id),
      listenFirst: listen,
    );
    final page = FakePage(session, screen: screen);
    session
      ..setDress(plainDress, 400)
      ..start()
      ..attach(page);
    await settle();
    return OpenDocument(session, page);
  }
}

/// Lets requests, files and messages arrive. (No timer goes off.)
Future<void> settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// A box like the one the page sends with a selection.
Rect wordsAt(double top, double bottom) => Rect.fromLTRB(40, top, 300, bottom);
