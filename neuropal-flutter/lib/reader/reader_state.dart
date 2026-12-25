// What the reader shows around the page. Plain values; reader_session.dart
// owns them and hands each out as its own ValueNotifier, so a spoken word
// repaints only what shows the word.

import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

import '../data/models.dart';
import 'books.dart';
import 'core/reader_core.dart';

enum ReadingPhase {
  /// The page colour, and grey lines after a moment.
  opening,
  open,

  /// The server is still preparing it and there is no text yet.
  preparing,
  problem,
}

enum ProblemKind { missing, offline, failed, error }

typedef ReadingProblem = ({ProblemKind kind, String text, String? detail});

/// The words on the page.
typedef PageNow = ({int first, int last, bool atStart, bool atEnd});

/// What the selection bar is about: words just selected, or a highlight that
/// was tapped ([mark]). [box] is where they are on the page.
@immutable
class ReaderSelection {
  const ReaderSelection({
    required this.start,
    required this.end,
    required this.text,
    this.box,
    this.mark,
  });

  final int start;
  final int end;
  final String text;
  final Rect? box;
  final String? mark;
}

enum SleepKind { time, chapter }

typedef Sleep = ({SleepKind kind, int minutes});

@immutable
class VoiceNow {
  const VoiceNow({
    this.on = false,
    this.playing = false,
    this.loading = false,
    this.message,
    this.away = false,
    this.sleep,
  });

  /// The listen bar is open.
  final bool on;
  final bool playing;
  final bool loading;

  /// Why it stopped, when it wasn't asked to.
  final String? message;

  /// The person turned away from the page that is being read.
  final bool away;
  final Sleep? sleep;

  VoiceNow copyWith({
    bool? on,
    bool? playing,
    bool? loading,
    ({String? text})? message,
    bool? away,
    ({Sleep? to})? sleep,
  }) => VoiceNow(
    on: on ?? this.on,
    playing: playing ?? this.playing,
    loading: loading ?? this.loading,
    message: message == null ? this.message : message.text,
    away: away ?? this.away,
    sleep: sleep == null ? this.sleep : sleep.to,
  );

  @override
  bool operator ==(Object other) =>
      other is VoiceNow &&
      other.on == on &&
      other.playing == playing &&
      other.loading == loading &&
      other.message == message &&
      other.away == away &&
      other.sleep == sleep;

  @override
  int get hashCode => Object.hash(on, playing, loading, message, away, sleep);
}

@immutable
class SearchNow {
  const SearchNow({
    this.query = '',
    this.busy = false,
    this.hits,
    this.more = false,
    this.error,
    this.at = -1,
  });

  final String query;
  final bool busy;

  /// Null: nothing was looked for yet.
  final List<SearchHit>? hits;
  final bool more;
  final String? error;

  /// The hit that was gone to last.
  final int at;
}

@immutable
class RecapNow {
  const RecapNow({
    this.busy = false,
    this.recap,
    this.lastWords = '',
    this.marks = const [],
    this.note,
  });

  final bool busy;

  /// From the server.
  final Recap? recap;

  /// Without it: the last sentences before this place, and the latest
  /// highlights.
  final String lastWords;
  final List<Annotation> marks;
  final String? note;
}

/// A message at the bottom, with a way back when there is one.
class ReaderToast {
  const ReaderToast(this.text, [this.undo]);
  final String text;
  final VoidCallback? undo;
}

/// How the page is dressed: the skin's palette and what the system asks for.
@immutable
class PageDress {
  const PageDress({
    required this.background,
    required this.text,
    required this.dim,
    required this.link,
    required this.accent,
    required this.accentInk,
    required this.desk,
    required this.dark,
    required this.signal,
    required this.still,
  });

  final String background;
  final String text;
  final String dim;
  final String link;
  final String accent;
  final String accentInk;
  final String desk;
  final bool dark;
  final bool signal;

  /// Nothing moves (the system's setting, or the skin's).
  final bool still;

  @override
  bool operator ==(Object other) =>
      other is PageDress &&
      other.background == background &&
      other.text == text &&
      other.dim == dim &&
      other.link == link &&
      other.accent == accent &&
      other.accentInk == accentInk &&
      other.desk == desk &&
      other.dark == dark &&
      other.signal == signal &&
      other.still == still;

  @override
  int get hashCode => Object.hash(
    background,
    text,
    dim,
    link,
    accent,
    accentInk,
    desk,
    dark,
    signal,
    still,
  );
}
