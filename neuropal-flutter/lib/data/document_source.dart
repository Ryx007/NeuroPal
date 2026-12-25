// Where documents come from:
//   * ApiDocumentSource   a NeuroPal server (the default)
//   * DemoDocumentSource  bundled samples (Settings, "Demo library")
// Screens never know which one they talk to.
//
// A source belongs to ONE server and goes on talking to it: a document that
// is open while the person changes the server still saves its place where it
// came from.

import 'dart:async';
import 'dart:typed_data';

import '../reader/core/reader_core.dart';
import 'backend.dart';
import 'models.dart';

/// A file of a book: a chapter, a style sheet, a picture, a font.
typedef BookFile = ({Uint8List bytes, String type});

abstract class DocumentSource {
  /// True for the offline demo library.
  bool get isDemo => false;

  Future<List<DocumentSummary>> listDocuments();
  Future<DocumentSummary> getDocument(String id);

  /// The answer of `/text` as it came (JSON; a book has several MB of it).
  Future<Uint8List> getText(String id);

  Future<BookManifest> getManifest(String id) => _none();
  Future<BookFile> getBookFile(String id, String href) => _none();

  /// The reading page can't send a header, so its addresses carry a pass
  /// for this one document. Null on a server without sign-in.
  Future<String?> ticket(String id) => _none();

  /// The address of the folder a file of the book is in, for the reading
  /// page's own requests.
  String bookFolder(String id, String href, String? ticket) => '';

  /// `{progress, lastWordIndex, lastPage, positionAt, lastOpenedAt}`; null
  /// for a document that isn't there.
  Future<Object?> getProgress(String id);
  Future<Object?> saveProgress(String id, Map<String, Object?> body);

  /// Sends what changed; answers with every bookmark and highlight.
  Future<List<Annotation>> syncMarks(String id, List<Annotation> items);

  Future<AskAnswer> ask(String id, String question) => _none();

  /// Earlier questions and answers, the oldest first.
  Future<List<ChatLine>> chat(String id) async => const [];

  /// Something to study with, written from the document: [tool] is the
  /// route ("summarize", "quiz", "cheatsheet", "explain").
  Future<AskAnswer> study(String id, String tool, Map<String, Object?> body) =>
      _none();
  Future<List<Flashcard>> flashcards(String id, int count) => _none();
  Future<Recap> recap(String id, {required int chapter, required int word}) =>
      _none();
  Future<BookHits> searchBook(String id, String query) => _none();

  /// A page as it was printed (JPEG).
  Future<Uint8List> pageImage(String id, int page) => _none();
  Future<Uint8List> cover(String id, {int width = 320}) => _none();

  Future<void> rename(String id, String title) => _none();
  Future<void> delete(String id) => _none();
  Future<void> processAgain(String id) => _none();

  Future<T> _none<T>() async => throw const ApiException(
    'The demo library is only on this phone. Turn it off in Settings to use '
    'your own documents.',
  );
}

class ApiDocumentSource extends DocumentSource {
  ApiDocumentSource(this.backend, this.server);

  final Backend backend;

  /// The base address every request of this source goes to.
  final String server;

  final Map<String, ({Future<String?> ticket, DateTime until})> _tickets = {};

  static Map<String, Object?> _map(Object? json) {
    if (json is Map) return json.cast<String, Object?>();
    throw const ApiException('The server sent an unexpected reply.');
  }

  static String _path(String id, [String rest = '']) =>
      '/api/documents/${Uri.encodeComponent(id)}$rest';

  Future<Map<String, Object?>> _get(String path) async =>
      _map(await backend.getJson(path, server: server));

  @override
  Future<List<DocumentSummary>> listDocuments() async {
    final json = await backend.getJson('/api/documents', server: server);
    if (json is! List) {
      throw const ApiException('The server sent an unexpected reply.');
    }
    return [
      for (final row in json)
        if (row is Map) DocumentSummary.fromJson(row.cast()),
    ];
  }

  @override
  Future<DocumentSummary> getDocument(String id) async =>
      DocumentSummary.fromJson(await _get(_path(id)));

  @override
  Future<Uint8List> getText(String id) async =>
      // Whole books can be several MB: allow a generous time.
      (await backend.getBytes(
        _path(id, '/text'),
        server: server,
        timeout: const Duration(seconds: 90),
      )).bytes;

  @override
  Future<BookManifest> getManifest(String id) async =>
      BookManifest.fromJson(await _get(_path(id, '/epub-manifest')));

  static String _segments(String href) => [
    for (final s in href.split('/'))
      if (s.isNotEmpty && s != '.' && s != '..') Uri.encodeComponent(s),
  ].join('/');

  @override
  Future<BookFile> getBookFile(String id, String href) => backend.getBytes(
    _path(id, '/epub/${_segments(href)}'),
    server: server,
    timeout: const Duration(seconds: 40),
  );

  // A pass holds for 12 hours; it is asked for again an hour before.
  @override
  Future<String?> ticket(String id) {
    final have = _tickets[id];
    if (have != null && DateTime.now().isBefore(have.until)) {
      return have.ticket;
    }
    var until = DateTime.now().add(const Duration(hours: 1));
    late final Future<String?> asked;
    asked = _get(_path(id, '/ticket')).then((json) {
      final expires = DateTime.tryParse('${json['expiresAt']}');
      if (expires != null) until = expires.subtract(const Duration(hours: 1));
      _tickets[id] = (ticket: asked, until: until);
      final ticket = json['ticket'];
      return ticket is String ? ticket : null;
    });
    _tickets[id] = (ticket: asked, until: until);
    asked.then<void>((_) {}, onError: (_) => _tickets.remove(id));
    return asked;
  }

  @override
  String bookFolder(String id, String href, String? ticket) {
    final dir = _segments(
      href.contains('/') ? href.substring(0, href.lastIndexOf('/')) : '',
    );
    return '$server${_path(id, '/epub/')}'
        '${ticket == null ? '' : 't/${Uri.encodeComponent(ticket)}/'}'
        '${dir.isEmpty ? '' : '$dir/'}';
  }

  @override
  Future<Object?> getProgress(String id) async {
    try {
      return await _get(_path(id, '/progress'));
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  @override
  Future<Object?> saveProgress(String id, Map<String, Object?> body) =>
      backend.patchJson(
        _path(id, '/progress'),
        body,
        server: server,
        timeout: const Duration(seconds: 15),
      );

  @override
  Future<List<Annotation>> syncMarks(String id, List<Annotation> items) async {
    final reply = _map(
      await backend.postJson(_path(id, '/annotations/sync'), {
        'items': [for (final a in items) a.toJson()],
      }, server: server),
    );
    final all = reply['items'];
    return [
      if (all is List)
        for (final a in all) ?Annotation.tryParse(a),
    ];
  }

  /// Answers come from a model, which takes its time.
  static const _aiTimeout = Duration(seconds: 180);

  /// A model at home takes minutes for a whole quiz.
  static const _studyTimeout = Duration(minutes: 5);

  @override
  Future<AskAnswer> ask(String id, String question) async => AskAnswer.fromJson(
    _map(
      await backend.postJson(
        _path(id, '/query'),
        {'question': question},
        server: server,
        timeout: _aiTimeout,
      ),
    ),
  );

  @override
  Future<List<ChatLine>> chat(String id) async {
    final json = await backend.getJson(_path(id, '/chat'), server: server);
    return [
      if (json is List)
        for (final m in json)
          if (m is Map && (m['role'] == 'user' || m['role'] == 'assistant'))
            (
              question: m['role'] == 'user',
              answer: AskAnswer.fromJson({
                'answer': m['content'],
                'citations': m['citations'],
              }),
            ),
    ];
  }

  Future<Map<String, Object?>> _write(
    String id,
    String tool,
    Map<String, Object?> body,
  ) async => _map(
    await backend.postJson(
      _path(id, '/$tool'),
      body,
      server: server,
      timeout: _studyTimeout,
    ),
  );

  @override
  Future<AskAnswer> study(
    String id,
    String tool,
    Map<String, Object?> body,
  ) async {
    final made = AskAnswer.fromJson(await _write(id, tool, body));
    if (made.answer.trim().isEmpty) {
      throw const ApiException('The answer came back empty.', status: 502);
    }
    return made;
  }

  @override
  Future<List<Flashcard>> flashcards(String id, int count) async {
    final cards = flashcardsFrom(
      (await _write(id, 'flashcards', {'count': count}))['cards'],
    );
    if (cards.isEmpty) {
      throw const ApiException('No cards came back.', status: 502);
    }
    return cards;
  }

  @override
  Future<Recap> recap(
    String id, {
    required int chapter,
    required int word,
  }) async => Recap.fromJson(
    _map(
      await backend.postJson(
        _path(id, '/recap'),
        {'chapter': chapter, 'word': word},
        server: server,
        timeout: _aiTimeout,
      ),
    ),
  );

  @override
  Future<BookHits> searchBook(String id, String query) async =>
      BookHits.fromJson(
        await _get(
          _path(id, '/epub-search?q=${Uri.encodeQueryComponent(query)}'),
        ),
      );

  @override
  Future<Uint8List> pageImage(String id, int page) async =>
      (await backend.getBytes(
        _path(id, '/page/$page'),
        server: server,
        timeout: const Duration(seconds: 40),
      )).bytes;

  @override
  Future<Uint8List> cover(String id, {int width = 320}) async =>
      (await backend.getBytes(_path(id, '/cover?w=$width'), server: server))
          .bytes;

  @override
  Future<void> rename(String id, String title) =>
      backend.patchJson(_path(id), {'title': title}, server: server);

  @override
  Future<void> delete(String id) =>
      backend.deleteJson(_path(id), server: server);

  @override
  Future<void> processAgain(String id) => backend.postJson(
    _path(id, '/reingest'),
    const <String, Object?>{},
    server: server,
  );

  /// Adds one file to the library: POST /api/documents/upload, multipart
  /// field `file`. The server answers at once with the new document
  /// (status `pending`) and prepares it in the background.
  Future<DocumentSummary> uploadDocument({
    required String filename,
    required int length,
    required Stream<List<int>> bytes,
    void Function(int sent, int total)? onProgress,
    Future<void>? cancel,
    Duration stall = const Duration(seconds: 60),
  }) async {
    final json = await backend.uploadFile(
      '/api/documents/upload',
      field: 'file',
      filename: filename,
      length: length,
      bytes: bytes,
      onProgress: onProgress,
      cancel: cancel,
      server: server,
      stall: stall,
    );
    final doc = DocumentSummary.fromJson(_map(json));
    if (doc.id.isEmpty) {
      throw const ApiException(
        'The file went up, but the server sent back no document.',
      );
    }
    return doc;
  }
}
