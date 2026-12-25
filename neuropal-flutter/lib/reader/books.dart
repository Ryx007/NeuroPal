// A document as the reader uses it: chapters for the reading page, words for
// the voice, contents, pages, search. Two kinds behind one shape:
//   TextBook   PDF, arXiv, Word, Markdown, plain text: all words are here
//   EpubBook   the publisher's own chapters; the page that shows one counts
//              its words, and reader_epub.dart counts those nobody looks at

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../data/backend.dart';
import '../data/document_source.dart';
import '../data/models.dart';
import '../data/shelf.dart';
import 'book_files.dart';
import 'core/reader_core.dart';
import 'core/reader_epub.dart';
import 'core/reader_text.dart';

/// A line of the contents. [position] is null when it points nowhere.
typedef ContentsRow = ({String title, int depth, int? position, String page});

typedef SearchHit = ({
  int start,
  int end,
  String before,
  String match,
  String after,
});
typedef SearchHits = ({List<SearchHit> hits, bool more});

/// Words the voice can read: all of a text document, or one chapter of a
/// book.
class WordStream {
  const WordStream({
    required this.words,
    required this.speech,
    required this.ends,
    required this.paraOf,
    required this.start,
  });

  final List<String> words;

  /// What is said for each word; "" for a picture or a note number.
  final List<String> speech;

  /// 1 where a word ends a sentence.
  final Uint8List ends;
  final List<int> paraOf;

  /// The position of the first word.
  final int start;

  WordStream withSpeech(List<String> speech) => WordStream(
    words: words,
    speech: speech,
    ends: ends,
    paraOf: paraOf,
    start: start,
  );

  /// Is there anything to say from word [from] on?
  bool speaksFrom(int from) {
    for (var i = math.max(0, from); i < speech.length; i++) {
      if (speech[i].isNotEmpty) return true;
    }
    return false;
  }
}

/// A place in the reading page: a chapter of it, and a word in that.
typedef PagePlace = ({int part, int word});

abstract class Book {
  String get title;
  String get author;

  /// "en", "it", … of the document itself; "en" when it can't be told.
  String get lang;

  /// How many chapters the reading page is given.
  int get parts;
  ReaderTimeline get timeline;
  ReaderPages get pages;
  List<ContentsRow> get contents;
  bool get isEpub;

  /// The page should have what draws equations ready.
  bool get hasEquations => false;

  bool get rtl => const {'ar', 'he', 'fa', 'ur', 'yi'}.contains(lang);

  /// False: one stretch of text; "left in chapter" would mean nothing.
  bool get hasChapters => contents.length > 1;

  PagePlace locate(int position);
  int position(int part, int word);

  /// "" when the document has no chapters.
  String chapterTitle(int position);

  /// The command that gives the reading page a chapter.
  Future<Map<String, Object?>> chapter(int part);

  /// The words around a position; null = not counted yet.
  WordStream? stream(int position);

  /// The same, however long it takes.
  Future<WordStream> loadStream(int position);

  /// Whether the voice says "equation" for one.
  void sayEquations(bool on);

  /// A range as text, as far as its words are known.
  String excerpt(int start, int end);
  Future<SearchHits> search(String query);

  /// Where a quoted passage (one of Ask's sources) stands.
  Future<WordRange?> find(String excerpt);

  /// A position this book has: processed again, it may be shorter.
  int within(int position);

  int get lastPosition => timeline.positionAt(timeline.total - 1);

  /// How many words lie between two positions.
  int apart(int a, int b) =>
      (timeline.offsetOf(a) - timeline.offsetOf(b)).abs();
  String pageAt(int position) => pages.labelAt(position);
}

/// Three stretches of a quotation to look for: its start, its middle, and a
/// shorter start (a source can be cut in the middle of a word).
List<List<String>> _probes(String excerpt) {
  final q = searchQuery(
    excerpt.substring(0, math.min(600, excerpt.length)).replaceAll('…', ' '),
  ).take(60).toList();
  if (q.length < 3) return [if (q.isNotEmpty) q];
  List<String> cut(int from, int to) =>
      q.sublist(math.min(from, q.length), math.min(to, q.length));
  final mid = q.length ~/ 2;
  return [
    for (final p in [cut(0, 9), cut(mid, mid + 7), cut(1, 6)])
      if (p.length >= 3) p,
  ];
}

// ---- text ------------------------------------------------------------------------------

/// Bigger answers of `/text` are read on another isolate: the screen goes on.
const int _bigAnswer = 200 * 1024;

typedef _Shaped = ({TextDocument doc, String? lang});

_Shaped _shape(Uint8List answer) {
  final json = jsonDecode(utf8.decode(answer, allowMalformed: true));
  final doc = shapeText(
    TextSource.fromJson(json is Map ? json.cast() : const {}),
  );
  return (doc: doc, lang: detectLanguage(doc.words));
}

class TextBook extends Book {
  TextBook._(this._doc, this.title, this.author, this.lang, bool say)
    : timeline = ReaderTimeline(
        epub: false,
        chapterWords: _doc.chapterLengths,
      ) {
    pages = ReaderPages(
      timeline,
      anchors: [for (final a in _doc.anchors) ('${a.page}', a.position)],
      pageCount: _doc.pageCount,
    );
    contents = [
      for (final c in _doc.chapters)
        (
          title: c.title,
          depth: 0,
          position: c.start,
          page: pages.labelAt(c.start),
        ),
    ];
    _all = WordStream(
      words: _doc.words,
      speech: _doc.speech,
      ends: _doc.ends,
      paraOf: _doc.paraOf,
      start: 0,
    );
    if (!say) sayEquations(false);
  }

  /// From the answer of `/text`. Null when there is nothing to read in it.
  static Future<TextBook?> open(
    DocumentSummary doc,
    Uint8List answer, {
    required bool sayEquations,
  }) async {
    final shaped = answer.length > _bigAnswer
        ? await Isolate.run(() => _shape(answer))
        : _shape(answer);
    if (shaped.doc.words.isEmpty) return null;
    return TextBook._(
      shaped.doc,
      doc.title,
      doc.author,
      shaped.lang ?? 'en',
      sayEquations,
    );
  }

  final TextDocument _doc;
  @override
  final String title;
  @override
  final String author;
  @override
  final String lang;
  @override
  final ReaderTimeline timeline;
  @override
  late final ReaderPages pages;
  @override
  late final List<ContentsRow> contents;
  late WordStream _all;
  Future<List<String>>? _index;

  @override
  bool get isEpub => false;
  @override
  int get parts => _doc.parts.length;
  @override
  bool get hasEquations => _doc.equations.isNotEmpty;

  @override
  PagePlace locate(int position) {
    final part = _doc.partAt(position);
    return (part: part, word: math.max(0, position - _doc.parts[part].start));
  }

  @override
  int position(int part, int word) =>
      part >= 0 && part < parts ? _doc.parts[part].start + word : word;

  @override
  int within(int position) => position.clamp(0, timeline.total - 1);

  @override
  String chapterTitle(int position) {
    final c = _doc.chapterAt(position);
    return c < 0 ? '' : _doc.chapters[c].title;
  }

  @override
  Future<Map<String, Object?>> chapter(int part) async {
    final own = chapterTitle(_doc.parts[part].start);
    return {
      'type': 'chapter',
      'index': part,
      'kind': 'text',
      'title': own.isEmpty ? title : own,
      'lang': lang,
      'blocks': _doc.blocksOf(part),
    };
  }

  @override
  WordStream stream(int position) => _all;
  @override
  Future<WordStream> loadStream(int position) async => _all;

  @override
  void sayEquations(bool on) {
    final speech = [..._all.speech];
    for (final e in _doc.equations) {
      speech[e.word] = on ? 'equation' : '';
    }
    _all = _all.withSpeech(speech);
  }

  @override
  String excerpt(int start, int end) {
    final from = within(start);
    return _doc.words.sublist(from, math.max(from, within(end) + 1)).join(' ');
  }

  /// Every word as search compares it, made in slices so that nothing waits.
  Future<List<String>> _words() => _index ??= () async {
    final out = <String>[];
    for (final w in _doc.words) {
      out.add(searchWord(w));
      if (out.length % 4000 == 0) await Future<void>.delayed(Duration.zero);
    }
    return out;
  }();

  @override
  Future<SearchHits> search(String query) async {
    const most = 200;
    final found = searchWords(
      await _words(),
      searchQuery(query),
      limit: most + 1,
    );
    return (
      hits: [
        for (final h in found.take(most)) _hit(h.start, h.end),
      ],
      more: found.length > most,
    );
  }

  SearchHit _hit(int start, int end) {
    final s = searchSnippet(_doc.words, start, end);
    return (
      start: start,
      end: end,
      before: s.before,
      match: s.match,
      after: s.after,
    );
  }

  @override
  Future<WordRange?> find(String excerpt) async {
    final index = await _words();
    for (final p in _probes(excerpt)) {
      final hit = searchWords(index, p, limit: 1).firstOrNull;
      if (hit != null) return hit;
    }
    return null;
  }
}

// ---- EPUB ---------------------------------------------------------------------------------

/// A chapter of more words than this is no chapter.
const int _maxChapterWords = 400000;

class _Counted {
  _Counted(this.tokens, this.stream);
  ChapterTokens tokens;
  WordStream stream;
}

class EpubBook extends Book {
  EpubBook({
    required DocumentSummary doc,
    required this.manifest,
    required this.source,
    required this.shelf,
    required bool sayEquations,
  }) : id = doc.id,
       title = doc.title,
       author = (doc.authors.isEmpty ? manifest.authors : doc.authors).join(
         ', ',
       ),
       _say = sayEquations,
       timeline = ReaderTimeline(
         epub: true,
         chapterWords: [for (final s in manifest.spine) s.words],
       ) {
    final own = (manifest.language ?? '').toLowerCase().split(RegExp('[-_]'));
    lang = own.first.isEmpty ? 'en' : own.first;
    pages = ReaderPages(
      timeline,
      anchors: [
        for (final p in manifest.pages)
          (p.label, packPosition(p.chapter, p.word)),
      ],
    );
    final rows = <ContentsRow>[];
    void walk(List<BookEntry> entries, int depth) {
      for (final e in entries) {
        final chapter = e.chapter;
        final position = chapter == null ? null : packPosition(chapter, e.word);
        rows.add((
          title: e.title,
          depth: math.min(depth, 4),
          position: position,
          page: position == null ? '' : pages.labelAt(position),
        ));
        walk(e.children, depth + 1);
      }
    }

    walk(manifest.toc, 0);
    contents = rows.any((r) => r.position != null) || parts < 2
        ? rows
        : [
            for (var i = 0; i < parts; i++)
              (
                title: manifest.spine[i].title ?? 'Section ${i + 1}',
                depth: 0,
                position: packPosition(i, 0),
                page: pages.labelAt(packPosition(i, 0)),
              ),
          ];
    for (var i = 0; i < parts; i++) {
      _hrefs[manifest.spine[i].href] = i;
    }
  }

  final String id;
  final BookManifest manifest;
  final DocumentSource source;
  final Shelf? shelf;

  @override
  final String title;
  @override
  final String author;
  @override
  late final String lang;
  @override
  final ReaderTimeline timeline;
  @override
  late final ReaderPages pages;
  @override
  late final List<ContentsRow> contents;

  bool _say;
  final Map<String, int> _hrefs = {};
  final Map<int, _Counted> _counted = {};
  final Map<int, Future<String>> _texts = {};

  @override
  bool get isEpub => true;
  @override
  int get parts => manifest.spine.length;

  @override
  PagePlace locate(int position) {
    final p = unpackPosition(position);
    return (part: math.min(parts - 1, p.chapter), word: p.word);
  }

  @override
  int position(int part, int word) => packPosition(part, word);

  // (a page without words, like a cover, is a place too)
  @override
  int within(int position) {
    final p = locate(position);
    return packPosition(p.part, p.word);
  }

  @override
  String chapterTitle(int position) {
    var title = '';
    for (final c in contents) {
      final at = c.position;
      if (at != null && at <= position) title = c.title;
    }
    return title;
  }

  /// The chapter file, from this phone when it is saved here.
  Future<String> _text(int part) {
    final have = _texts[part];
    if (have != null) return have;
    final href = manifest.spine[part].href;
    final text = () async {
      final saved = await shelf?.bookFile(id, href);
      if (saved != null) {
        return withSavedFiles(
          href,
          utf8.decode(saved, allowMalformed: true),
          (path) async => shelf?.bookFile(id, path),
        );
      }
      final file = await source.getBookFile(id, href);
      return utf8.decode(file.bytes, allowMalformed: true);
    }();
    _texts[part] = text;
    text.then<void>(
      (_) {},
      // (not `=>`: the removed future is this one, with its error)
      onError: (_) {
        _texts.remove(part);
      },
    );
    if (_texts.length > 8) {
      _texts.removeWhere((k, _) => (k - part).abs() > 3);
    }
    return text;
  }

  @override
  Future<Map<String, Object?>> chapter(int part) async {
    final href = manifest.spine[part].href;
    final xhtml = await _text(part);
    // A saved chapter has its pictures inside: it doesn't wait for the pass.
    final ticket = await source
        .ticket(id)
        .timeout(const Duration(milliseconds: 1500), onTimeout: () => null)
        .catchError((_) => null, test: (e) => e is ApiException);
    final own = chapterTitle(packPosition(part, 0));
    return {
      'type': 'chapter',
      'index': part,
      'kind': 'epub',
      'xhtml': xhtml,
      'base': source.bookFolder(id, href, ticket),
      'lang': lang,
      'title': own.isEmpty ? 'Section ${part + 1}' : own,
    };
  }

  /// Somebody counted a chapter: the page, whose count rules, or
  /// [chapterTokens] while there was no page.
  void learn(int part, ChapterTokens t) {
    final n = t.words.length;
    if (n > _maxChapterWords || t.kinds.length != n || t.pids.length != n) {
      return;
    }
    final before = _counted[part];
    if (before != null && _same(before.tokens.words, t.words)) return;
    _counted[part] = _Counted(
      t,
      WordStream(
        words: t.words,
        speech: t.words,
        ends: sentenceEnds(t.words, t.pids, (i) => t.kinds[i] != 'w'),
        paraOf: t.pids,
        start: packPosition(part, 0),
      ),
    );
    _voice(part);
  }

  static bool _same(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Hidden text and note numbers: counted, not spoken.
  void hush(int part, List<(int, int)> ranges) {
    final c = _counted[part];
    if (c == null) return;
    c.tokens = ChapterTokens(
      words: c.tokens.words,
      kinds: c.tokens.kinds,
      pids: c.tokens.pids,
      glue: c.tokens.glue,
      quiet: ranges,
    );
    _voice(part);
  }

  @override
  void sayEquations(bool on) {
    _say = on;
    _counted.keys.forEach(_voice);
  }

  /// What is said for each word of a chapter.
  void _voice(int part) {
    final c = _counted[part]!;
    final t = c.tokens;
    final speech = [
      for (var i = 0; i < t.words.length; i++)
        switch (t.kinds[i]) {
          'w' => t.words[i],
          'eq' when _say => 'equation',
          _ => '',
        },
    ];
    for (final (from, to) in t.quiet) {
      for (var i = math.max(0, from); i <= to && i < speech.length; i++) {
        speech[i] = '';
      }
    }
    // "un" + "likely" are two words to count and one to say; the last first.
    for (final i in [...t.glue]..sort((a, b) => b - a)) {
      if (i <= 0 || i >= speech.length) continue;
      speech[i - 1] += speech[i];
      speech[i] = '';
    }
    c.stream = c.stream.withSpeech(speech);
  }

  @override
  WordStream? stream(int position) => _counted[locate(position).part]?.stream;

  @override
  Future<WordStream> loadStream(int position) async {
    final part = locate(position).part;
    final have = _counted[part];
    if (have != null) return have.stream;
    final tokens = chapterTokens(await _text(part));
    // (the page may have counted it meanwhile)
    if (_counted[part] == null) learn(part, tokens);
    return _counted[part]?.stream ??
        (throw const ApiException('This chapter couldn’t be read.'));
  }

  @override
  String excerpt(int start, int end) {
    final s = stream(start);
    if (s == null) return '';
    final from = (start - s.start).clamp(0, s.words.length);
    final to = (end - s.start + 1).clamp(from, s.words.length);
    return [
      for (final w in s.words.sublist(from, to))
        if (w != '[image]' && w != '[equation]') w,
    ].join(' ');
  }

  @override
  Future<SearchHits> search(String query) async {
    final found = await source.searchBook(id, query);
    return (
      hits: [
        for (final h in found.hits)
          (
            start: packPosition(h.chapter, h.start),
            end: packPosition(h.chapter, h.end),
            before: h.before,
            match: h.match,
            after: h.after,
          ),
      ],
      more: found.more,
    );
  }

  @override
  Future<WordRange?> find(String excerpt) async {
    for (final p in _probes(excerpt)) {
      final h = (await source.searchBook(id, p.join(' '))).hits.firstOrNull;
      if (h != null) {
        return (
          start: packPosition(h.chapter, h.start),
          end: packPosition(h.chapter, h.end),
        );
      }
    }
    return null;
  }

  /// A link in the book → a place in it, or null when it leads out of it.
  ({int part, String? anchor})? resolve(String href) {
    final uri = Uri.tryParse(href);
    if (uri == null) return null;
    final segments = uri.pathSegments;
    final doc = segments.indexOf(id);
    if (doc < 1 ||
        segments[doc - 1] != 'documents' ||
        segments.length < doc + 3 ||
        segments[doc + 1] != 'epub') {
      return null;
    }
    final from = segments[doc + 2] == 't' ? doc + 4 : doc + 2;
    if (from > segments.length) return null;
    final part = _hrefs[segments.sublist(from).join('/')];
    if (part == null) return null;
    final anchor = uri.fragment;
    return (part: part, anchor: anchor.isEmpty ? null : _decoded(anchor));
  }

  static String _decoded(String s) {
    try {
      return Uri.decodeComponent(s);
    } on ArgumentError {
      return s;
    }
  }
}
