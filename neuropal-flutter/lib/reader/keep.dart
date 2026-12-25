// Saving an opened document on this phone, quietly, after it is on the
// screen: a text at once, a book chapter by chapter with the pictures and
// styles its chapters name.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../data/backend.dart';
import '../data/document_source.dart';
import '../data/models.dart';
import '../data/shelf.dart';
import 'book_files.dart';

/// One book may take a quarter of the room, a file of it 8 MB.
const int _bookBytes = kKeepBytes ~/ 4;
const int _fileBytes = 8 * 1024 * 1024;

class Keeper {
  Keeper({
    required this.source,
    required this.shelf,
    this.pause = const Duration(milliseconds: 60),
  });

  final DocumentSource source;
  final Shelf shelf;

  /// Between two files: the person is reading.
  final Duration pause;
  bool _stopped = false;

  void stop() => _stopped = true;

  SavedDocument _about(DocumentSummary doc, SavedDocument? before, bool pin) {
    final current = before?.stamp == doc.ingestFinishedAt ? before : null;
    return SavedDocument(
      doc: doc,
      stamp: doc.ingestFinishedAt,
      usedAt: DateTime.now().millisecondsSinceEpoch,
      complete: current?.complete ?? false,
      pinned: pin || (before?.pinned ?? false),
      bytes: current?.bytes ?? 0,
    );
  }

  /// [text]: the answer of `/text`, when it is here already.
  Future<void> keepText(
    DocumentSummary doc,
    Uint8List text, {
    bool pin = false,
  }) async => shelf.saveText(
    _about(doc, await shelf.document(doc.id), pin),
    text,
  );

  Future<void> keepBook(
    DocumentSummary doc,
    BookManifest manifest, {
    bool pin = false,
  }) async {
    final about = _about(doc, await shelf.document(doc.id), pin);
    await shelf.saveManifest(about, manifest.raw);
    if (about.complete) return;

    var bytes = 0;
    final chapters = {for (final s in manifest.spine) s.href};
    final seen = <String>{};
    final queue = [...chapters];
    while (queue.isNotEmpty) {
      final path = queue.removeAt(0);
      if (!seen.add(path)) continue;
      if (_stopped) return;
      final chapter = chapters.contains(path);
      var data = await shelf.bookFile(doc.id, path);
      if (data == null) {
        try {
          data = (await source.getBookFile(doc.id, path)).bytes;
        } on ApiException {
          if (chapter) rethrow; // without a chapter it isn't complete
          continue; // a picture the book names and doesn't have
        }
        if (data.length > _fileBytes || bytes + data.length > _bookBytes) {
          if (chapter) return;
          continue;
        }
        await shelf.saveBookFile(doc.id, path, data);
        await Future<void>.delayed(pause);
      }
      bytes += data.length;
      if (chapter || isStyleSheet(path)) {
        queue.addAll(filesIn(path, utf8.decode(data, allowMalformed: true)));
      }
    }
    await shelf.saveAbout(about.copyWith(complete: true, bytes: bytes));
  }

  /// "Keep on this device", from the library.
  Future<void> keepNow(DocumentSummary doc) async => doc.isEpub
      ? keepBook(doc, await source.getManifest(doc.id), pin: true)
      : keepText(doc, await source.getText(doc.id), pin: true);
}
