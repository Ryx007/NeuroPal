// The one owner of "where the person is" in an open document. It keeps the
// place on this phone at once and tells the server soon; the rules it goes by
// are PlaceState's (docs/READER-UX.md §6):
//   * nothing is sent before the server has said once what it knows: a
//     request that failed is asked again, and is not "start at 0";
//   * only a move by the person or the voice is sent, never what was loaded;
//   * what couldn't be sent waits on this phone (lib/reader/outbox.dart sends
//     it when the document isn't open any more).

import 'dart:async';
import 'dart:math' as math;

import '../data/backend.dart';
import '../data/document_source.dart';
import '../data/shelf.dart';
import 'core/reader_core.dart';
import 'core/reader_place.dart';

/// What the server and the library want to know beside the position.
typedef PlaceFacts = ({
  double progress,
  int lastWordIndex,
  int? lastPage,
  String chapter,
});

class PlaceKeeper {
  PlaceKeeper({
    required this.id,
    required this.source,
    required this.shelf,
    required this.epub,
    required this.describe,
    required this.onServerPlace,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final String id;

  /// Null: the place stays on this phone (the demo library).
  final DocumentSource? source;
  final Shelf? shelf;
  final bool epub;

  /// Null while the document's text isn't here: nobody can say then how far
  /// through it a position is.
  final PlaceFacts? Function(int position) describe;

  /// The server has answered: `state.go` when another device read on.
  final void Function() onServerPlace;
  final DateTime Function() _now;

  PlaceState state = PlaceState.open(null);

  /// The server has said once where the person was.
  bool answered = false;

  /// When the document was last open, for "Catch me up".
  String? lastReadAt;

  Timer? _soon;
  Timer? _askAgain;
  int _fails = 0;
  DateTime? _waitingSince;
  DateTime? _keptAt;
  bool _closed = false;

  String _stamp() => readerStamp(_now());

  /// This phone's own place.
  Future<void> load() async {
    final saved = await shelf?.place(id);
    if (saved == null || state.moved) return;
    state = PlaceState.open(ReaderPlace(saved.position, saved.at));
    if (saved.unsent) state = state.stillUnsent();
  }

  /// Where does the server think the person is? On opening and on every
  /// return to the app. Completes when it has answered, or not.
  Future<void> ask() async {
    final source = this.source;
    if (source == null) {
      answered = true;
      return;
    }
    _askAgain?.cancel();
    final Object? session;
    try {
      session = await source.getProgress(id);
    } on ApiException {
      // Not "never opened" but unknown: nothing is sent, and we ask again.
      if (_closed || answered) return;
      _askAgain = Timer(
        Duration(seconds: math.min(60, 2 << math.min(_fails++, 5))),
        () => ask(),
      );
      return;
    }
    if (_closed) return;
    _fails = 0;
    if (session is Map && session['lastOpenedAt'] is String) {
      lastReadAt ??= session['lastOpenedAt'] as String;
    }
    final server = placeFromSession(session, epub: epub);
    final before = state;
    final late = !answered && before.moved;
    answered = true;
    state = before.learned(server);
    // It came late and the person has moved on: their place stands, and the
    // one the server had is a tap away.
    if (late && !state.go && server != null && server.position != before.position) {
      state = state.backTo(server.position);
    }
    onServerPlace();
    if (state.unsent) unawaited(send());
  }

  /// The person or the voice is somewhere else now.
  void move(int position, [PlaceMove how = PlaceMove.turn]) {
    state = state.movedTo(position, _stamp(), how);
    final now = _now();
    final kept = _keptAt;
    if (how != PlaceMove.voice ||
        kept == null ||
        now.difference(kept) > const Duration(seconds: 3)) {
      keep();
    }
    // After a moment of quiet; a voice that never pauses: now and then.
    final since = _waitingSince ??= now;
    final overdue = now.difference(since) > const Duration(seconds: 20);
    _soon?.cancel();
    _soon = Timer(
      overdue ? Duration.zero : const Duration(milliseconds: 1500),
      () => unawaited(send()),
    );
  }

  /// The page stands at `state.position` now.
  void shown() => state = state.shown();

  /// The way back was used, or closed.
  void dropBack() => state = state.backDone();

  void read(double seconds) => state = state.read(seconds);

  /// On this phone, now.
  void keep() {
    final at = state.at;
    final facts = describe(state.position);
    if (at == null || facts == null) return;
    _keptAt = _now();
    unawaited(
      shelf?.savePlace(
        id,
        SavedPlace(
          position: state.position,
          at: at,
          unsent: source != null && state.unsent,
          chapter: facts.chapter,
          body: _body(facts),
        ),
      ),
    );
  }

  static Map<String, Object?> _body(PlaceFacts f) => {
    'progress': f.progress,
    'lastWordIndex': f.lastWordIndex,
    'lastPage': f.lastPage,
  };

  Future<void> send() async {
    _soon?.cancel();
    _waitingSince = null;
    final source = this.source;
    if (source == null || !answered) return;
    final sent = state.toSend();
    final facts = describe(state.position);
    if (sent == null || facts == null) return;
    try {
      final answer = await source.saveProgress(id, {
        if (sent.at != null) ...{..._body(facts), 'at': sent.at},
        if (sent.seconds > 0) 'timeSpentSec': math.min(600, sent.seconds),
      });
      _fails = 0;
      state = state.sent(sent, placeFromSession(answer, epub: epub));
      keep();
      if (!_closed && state.go) onServerPlace();
    } on ApiException {
      // It is kept on this phone; again when there is quiet.
      if (_closed) return;
      _soon = Timer(
        Duration(seconds: math.min(120, 5 << math.min(_fails++, 5))),
        () => unawaited(send()),
      );
    }
  }

  /// The document is being closed, or the app goes to the background.
  void leave() {
    keep();
    unawaited(send());
  }

  void close() {
    leave();
    _closed = true;
    _askAgain?.cancel();
    _soon?.cancel();
  }
}
