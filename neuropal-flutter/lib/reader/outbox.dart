// Places, bookmarks and highlights from a time without a connection, of
// documents that aren't open now (the open one looks after itself): sent
// when the app starts and whenever the server can be reached again.

import 'dart:async';

import '../data/backend.dart';
import '../data/shelf.dart';
import '../services.dart';
import 'core/reader_core.dart';
import 'marks.dart';

class Outbox {
  Outbox(this.services, {required this.isOpen});

  final AppServices services;

  /// The document open in the reader sends its own.
  final bool Function(String id) isOpen;
  bool _sending = false;
  bool _online = false;

  void start() {
    services.backend.addListener(_onBackend);
    services.auth.addListener(_onBackend);
    _onBackend();
  }

  void stop() {
    services.backend.removeListener(_onBackend);
    services.auth.removeListener(_onBackend);
  }

  void _onBackend() {
    final online = services.backend.isOnline && services.auth.confirmed;
    if (online && !_online) unawaited(send());
    _online = online;
  }

  Future<void> send() async {
    final shelf = services.shelf;
    final source = services.source;
    if (_sending || shelf == null || source.isDemo) return;
    _sending = true;
    try {
      final waiting = await shelf.unsent();
      for (final id in waiting.places) {
        final place = await shelf.place(id);
        if (place == null || isOpen(id)) continue;
        // `at` says when: a newer place from another device stays.
        await _unlessGone(shelf, id, () async {
          await source.saveProgress(id, {...place.body, 'at': place.at});
          await shelf.savePlace(id, place.asSent());
        });
      }
      for (final id in waiting.marks) {
        final marks = await shelf.marks(id);
        if (marks == null || isOpen(id)) continue;
        await _unlessGone(shelf, id, () async {
          final r = await exchangeMarks(source, id, marks.items, marks.dirty);
          await shelf.saveMarks(
            id,
            SavedMarks(
              items: mergeAnnotations(marks.items, r.answer),
              dirty: const {},
            ),
          );
        });
      }
    } on ApiException {
      // Still no connection: the next time.
    } finally {
      _sending = false;
    }
  }

  /// A document that was deleted elsewhere has nobody to tell.
  Future<void> _unlessGone(
    Shelf shelf,
    String id,
    Future<void> Function() send,
  ) async {
    try {
      await send();
    } on ApiException catch (e) {
      if (e.status != 404) rethrow;
      await shelf.forget(id);
    }
  }
}
