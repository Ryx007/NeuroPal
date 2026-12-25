/// The reader's shared rules: positions, stable page numbers, time left,
/// bookmarks, highlights and notes, search, page layout, night warmth.
///
/// A port of packages/reader/src/index.js, which explains each rule. The two
/// are compared case by case in test/reader_core_test.dart, so change the
/// JavaScript first, run its sync script, then make this pass again.
library;

import 'dart:math' as math;

import 'fold_table.g.dart';

const int kStride = 1000000;
const int kWordsPerPage = 250;
const int kMaxNote = 4000;
const int kMaxExcerpt = 600;

int _clamp(int n, int lo, int hi) => math.min(hi, math.max(lo, n));

// ---- positions -----------------------------------------------------------------

int packPosition(int chapter, int word) =>
    math.max(0, chapter) * kStride + _clamp(word, 0, kStride - 1);

({int chapter, int word}) unpackPosition(int position) {
  final p = math.max(0, position);
  return (chapter: p ~/ kStride, word: p % kStride);
}

// ---- the timeline ----------------------------------------------------------------

/// All chapters of a document laid end to end, in words.
class ReaderTimeline {
  ReaderTimeline._(this.isEpub, this.lengths, this.starts, this.total);

  factory ReaderTimeline({
    required bool epub,
    required List<int> chapterWords,
  }) {
    final lengths = [for (final n in chapterWords) math.max(epub ? 1 : 0, n)];
    final starts = <int>[];
    var total = 0;
    for (final n in lengths) {
      starts.add(total);
      total += n;
    }
    return ReaderTimeline._(
      epub,
      List.unmodifiable(lengths),
      List.unmodifiable(starts),
      total,
    );
  }

  final bool isEpub;
  final List<int> lengths;
  final List<int> starts;
  final int total;

  /// Position → offset in the timeline (0 … total-1).
  int offsetOf(int position) {
    if (total <= 0) return 0;
    if (!isEpub) return _clamp(position, 0, total - 1);
    final (:chapter, :word) = unpackPosition(position);
    if (chapter >= lengths.length) return total - 1;
    return starts[chapter] + math.min(word, lengths[chapter] - 1);
  }

  int chapterAtOffset(int offset) {
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    while (lo > 0 && lengths[lo] == 0) {
      lo -= 1;
    }
    return math.max(0, lo);
  }

  int positionAt(int offset) {
    if (total <= 0) return 0;
    final o = _clamp(offset, 0, total - 1);
    if (!isEpub) return o;
    final c = chapterAtOffset(o);
    return packPosition(c, o - starts[c]);
  }

  int chapterOf(int position) => chapterAtOffset(offsetOf(position));

  /// 0 at the first word, 1 at the last.
  double fractionOf(int position) =>
      total <= 1 ? 0 : offsetOf(position) / (total - 1);

  int positionAtFraction(double fraction) {
    final f = fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0.0;
    return positionAt((f * math.max(0, total - 1) + 0.5).floor());
  }

  /// 0…100. Only the last word is 100.
  int percentOf(int position) {
    final f = fractionOf(position);
    if (f >= 1) return 100;
    return math.min(99, (f * 100 + 1e-9).floor());
  }

  int wordsLeftInChapter(int position) {
    if (total <= 0) return 0;
    final o = offsetOf(position);
    final c = chapterAtOffset(o);
    return math.max(0, starts[c] + lengths[c] - o - 1);
  }

  int wordsLeftInBook(int position) =>
      total <= 0 ? 0 : math.max(0, total - offsetOf(position) - 1);
}

// ---- pages -------------------------------------------------------------------------

class PageAnchor {
  const PageAnchor(this.label, this.offset);
  final String label;
  final int offset;
}

/// The document's page numbers: printed ones when it has them, else one page
/// per 250 words. They never change with the font size or the screen.
class ReaderPages {
  ReaderPages._(this.timeline, this.real, this.anchors, this.count, this.last);

  /// [anchors]: where each printed page starts, `(label, position)`.
  factory ReaderPages(
    ReaderTimeline t, {
    List<(String, int)> anchors = const [],
    int pageCount = 0,
  }) {
    final list = <(PageAnchor, int)>[];
    for (var i = 0; i < anchors.length; i++) {
      final label = anchors[i].$1.trim();
      if (label.isEmpty) continue;
      list.add((PageAnchor(label, t.offsetOf(anchors[i].$2)), i));
    }
    list.sort((a, b) {
      final d = a.$1.offset - b.$1.offset;
      return d != 0 ? d : a.$2 - b.$2;
    });
    final real = <PageAnchor>[];
    for (final (a, _) in list) {
      if (real.isNotEmpty && real.last.label == a.label) continue;
      real.add(a);
    }
    if (real.length >= 2 && t.total > 0) {
      final last = real.last;
      final count = math.max(pageCount, _pageNumber(last.label) ?? 0);
      return ReaderPages._(
        t,
        true,
        real,
        count == 0 ? real.length : count,
        count == 0 ? last.label : '$count',
      );
    }
    final count = math.max(1, (t.total / kWordsPerPage).ceil());
    return ReaderPages._(t, false, const [], count, '$count');
  }

  final ReaderTimeline timeline;
  final bool real;
  final List<PageAnchor> anchors;
  final int count;
  final String last;

  static int? _pageNumber(String label) =>
      RegExp(r'^[0-9]+$').hasMatch(label) ? int.tryParse(label) : null;

  /// The label of the page a position is on: "12", "xiv".
  String labelAt(int position) {
    final o = timeline.offsetOf(position);
    if (!real) return '${_clamp(o ~/ kWordsPerPage + 1, 1, count)}';
    var lo = 0;
    var hi = anchors.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (anchors[mid].offset <= o) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return anchors[lo].label;
  }

  /// "Page 12 of 210"
  String textAt(int position) => 'Page ${labelAt(position)} of $last';

  /// Where a page starts, for "Go to page". Null when there's no such page.
  int? positionOf(String label) {
    final want = label.trim();
    if (want.isEmpty || timeline.total <= 0) return null;
    final n = _pageNumber(want);
    if (real) {
      for (final a in anchors) {
        if (a.label.toLowerCase() == want.toLowerCase()) {
          return timeline.positionAt(a.offset);
        }
      }
      if (n == null || n < 1 || n > count) return null;
      // A page without text of its own (a full-page figure): the one before.
      var hit = anchors.first;
      for (final a in anchors) {
        final k = _pageNumber(a.label);
        if (k != null && k <= n) hit = a;
      }
      return timeline.positionAt(hit.offset);
    }
    if (n == null || n < 1 || n > count) return null;
    return timeline.positionAt((n - 1) * kWordsPerPage);
  }
}

// ---- time left and the status line ------------------------------------------------------

/// "<1 min", "12 min", "1 h 5 min", "14 h"
String durationText(num words, num wpm) {
  final minutes = math.max(0, words) / math.max(40, wpm.isFinite ? wpm : 180);
  if (minutes < 1) return '<1 min';
  final m = (minutes + 0.5).floor();
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  final rest = m % 60;
  if (h >= 10 || rest == 0) return '${rest >= 30 && h >= 10 ? h + 1 : h} h';
  return '$h h $rest min';
}

const List<String> kStatusModes = [
  'page',
  'chapter',
  'book',
  'percent',
  'none',
];

/// The one line under the page.
String statusText(
  ReaderPages pages,
  int position,
  num wpm, [
  String mode = 'page',
]) {
  final t = pages.timeline;
  if (mode == 'none' || t.total <= 0) return '';
  return switch (mode) {
    'chapter' =>
      '${durationText(t.wordsLeftInChapter(position), wpm)} left in chapter',
    'book' => '${durationText(t.wordsLeftInBook(position), wpm)} left in book',
    'percent' => '${t.percentOf(position)}%',
    _ => pages.textAt(position),
  };
}

String nextStatus(String mode) =>
    kStatusModes[(kStatusModes.indexOf(mode) + 1) % kStatusModes.length];

// ---- picking up where you left off ---------------------------------------------------------

final RegExp _iso = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$');
bool _isIso(Object? s) => s is String && _iso.hasMatch(s);

class ReaderPlace {
  const ReaderPlace(this.position, this.at);
  final int position;

  /// ISO 8601 in UTC with milliseconds (see [readerStamp]).
  final String at;
}

/// Two known places in one document (this device's, the server's): the later
/// one wins.
ReaderPlace? newerPlace(ReaderPlace? a, ReaderPlace? b) {
  if (a == null || !_isIso(a.at)) return b != null && _isIso(b.at) ? b : a ?? b;
  if (b == null || !_isIso(b.at)) return a;
  final d = a.at.compareTo(b.at);
  if (d != 0) return d > 0 ? a : b;
  return a.position >= b.position ? a : b;
}

/// Offer "Catch me up": away for 20 hours or more, somewhere in the middle.
bool offerRecap({
  required String? lastReadAt,
  required String now,
  required double fraction,
}) {
  if (!_isIso(lastReadAt) || !_isIso(now)) return false;
  final away = DateTime.parse(now).difference(DateTime.parse(lastReadAt!));
  return away >= const Duration(hours: 20) &&
      fraction >= 0.05 &&
      fraction < 0.98;
}

// ---- text folding and search ------------------------------------------------------------------

final Map<int, String> _fold = {
  for (final e in kFoldGroups.entries)
    for (final r in e.value.runes) r: e.key,
};

/// Lower case, accents and ligatures undone, combining marks and soft hyphens
/// dropped, curly quotes and dashes made plain.
String foldText(String s) {
  final out = StringBuffer();
  for (final c in s.runes) {
    if (c < 0x80) {
      out.writeCharCode(c >= 0x41 && c <= 0x5a ? c + 32 : c);
      continue;
    }
    final mapped = _fold[c];
    if (mapped != null) {
      out.write(mapped);
      continue;
    }
    if ((c >= 0x0300 && c <= 0x036f) ||
        c == 0x00ad ||
        (c >= 0x200b && c <= 0x200d) ||
        c == 0xfeff) {
      continue;
    }
    if (c == 0x2018 || c == 0x2019 || c == 0x02bc) {
      out.write("'");
    } else if (c == 0x201c || c == 0x201d) {
      out.write('"');
    } else if (c >= 0x2010 && c <= 0x2015) {
      out.write('-');
    } else if ((c >= 0x391 && c <= 0x3a9) || (c >= 0x410 && c <= 0x42f)) {
      out.writeCharCode(c + 32);
    } else {
      out.writeCharCode(c);
    }
  }
  return out.toString();
}

const List<(int, int)> _punctuation = [
  (0x21, 0x2f), (0x3a, 0x40), (0x5b, 0x60), (0x7b, 0x7e), (0xa1, 0xa1), //
  (0xa7, 0xa7), (0xab, 0xab), (0xb6, 0xb7), (0xbb, 0xbb), (0xbf, 0xbf),
  (0x2010, 0x2027), (0x2030, 0x205e), (0x3001, 0x3003), (0x3008, 0x3011),
  (0x3014, 0x301f), (0xff01, 0xff0f), (0xff1a, 0xff20), (0xff3b, 0xff40),
  (0xff5b, 0xff65),
];

bool isPunctuation(int codeUnit) {
  for (final (from, to) in _punctuation) {
    if (codeUnit < from) return false;
    if (codeUnit <= to) return true;
  }
  return false;
}

/// A word as search compares it: folded, without punctuation at its ends.
String searchWord(String word) {
  final f = foldText(word);
  var a = 0;
  var b = f.length;
  while (a < b && isPunctuation(f.codeUnitAt(a))) {
    a += 1;
  }
  while (b > a && isPunctuation(f.codeUnitAt(b - 1))) {
    b -= 1;
  }
  return f.substring(a, b);
}

List<String> searchIndex(List<String> words) => [
  for (final w in words) searchWord(w),
];

// The same white space as JavaScript's \s, which the word streams split on.
final RegExp _space = RegExp(r'[\s\u00a0\ufeff]+');

/// What the person typed → comparable words.
List<String> searchQuery(String query) => [
  for (final w in (query.length > 200 ? query.substring(0, 200) : query).split(
    _space,
  ))
    if (searchWord(w).isNotEmpty) searchWord(w),
];

typedef WordRange = ({int start, int end});

/// Where a query occurs in a word stream: word ranges, both ends included.
List<WordRange> searchWords(
  List<String> index,
  List<String> query, {
  int limit = 200,
}) {
  final hits = <WordRange>[];
  if (query.isEmpty) return hits;
  final last = query.length - 1;
  for (var i = 0; i < index.length && hits.length < limit; i++) {
    final w = index[i];
    if (w.isEmpty) continue;
    if (last == 0) {
      if (w.contains(query[0])) hits.add((start: i, end: i));
      continue;
    }
    if (!w.endsWith(query[0])) continue;
    var j = i;
    var k = 1;
    for (; k <= last; k++) {
      do {
        j += 1;
      } while (j < index.length && index[j].isEmpty);
      if (j >= index.length ||
          !(k == last ? index[j].startsWith(query[k]) : index[j] == query[k])) {
        break;
      }
    }
    if (k > last) {
      hits.add((start: i, end: j));
      i = j;
    }
  }
  return hits;
}

/// The words around a hit.
({String before, String match, String after}) searchSnippet(
  List<String> words,
  int start,
  int end, {
  int radius = 8,
}) {
  final s = _clamp(start, 0, math.max(0, words.length - 1));
  final e = _clamp(end, s, math.max(0, words.length - 1));
  final from = math.max(0, s - radius);
  final to = math.min(words.length, e + 1 + radius);
  String join(int a, int b) =>
      a < b ? words.sublist(a, math.min(b, words.length)).join(' ') : '';
  return (
    before: (from > 0 ? '… ' : '') + join(from, s),
    match: join(s, e + 1),
    after: join(e + 1, to) + (to < words.length ? ' …' : ''),
  );
}

// ---- bookmarks, highlights, notes ----------------------------------------------------------------

class HighlightColour {
  const HighlightColour(
    this.name,
    this.label,
    this.light,
    this.dark,
    this.underline,
    this.ink,
    this.inkDark,
  );

  final String name;
  final String label;

  /// The fill on a light and on a dark page.
  final String light;
  final String dark;

  /// solid | dotted | dashed | double: tells the four apart without colour.
  final String underline;
  final String ink;
  final String inkDark;
}

const List<HighlightColour> kHighlights = [
  HighlightColour(
    'yellow',
    'Yellow',
    '#FFE58F',
    '#5C4B0E',
    'solid',
    '#8A6A00',
    '#FFD84D',
  ),
  HighlightColour(
    'green',
    'Green',
    '#BFE9BE',
    '#1E4F2D',
    'dotted',
    '#1F6B33',
    '#7DDC92',
  ),
  HighlightColour(
    'blue',
    'Blue',
    '#C2DEFF',
    '#1D4270',
    'dashed',
    '#1B5EA8',
    '#8CC2FF',
  ),
  HighlightColour(
    'pink',
    'Pink',
    '#FFCBDD',
    '#5E2743',
    'double',
    '#A3285F',
    '#FF9CC4',
  ),
];

/// A stored colour → one of the four names. Older apps stored a hex value:
/// the nearest hue wins.
String highlightName(Object? value) {
  final v = (value ?? '').toString().trim().toLowerCase();
  if (kHighlights.any((h) => h.name == v)) return v;
  final m = RegExp(r'^#?([0-9a-f]{6})$').firstMatch(v);
  if (m == null) return 'yellow';
  final n = int.parse(m.group(1)!, radix: 16);
  final r = (n >> 16) / 255;
  final g = ((n >> 8) & 255) / 255;
  final b = (n & 255) / 255;
  final top = math.max(r, math.max(g, b));
  final d = top - math.min(r, math.min(g, b));
  if (d < 0.04) return 'yellow';
  double h;
  if (top == r) {
    h = ((g - b) / d + 6) % 6;
  } else if (top == g) {
    h = (b - r) / d + 2;
  } else {
    h = (r - g) / d + 4;
  }
  h *= 60;
  if (h < 20 || h >= 290) return 'pink';
  if (h < 75) return 'yellow';
  if (h < 170) return 'green';
  return 'blue';
}

final RegExp _id = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final RegExp _controls = RegExp(
  '[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]',
);

String _cleanText(Object? s, int max) {
  if (s is! String) return '';
  var t = s.replaceAll(_controls, '').trim();
  if (t.length > max) t = t.substring(0, max);
  // never half a character (an emoji cut in two)
  if (t.isNotEmpty) {
    final c = t.codeUnitAt(t.length - 1);
    if (c >= 0xd800 && c <= 0xdbff) t = t.substring(0, t.length - 1);
  }
  return t;
}

/// One bookmark or highlight, as every client and the server keep it.
/// [wordStart] and [wordEnd] are positions, both included. A deleted one
/// keeps only its id, kind and stamps.
class Annotation {
  const Annotation({
    required this.id,
    required this.kind,
    required this.wordStart,
    required this.wordEnd,
    required this.color,
    required this.excerpt,
    required this.note,
    required this.page,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
  });

  final String id;

  /// highlight | bookmark
  final String kind;
  final int wordStart;
  final int wordEnd;
  final String? color;
  final String excerpt;
  final String note;
  final String? page;
  final String createdAt;
  final String updatedAt;
  final String? deletedAt;

  bool get isDeleted => deletedAt != null;
  bool get isBookmark => kind == 'bookmark';
  bool get isHighlight => kind == 'highlight';

  /// Anything from outside → a valid annotation, or null.
  static Annotation? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] ?? '').toString();
    if (!_id.hasMatch(id)) return null;
    final kind = raw['kind'];
    if (kind != 'bookmark' && kind != 'highlight') return null;
    final createdAt = _isIso(raw['createdAt'])
        ? raw['createdAt'] as String
        : null;
    final updatedAt = _isIso(raw['updatedAt'])
        ? raw['updatedAt'] as String
        : createdAt;
    if (updatedAt == null) return null;
    if (_isIso(raw['deletedAt'])) {
      return Annotation(
        id: id,
        kind: kind as String,
        wordStart: 0,
        wordEnd: 0,
        color: null,
        excerpt: '',
        note: '',
        page: null,
        createdAt: createdAt ?? updatedAt,
        updatedAt: updatedAt,
        deletedAt: raw['deletedAt'] as String,
      );
    }
    int? whole(Object? v) =>
        v is num &&
            v.isFinite &&
            v == v.floorToDouble() &&
            v >= 0 &&
            v <= 9007199254740991
        ? v.toInt()
        : null;
    final start = whole(raw['wordStart']);
    if (start == null) return null;
    final end = kind == 'bookmark'
        ? start
        : math.max(start, whole(raw['wordEnd']) ?? start);
    final p = raw['page'];
    final page = p is num && p.isFinite ? '${p.floor()}' : _cleanText(p, 20);
    return Annotation(
      id: id,
      kind: kind as String,
      wordStart: start,
      wordEnd: end,
      color: kind == 'highlight' ? highlightName(raw['color']) : null,
      excerpt: _cleanText(raw['excerpt'], kMaxExcerpt),
      note: kind == 'highlight' ? _cleanText(raw['note'], kMaxNote) : '',
      page: page.isEmpty ? null : page,
      createdAt: createdAt ?? updatedAt,
      updatedAt: updatedAt,
      deletedAt: null,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'wordStart': wordStart,
    'wordEnd': wordEnd,
    'color': color,
    'excerpt': excerpt,
    'note': note,
    'page': page,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'deletedAt': deletedAt,
  };

  String get _stamp => deletedAt != null && deletedAt!.compareTo(updatedAt) > 0
      ? deletedAt!
      : updatedAt;

  Annotation _tombstone(String now) {
    final at = laterStamp(now, _stamp);
    return Annotation(
      id: id,
      kind: kind,
      wordStart: 0,
      wordEnd: 0,
      color: null,
      excerpt: '',
      note: '',
      page: null,
      createdAt: createdAt,
      updatedAt: at,
      deletedAt: at,
    );
  }
}

/// A time as the annotations store it.
String readerStamp(DateTime t) {
  final u = DateTime.fromMillisecondsSinceEpoch(
    t.millisecondsSinceEpoch,
    isUtc: true,
  );
  return u.toIso8601String();
}

/// A change stamp that beats the one it replaces, whatever this device's
/// clock says.
String laterStamp(String now, String? previous) {
  if (previous == null || now.compareTo(previous) > 0) return now;
  return readerStamp(
    DateTime.parse(previous).add(const Duration(milliseconds: 1)),
  );
}

int _compareContent(Annotation a, Annotation b) {
  final x = a.toJson();
  final y = b.toJson();
  for (final key in const [
    'kind',
    'wordStart',
    'wordEnd',
    'color',
    'excerpt',
    'note',
    'page',
    'createdAt',
  ]) {
    final p = x[key] ?? '';
    final q = y[key] ?? '';
    if (p == q) continue;
    return (p is int && q is int ? p.compareTo(q) : '$p'.compareTo('$q')) > 0
        ? 1
        : -1;
  }
  return 0;
}

/// Which copy of one annotation wins: the later change; at the same moment a
/// deletion, then a fixed order.
Annotation newerAnnotation(Annotation a, Annotation b) {
  final d = a._stamp.compareTo(b._stamp);
  if (d != 0) return d > 0 ? a : b;
  if (a.isDeleted != b.isDeleted) return a.isDeleted ? a : b;
  return _compareContent(a, b) >= 0 ? a : b;
}

List<Annotation> sortAnnotations(Iterable<Annotation> items) =>
    [...items]..sort((a, b) {
      if (a.wordStart != b.wordStart) return a.wordStart - b.wordStart;
      if (a.wordEnd != b.wordEnd) return a.wordEnd - b.wordEnd;
      return a.id.compareTo(b.id);
    });

/// Union by id. The order of the arguments never changes the result.
List<Annotation> mergeAnnotations(
  Iterable<Annotation> a,
  Iterable<Annotation> b,
) {
  final byId = <String, Annotation>{};
  for (final item in a.followedBy(b)) {
    final prev = byId[item.id];
    byId[item.id] = prev == null ? item : newerAnnotation(prev, item);
  }
  return sortAnnotations(byId.values);
}

List<Annotation> liveAnnotations(Iterable<Annotation> items) => [
  for (final a in items)
    if (!a.isDeleted) a,
];

/// Highlight a range (positions, in either order). Highlights never overlap:
/// highlighting over existing ones joins them into one, in the new colour,
/// and keeps their notes. [excerptOf] gives the words of a range.
({List<Annotation> items, String id}) addHighlight(
  List<Annotation> items, {
  required String id,
  required int wordStart,
  required int wordEnd,
  required String color,
  String note = '',
  String? page,
  required String now,
  required String Function(int start, int end) excerptOf,
}) {
  var start = math.min(wordStart, wordEnd);
  var end = math.max(wordStart, wordEnd);
  final touched = <Annotation>[];
  // Growing over one highlight can reach the next: repeat until stable.
  for (var grew = true; grew;) {
    grew = false;
    for (final a in items) {
      if (a.isDeleted || !a.isHighlight || touched.contains(a)) continue;
      if (a.wordStart ~/ kStride != start ~/ kStride) continue;
      if (a.wordStart > end || a.wordEnd < start) continue;
      touched.add(a);
      if (a.wordStart < start || a.wordEnd > end) grew = true;
      start = math.min(start, a.wordStart);
      end = math.max(end, a.wordEnd);
    }
  }
  final notes = <String>{
    for (final a in sortAnnotations(touched))
      if (a.note.isNotEmpty) a.note,
    if (note.isNotEmpty) note,
  };
  Annotation? keep;
  for (final a in touched) {
    final d = keep == null ? -1 : a.createdAt.compareTo(keep.createdAt);
    if (d < 0 || (d == 0 && a.id.compareTo(keep!.id) < 0)) keep = a;
  }
  final joined = Annotation.tryParse({
    'id': keep?.id ?? id,
    'kind': 'highlight',
    'wordStart': start,
    'wordEnd': end,
    'color': color,
    'excerpt': excerptOf(start, end),
    'note': notes.join('\n\n'),
    'page': keep != null && keep.wordStart == start ? keep.page ?? page : page,
    'createdAt': keep?.createdAt ?? now,
    'updatedAt': keep == null ? now : laterStamp(now, keep._stamp),
  })!;
  return (
    items: sortAnnotations([
      for (final a in items)
        if (!identical(a, keep)) touched.contains(a) ? a._tombstone(now) : a,
      joined,
    ]),
    id: joined.id,
  );
}

/// Change a highlight's colour or note.
List<Annotation> editAnnotation(
  List<Annotation> items,
  String id, {
  String? color,
  String? note,
  required String now,
}) => sortAnnotations([
  for (final a in items)
    a.id == id && !a.isDeleted
        ? Annotation.tryParse({
            ...a.toJson(),
            'color': ?color,
            'note': ?note,
            'updatedAt': laterStamp(now, a._stamp),
          })!
        : a,
]);

List<Annotation> deleteAnnotation(
  List<Annotation> items,
  String id, {
  required String now,
}) => [
  for (final a in items) a.id == id && !a.isDeleted ? a._tombstone(now) : a,
];

/// The bookmarks on what is in view (positions, both ends included).
List<Annotation> bookmarksIn(List<Annotation> items, int start, int end) => [
  for (final a in items)
    if (!a.isDeleted &&
        a.isBookmark &&
        a.wordStart >= start &&
        a.wordStart <= end)
      a,
];

/// Bookmark the page in view, or take its bookmarks off.
({List<Annotation> items, bool added}) toggleBookmark(
  List<Annotation> items, {
  required String id,
  required int start,
  required int end,
  String excerpt = '',
  String? page,
  required String now,
}) {
  final on = bookmarksIn(items, start, end);
  if (on.isNotEmpty) {
    return (
      items: [for (final a in items) on.contains(a) ? a._tombstone(now) : a],
      added: false,
    );
  }
  final added = Annotation.tryParse({
    'id': id,
    'kind': 'bookmark',
    'wordStart': start,
    'wordEnd': start,
    'excerpt': excerpt,
    'page': page,
    'createdAt': now,
    'updatedAt': now,
  })!;
  return (items: sortAnnotations([...items, added]), added: true);
}

/// Where a highlight is now. Word numbers can shift when a document is
/// processed again: its words are checked and, if they moved, looked for; the
/// nearest place that matches wins. Null = its words are gone.
({int start, int end, bool moved})? reanchor(
  List<String> words, {
  required int start,
  required int end,
  required String excerpt,
}) {
  final want = [
    for (final w in excerpt.split(_space))
      if (searchWord(w).isNotEmpty) searchWord(w),
  ].take(12).toList();
  final inside = start >= 0 && start < words.length;
  if (want.isEmpty) {
    return inside
        ? (start: start, end: math.min(end, words.length - 1), moved: false)
        : null;
  }
  bool matchesAt(int i) {
    var k = 0;
    for (var j = i; j < words.length && k < want.length; j++) {
      final w = searchWord(words[j]);
      if (w.isEmpty) continue;
      if (w != want[k]) return false;
      k += 1;
    }
    return k == want.length;
  }

  bool startsWord(int i) =>
      i >= 0 && i < words.length && searchWord(words[i]) == want[0];
  if (inside && matchesAt(start)) {
    return (start: start, end: math.min(end, words.length - 1), moved: false);
  }
  // From the nearest word there is (the document may have become shorter).
  final from = _clamp(start, 0, words.length - 1);
  for (var d = 0; from - d >= 0 || from + d < words.length; d++) {
    for (final i in [from - d, from + d]) {
      if (startsWord(i) && matchesAt(i)) {
        return (
          start: i,
          end: math.min(i + (end - start), words.length - 1),
          moved: true,
        );
      }
    }
  }
  return null;
}

// ---- how the page looks -----------------------------------------------------------------------------

/// How warm the page is at a time of day, 0…1 (minutes since midnight,
/// local): nothing until 18:30, full from 22:00 to 05:30, gone by 07:30.
double nightWarmth(int minutes) {
  final m = ((minutes % 1440) + 1440) % 1440;
  if (m >= 1320 || m < 330) return 1;
  if (m >= 1110) return (m - 1110) / 210;
  if (m < 450) return (450 - m) / 120;
  return 0;
}

double pageWarmth(String setting, int minutes) {
  if (setting == 'always') return 1;
  return setting == 'evening' ? nightWarmth(minutes) : 0;
}

/// A page or text colour (`#RRGGBB`) with the blue taken down.
String warmColor(String hex, double warmth) {
  final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(hex);
  if (m == null) return hex;
  final w = warmth.isFinite ? warmth.clamp(0.0, 1.0) : 0.0;
  final n = int.parse(m.group(1)!, radix: 16);
  String ch(int v, double f) =>
      (v * f + 0.5).floor().toRadixString(16).padLeft(2, '0');
  return '#${ch(n >> 16, 1)}${ch((n >> 8) & 255, 1 - 0.09 * w)}${ch(n & 255, 1 - 0.3 * w)}'
      .toUpperCase();
}

class PageColour {
  const PageColour(
    this.name,
    this.label, {
    this.dark,
    this.background,
    this.text,
    this.dim,
  });
  final String name;
  final String label;

  /// Null for "theme": the skin's own surface decides.
  final bool? dark;
  final String? background;
  final String? text;
  final String? dim;
}

const List<PageColour> kPageColours = [
  PageColour('theme', 'Match the skin'),
  PageColour(
    'paper',
    'Paper',
    dark: false,
    background: '#FAFAF7',
    text: '#1A1A1A',
    dim: '#505058',
  ),
  PageColour(
    'sepia',
    'Sepia',
    dark: false,
    background: '#F3EBDD',
    text: '#2A2418',
    dim: '#5A4E35',
  ),
  PageColour(
    'dusk',
    'Dusk',
    dark: true,
    background: '#1A1614',
    text: '#F4EEE9',
    dim: '#CFC5BD',
  ),
  PageColour(
    'night',
    'Night',
    dark: true,
    background: '#0E0E0E',
    text: '#E4E2E1',
    dim: '#D0C6C8',
  ),
];

const Map<String, List<String>> kReaderChoices = {
  'font': ['skin', 'book', 'atkinson', 'inter', 'serif', 'mono', 'dyslexic'],
  'align': ['left', 'justify'],
  'margins': ['normal', 'narrow', 'wide'],
  'layout': ['auto', 'one', 'two', 'scroll'],
  'page': ['theme', 'paper', 'sepia', 'dusk', 'night'],
  'warmth': ['off', 'evening', 'always'],
  'highlight': ['word', 'sentence', 'both', 'none'],
  'turn': ['slide', 'fade', 'none'],
  'status': kStatusModes,
};

const Map<String, ({double min, double max, double step})> kReaderRanges = {
  'size': (min: 14, max: 40, step: 1),
  'lineHeight': (min: 1.2, max: 2.4, step: 0.1),
  'letterSpacing': (min: 0, max: 0.12, step: 0.02),
};

double _stepped(Object? v, String key, double d) {
  if (v is! num || !v.isFinite) return d;
  final r = kReaderRanges[key]!;
  final near = (v / r.step + 0.5).floor() * r.step;
  return (near.clamp(r.min, r.max) * 100 + 0.5).floor() / 100;
}

/// How the reader looks and behaves on this device.
class ReaderSettings {
  const ReaderSettings({
    this.font = 'skin',
    this.size = 20,
    this.lineHeight = 1.6,
    this.letterSpacing = 0,
    this.align = 'left',
    this.margins = 'normal',
    this.layout = 'auto',
    this.page = 'theme',
    this.warmth = 'off',
    this.highlight = 'word',
    this.ruler = false,
    this.turn = 'slide',
    this.status = 'page',
    this.follow = true,
    this.volumeKeys = false,
  });

  /// Whatever was stored → complete, valid settings.
  factory ReaderSettings.fromJson(Object? raw) {
    final o = raw is Map ? raw : const <String, Object?>{};
    const d = ReaderSettings();
    final defaults = d.toJson();
    String pick(String key) => kReaderChoices[key]!.contains(o[key])
        ? o[key]! as String
        : defaults[key]! as String;
    bool flag(String key) =>
        o[key] is bool ? o[key]! as bool : defaults[key]! as bool;
    return ReaderSettings(
      font: pick('font'),
      size: _stepped(o['size'], 'size', d.size),
      lineHeight: _stepped(o['lineHeight'], 'lineHeight', d.lineHeight),
      letterSpacing: _stepped(
        o['letterSpacing'],
        'letterSpacing',
        d.letterSpacing,
      ),
      align: pick('align'),
      margins: pick('margins'),
      layout: pick('layout'),
      page: pick('page'),
      warmth: pick('warmth'),
      highlight: pick('highlight'),
      ruler: flag('ruler'),
      turn: pick('turn'),
      status: pick('status'),
      follow: flag('follow'),
      volumeKeys: flag('volumeKeys'),
    );
  }

  final String font;
  final double size;
  final double lineHeight;

  /// em
  final double letterSpacing;
  final String align;
  final String margins;
  final String layout;
  final String page;
  final String warmth;
  final String highlight;
  final bool ruler;
  final String turn;
  final String status;

  /// Turn the pages with the voice.
  final bool follow;
  final bool volumeKeys;

  /// em; grows with the letter spacing (0.12 letters → 0.16 words).
  double get wordSpacing => readerWordSpacing(letterSpacing);

  ReaderSettings patch(Map<String, Object?> change) =>
      ReaderSettings.fromJson({...toJson(), ...change});

  Map<String, Object?> toJson() => {
    'font': font,
    'size': size,
    'lineHeight': lineHeight,
    'letterSpacing': letterSpacing,
    'align': align,
    'margins': margins,
    'layout': layout,
    'page': page,
    'warmth': warmth,
    'highlight': highlight,
    'ruler': ruler,
    'turn': turn,
    'status': status,
    'follow': follow,
    'volumeKeys': volumeKeys,
  };
}

double readerWordSpacing(double letterSpacing) =>
    (math.max(0, letterSpacing) * (4 / 3) * 1000 + 0.5).floor() / 1000;

/// Columns and margins for a page area; the rule is explained in
/// packages/reader (pageLayout).
class ReaderPageLayout {
  const ReaderPageLayout({
    required this.scroll,
    required this.columns,
    required this.columnWidth,
    required this.gap,
    required this.margin,
  });

  factory ReaderPageLayout.of({
    required double width,
    required double height,
    required double size,
    String margins = 'normal',
    String layout = 'auto',
  }) {
    final (share, least, measureEm) = switch (margins) {
      'narrow' => (0.04, 16, 40),
      'wide' => (0.1, 36, 27),
      _ => (0.065, 24, 34),
    };
    int round(double v) => (v + 0.5).floor();
    final w = math.max(120, width.floor());
    final min = math.min(math.max(least, round(w * share)), (w * 0.2).floor());
    final scroll = layout == 'scroll';
    final gap = math.max(40, round(size * 2.4));
    final measure = round(size * measureEm);
    final half = ((w - 2 * min - gap) / 2).floor();
    final wide = switch (layout) {
      'two' => half >= size * 12,
      'auto' => w > height && w >= 840 && half >= size * 21,
      _ => false,
    };
    final columns = !scroll && wide ? 2 : 1;
    final room = columns == 2 ? half : w - 2 * min;
    final columnWidth = math.min(room, measure);
    final used = columns * columnWidth + (columns - 1) * gap;
    return ReaderPageLayout(
      scroll: scroll,
      columns: columns,
      columnWidth: columnWidth,
      gap: gap,
      margin: ((w - used) / 2).floor(),
    );
  }

  final bool scroll;
  final int columns;
  final int columnWidth;
  final int gap;

  /// The space left and right of the text.
  final int margin;
}

// ---- notes, taken out ----------------------------------------------------------------------------------

/// Highlights, notes and bookmarks as Markdown, in reading order.
String annotationsMarkdown({
  required String title,
  String author = '',
  required List<Annotation> items,
  String Function(Annotation a)? chapterOf,
}) {
  String oneLine(String? s) => (s ?? '').replaceAll(_space, ' ').trim();
  final lines = <String>[
    '# ${oneLine(title).isEmpty ? 'Untitled' : oneLine(title)}',
  ];
  if (oneLine(author).isNotEmpty) lines.addAll(['', oneLine(author)]);
  String? chapter;
  for (final a in sortAnnotations(liveAnnotations(items))) {
    final c = oneLine(chapterOf?.call(a));
    if (c != chapter) {
      chapter = c;
      if (c.isNotEmpty) lines.addAll(['', '## $c']);
    }
    final page = a.page == null ? '' : ' (page ${a.page})';
    if (a.isBookmark) {
      lines.addAll([
        '',
        '- Bookmark$page${a.excerpt.isEmpty ? '' : ': ${oneLine(a.excerpt)}'}',
      ]);
      continue;
    }
    final label = kHighlights.firstWhere((h) => h.name == a.color).label;
    lines.addAll(['', '> ${oneLine(a.excerpt)}', '', '$label$page']);
    if (a.note.isNotEmpty) lines.addAll(['', ...a.note.split('\n')]);
  }
  return '${lines.join('\n')}\n';
}
