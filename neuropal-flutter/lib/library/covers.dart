// The pictures of documents' covers: from this phone, else from the server,
// each asked for once and a few at a time (the server draws them).

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../data/backend.dart';
import '../data/models.dart';
import '../data/opaque_key.dart';
import '../services.dart';

class Covers {
  Covers(this._services);

  final AppServices _services;
  final Map<String, Future<Uint8List?>> _asked = {};
  final Queue<Completer<void>> _waiting = Queue();
  int _running = 0;

  /// Null: there is none to be had now; the title's own cover shows.
  Future<Uint8List?> of(DocumentSummary doc) {
    final key = '${doc.id}-${opaqueKey(doc.ingestFinishedAt ?? '')}';
    return _asked[key] ??= _get(doc, key).then((bytes) {
      if (bytes == null) unawaited(_asked.remove(key));
      return bytes;
    });
  }

  Future<Uint8List?> _get(DocumentSummary doc, String key) async {
    final shelf = _services.shelf;
    final kept = await shelf?.cover(key);
    if (kept != null) return kept;
    if (_running >= 3) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _running += 1;
    try {
      final bytes = await _services.source.cover(doc.id);
      if (bytes.isEmpty) return null;
      if (_services.settings.keepDocuments) {
        unawaited(shelf?.saveCover(key, bytes));
      }
      return bytes;
    } on ApiException {
      return null;
    } finally {
      _running -= 1;
      if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
    }
  }

  /// Another session: other documents.
  void clear() => _asked.clear();
}
