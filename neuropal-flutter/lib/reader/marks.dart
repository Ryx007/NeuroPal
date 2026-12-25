// Bookmarks, highlights and notes of one document. They live on this phone
// first and are sent in the background: only what changed since the server
// last answered, deletions as tombstones; its answer (the whole list) is
// merged with ours, never put in its place (docs/READER-UX.md §6).

import 'dart:async';
import 'dart:math' as math;

import '../data/backend.dart';
import '../data/document_source.dart';
import '../data/shelf.dart';
import 'core/reader_core.dart';

/// The most one request may carry.
const int _atOnce = 500;

String _stamp(Annotation a) {
  final gone = a.deletedAt;
  return gone != null && gone.compareTo(a.updatedAt) > 0 ? gone : a.updatedAt;
}

/// Sends the [dirty] ones. Returns the server's list, and what was sent.
Future<({List<Annotation> answer, Map<String, String> sent})> exchangeMarks(
  DocumentSource source,
  String id,
  List<Annotation> items,
  Set<String> dirty,
) async {
  final todo = [
    for (final a in items)
      if (dirty.contains(a.id)) a,
  ];
  final sent = <String, String>{};
  var answer = const <Annotation>[];
  var i = 0;
  do {
    final batch = todo.sublist(i, math.min(todo.length, i + _atOnce));
    answer = await source.syncMarks(id, batch);
    for (final a in batch) {
      sent[a.id] = _stamp(a);
    }
    i += _atOnce;
  } while (i < todo.length);
  return (answer: answer, sent: sent);
}

class Marks {
  Marks({
    required this.id,
    required this.source,
    required this.shelf,
    required this.onChange,
  });

  final String id;

  /// Null: they stay on this phone (the demo library).
  final DocumentSource? source;
  final Shelf? shelf;
  final void Function() onChange;

  /// Everything, deleted ones included.
  List<Annotation> all = const [];
  final Set<String> _dirty = {};
  Timer? _timer;
  int _fails = 0;
  Future<void>? _running;
  bool _closed = false;

  List<Annotation> get live => liveAnnotations(all);

  Future<void> load() async {
    final saved = await shelf?.marks(id);
    if (saved == null || _closed) return;
    all = mergeAnnotations(all, saved.items);
    _dirty.addAll(saved.dirty);
    onChange();
  }

  /// The person changed something: [next] is the whole new list.
  void change(List<Annotation> next) {
    final before = {for (final a in all) a.id: _stamp(a)};
    for (final a in next) {
      if (before[a.id] != _stamp(a)) _dirty.add(a.id);
    }
    all = next;
    onChange();
    _keep();
    _soon(const Duration(milliseconds: 1200));
  }

  void _keep() => unawaited(
    shelf?.saveMarks(
      id,
      SavedMarks(items: all, dirty: source == null ? const {} : {..._dirty}),
    ),
  );

  void _soon(Duration wait) {
    _timer?.cancel();
    if (!_closed) _timer = Timer(wait, () => unawaited(sync()));
  }

  /// Exchange with the server: on opening, on coming back, after changes.
  Future<void> sync() =>
      _running ??= _run().whenComplete(() => _running = null);

  Future<void> _run() async {
    final source = this.source;
    _timer?.cancel();
    if (source == null) return;
    try {
      final (:answer, :sent) = await exchangeMarks(source, id, all, {..._dirty});
      // Changed again while it was on its way: that still has to go.
      for (final a in all) {
        if (sent[a.id] == _stamp(a)) _dirty.remove(a.id);
      }
      final merged = mergeAnnotations(all, answer);
      _fails = 0;
      final same =
          merged.length == all.length &&
          Iterable<int>.generate(all.length).every(
            (i) =>
                merged[i].id == all[i].id && _stamp(merged[i]) == _stamp(all[i]),
          );
      if (!same) {
        all = merged;
        if (!_closed) onChange();
      }
      if (!same || sent.isNotEmpty) _keep();
      if (_dirty.isNotEmpty) _soon(const Duration(milliseconds: 1200));
    } on ApiException {
      // They are safe here; again, slower and slower.
      if (_dirty.isNotEmpty) {
        _soon(Duration(seconds: math.min(300, 5 * math.pow(3, _fails++)).toInt()));
      }
    }
  }

  /// The app goes to the background: what is still to send goes now.
  void leave() {
    if (_dirty.isNotEmpty) unawaited(sync());
  }

  void close() {
    _timer?.cancel();
    leave();
    _closed = true;
  }
}
