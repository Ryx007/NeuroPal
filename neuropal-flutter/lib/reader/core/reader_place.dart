/// Where the person is in one open document, and who gets told.
///
/// A port of packages/reader/src/place.js, which explains the rules (each was
/// a bug in an app). Plain functions: a state and an event in, a new state
/// out. No clock, no network. Compared case by case in
/// test/reader_place_test.dart, so change the JavaScript first.
///
/// ```dart
/// var s = PlaceState.open(device);          // what this phone saved, or null
/// s = s.learned(server);                    // the server answered
/// s = s.movedTo(position, now, how);
/// final body = s.toSend();                  // what to PATCH, or null
/// s = s.sent(body, answer);                 // it arrived
/// ```
library;

import 'dart:math' as math;

import 'reader_core.dart';

/// How the place changed: by a page turn, the voice, a jump, scrolling.
enum PlaceMove { turn, voice, jump, scroll }

/// What the server should be told. [position] and [at] are null when only
/// time was spent.
typedef PlaceBody = ({int? position, String? at, int seconds});

class PlaceState {
  const PlaceState({
    required this.position,
    required this.at,
    required this.known,
    this.heard,
    this.unsent = false,
    this.moved = false,
    this.go = false,
    this.back,
    this.settled = 3,
    this.seconds = 0,
  });

  /// The document is being opened. [device]: the place kept on this phone,
  /// with what this phone had [heard] of then, and whether it is [unsent].
  factory PlaceState.open(
    ReaderPlace? device, {
    String? heard,
    bool unsent = false,
  }) => PlaceState(
    position: device?.position ?? 0,
    at: device?.at,
    known: device != null,
    heard: heard,
    unsent: unsent,
  );

  final int position;
  final String? at;

  /// Does anybody (this phone, the server) know where the person was?
  final bool known;

  /// The stamp of the server's place this phone last heard of.
  final String? heard;

  /// The place still has to go to the server.
  final bool unsent;

  /// Did the person or the voice move in this app since it was opened?
  final bool moved;

  /// The page has to be taken to [position].
  final bool go;

  /// "Back to page …": where the person was reading before a jump.
  final int? back;

  /// Turns since the last jump: a few of them, and this is where they read
  /// now.
  final int settled;

  /// Seconds read and not sent yet.
  final double seconds;

  PlaceState _with({
    int? position,
    String? at,
    bool? known,
    String? heard,
    bool? unsent,
    bool? moved,
    bool? go,
    ({int? to})? back,
    int? settled,
    double? seconds,
  }) => PlaceState(
    position: position ?? this.position,
    at: at ?? this.at,
    known: known ?? this.known,
    heard: heard ?? this.heard,
    unsent: unsent ?? this.unsent,
    moved: moved ?? this.moved,
    go: go ?? this.go,
    back: back == null ? this.back : back.to,
    settled: settled ?? this.settled,
    seconds: seconds ?? this.seconds,
  );

  /// The server has answered. Null = it has no place for this document.
  PlaceState learned(ReaderPlace? server) {
    final mine = at;
    if (server == null) {
      // Only this phone has one: the server should have it too.
      return _with(known: true, unsent: mine != null ? true : null);
    }
    if (mine == null) {
      return _with(
        known: true,
        heard: server.at,
        position: server.position,
        at: server.at,
        go: server.position != position,
      );
    }
    final newer = newerPlace(ReaderPlace(position, mine), server)!;
    if (newer.at == mine && newer.position == position) {
      // Read somewhere else since this phone last heard of it: this place
      // stands, that one is a tap away.
      final missed = _missed(position, mine, heard, server);
      return _with(
        known: true,
        heard: server.at,
        unsent: unsent || server.at != mine || server.position != position,
        back: missed ? (to: server.position) : null,
      );
    }
    final elsewhere = server.position != position;
    return _with(
      known: true,
      heard: server.at,
      position: server.position,
      at: server.at,
      unsent: false,
      go: elsewhere,
      // They were reading here: leave the way back.
      back: elsewhere && moved ? (to: position) : null,
      settled: elsewhere ? 0 : null,
    );
  }

  /// The person or the voice is somewhere else now. Not for a new layout
  /// (type size, window): that shows the same place in another way.
  PlaceState movedTo(int position, String now, [PlaceMove how = PlaceMove.turn]) {
    if (position == this.position && moved) return this;
    final jump = how == PlaceMove.jump;
    final before = at;
    return _with(
      position: position,
      at: before != null && before.compareTo(now) > 0
          ? laterStamp(now, before)
          : now,
      known: true,
      moved: true,
      unsent: true,
      go: false,
      // Looking around with several jumps keeps the place where reading
      // stopped.
      back: jump && settled >= 3 ? (to: this.position) : null,
      settled: jump ? 0 : math.min(3, settled + 1),
    );
  }

  PlaceState read(double seconds) =>
      _with(seconds: this.seconds + math.max(0, seconds));
  PlaceState shown() => _with(go: false);

  /// The way back was used, or closed.
  PlaceState backDone() => _with(back: (to: null), settled: 3);
  PlaceState withoutBack() => _with(back: (to: null));

  /// What the server should be told, or null when there is nothing: never a
  /// place nobody knows, never one that only was loaded.
  PlaceBody? toSend() {
    final whole = seconds.floor();
    if (known && unsent && at != null) {
      return (position: position, at: at, seconds: whole);
    }
    return whole >= 5 ? (position: null, at: null, seconds: whole) : null;
  }

  /// The server has stored [body] and says what holds now (null from an
  /// older server).
  PlaceState sent(PlaceBody body, ReaderPlace? answer) {
    // Moved again while it was on its way: that still has to go.
    final same = body.at != null && at == body.at && position == body.position;
    final left = _with(
      seconds: math.max(0, seconds - body.seconds),
      heard: answer?.at ?? body.at,
      unsent: same ? false : null,
    );
    final mine = at;
    return answer != null && mine != null && answer.at.compareTo(mine) > 0
        ? left.learned(answer)
        : left;
  }
}

/// Read somewhere else since this phone last heard of it, without a word about
/// it here.
bool _missed(int position, String at, String? heard, ReaderPlace server) =>
    server.position != position &&
    server.at != at &&
    (heard == null || server.at.compareTo(heard) > 0);

/// May a place that was kept here go to the server while its document is
/// closed? Not over one from another device that the person hasn't seen here.
bool placeMayGo(ReaderPlace kept, String? heard, ReaderPlace? server) =>
    server == null || !_missed(kept.position, kept.at, heard, server);

/// `GET`/`PATCH …/progress` → a place, or null when it was never opened. An
/// EPUB's is a chapter and a word in it.
ReaderPlace? placeFromSession(Object? session, {required bool epub}) {
  if (session is! Map) return null;
  final stamp = session['positionAt'] ?? session['lastOpenedAt'];
  final word = session['lastWordIndex'];
  if (stamp is! String || word is! num || !word.isFinite) return null;
  final at = DateTime.tryParse(stamp);
  if (at == null) return null;
  final w = math.max(0, word.floor());
  final page = session['lastPage'];
  final chapter = page is num && page.isFinite ? math.max(0, page.floor()) : 0;
  return ReaderPlace(epub ? packPosition(chapter, w) : w, readerStamp(at));
}
