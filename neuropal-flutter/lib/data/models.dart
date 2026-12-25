// Plain data classes for what the server returns (BRAIN.md §4). Each
// `fromJson` is forgiving: missing fields get safe defaults, so an older or
// newer server never crashes the app.

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
double _num(Object? v, [double fallback = 0]) =>
    v is num && v.isFinite ? v.toDouble() : fallback;
int? _int(Object? v) => v is num && v.isFinite ? v.toInt() : null;
List<Map<String, Object?>> _rows(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) e.cast<String, Object?>(),
];
List<String> _strings(Object? v) => [
  if (v is List)
    for (final e in v)
      if (_str(e) != null) (e! as String).trim(),
];

/// The states a document moves through while the server prepares it.
const Set<String> kProcessingStatuses = {
  'pending',
  'parsing',
  'chunking',
  'embedding',
};

/// One document of the library (`GET /api/documents`, `/api/documents/:id`).
class DocumentSummary {
  const DocumentSummary({
    required this.id,
    required this.title,
    this.status = 'ready',
    this.subtitle,
    this.type = 'txt',
    this.authors = const [],
    this.ingestProgress = 0,
    this.ingestStage,
    this.ingestError,
    this.ingestFinishedAt,
    this.readingProgress = 0,
    this.lastReadAt,
    this.finishedAt,
    this.pageCount,
    this.wordCount,
    this.createdAt,
    this.hasCover = false,
    this.sizeBytes,
  });

  factory DocumentSummary.fromJson(Map<String, Object?> json) {
    final meta = json['meta'];
    final file = json['file'];
    return DocumentSummary(
      id: _str(json['_id']) ?? _str(json['id']) ?? '',
      title: _str(json['title'])?.trim() ?? 'Untitled',
      subtitle: _str(json['subtitle']),
      type: _str(json['type']) ?? 'txt',
      status: _str(json['status']) ?? 'pending',
      authors: meta is Map ? _strings(meta['authors']) : const [],
      ingestProgress: _num(json['progress']).clamp(0, 1),
      ingestStage: _str(json['ingestStage']),
      ingestError: _str(json['ingestError']),
      ingestFinishedAt: _str(json['ingestFinishedAt']),
      readingProgress: _num(json['readingProgress']).clamp(0, 1),
      lastReadAt: _str(json['lastReadAt']),
      finishedAt: _str(json['finishedAt']),
      pageCount: _int(json['pageCount']),
      wordCount: _int(json['wordCount']),
      createdAt: _str(json['createdAt']),
      hasCover: json['hasCover'] == true,
      sizeBytes: file is Map ? _int(file['sizeBytes']) : null,
    );
  }

  final String id;
  final String title;
  final String? subtitle;

  /// pdf | epub | docx | pptx | md | txt | djvu | arxiv | web.
  final String type;

  /// pending | parsing | chunking | embedding | ready | failed.
  final String status;
  final List<String> authors;

  /// How far the server got preparing it, 0–1.
  final double ingestProgress;
  final String? ingestStage;
  final String? ingestError;

  /// Changes when the text does (a note edited, processed again).
  final String? ingestFinishedAt;

  /// How far the person has read, 0–1.
  final double readingProgress;

  /// ISO 8601, like every time here.
  final String? lastReadAt;
  final String? finishedAt;
  final int? pageCount;
  final int? wordCount;
  final String? createdAt;

  /// The server has a picture of its cover.
  final bool hasCover;
  final int? sizeBytes;

  bool get isEpub => type == 'epub';
  bool get isReady => status == 'ready';
  bool get isFailed => status == 'failed';
  bool get isProcessing => kProcessingStatuses.contains(status);
  bool get isFinished => finishedAt != null || readingProgress >= 0.995;

  /// The pages can be looked at as they were printed.
  bool get hasPages => type == 'pdf' || type == 'arxiv';
  String get author => authors.join(', ');

  DocumentSummary copyWith({
    String? title,
    double? readingProgress,
    String? lastReadAt,
    ({String? at})? finished,
  }) => DocumentSummary(
    id: id,
    title: title ?? this.title,
    status: status,
    subtitle: subtitle,
    type: type,
    authors: authors,
    ingestProgress: ingestProgress,
    ingestStage: ingestStage,
    ingestError: ingestError,
    ingestFinishedAt: ingestFinishedAt,
    readingProgress: readingProgress ?? this.readingProgress,
    lastReadAt: lastReadAt ?? this.lastReadAt,
    finishedAt: finished == null ? finishedAt : finished.at,
    pageCount: pageCount,
    wordCount: wordCount,
    createdAt: createdAt,
    hasCover: hasCover,
    sizeBytes: sizeBytes,
  );

  Map<String, Object?> toJson() => {
    '_id': id,
    'title': title,
    'subtitle': subtitle,
    'type': type,
    'status': status,
    'meta': {'authors': authors},
    'progress': ingestProgress,
    'ingestStage': ingestStage,
    'ingestError': ingestError,
    'ingestFinishedAt': ingestFinishedAt,
    'readingProgress': readingProgress,
    'lastReadAt': lastReadAt,
    'finishedAt': finishedAt,
    'pageCount': pageCount,
    'wordCount': wordCount,
    'createdAt': createdAt,
    'hasCover': hasCover,
    'file': {'sizeBytes': sizeBytes},
  };
}

/// An entry of a book's contents. [chapter] is null when it points nowhere.
class BookEntry {
  const BookEntry({
    required this.title,
    required this.chapter,
    required this.word,
    this.children = const [],
  });

  factory BookEntry.fromJson(Map<String, Object?> json) => BookEntry(
    title: _str(json['title'])?.trim() ?? 'Untitled',
    chapter: _int(json['chapter']),
    word: _int(json['word']) ?? 0,
    children: [
      for (final c in _rows(json['children'])) BookEntry.fromJson(c),
    ],
  );

  final String title;
  final int? chapter;
  final int word;
  final List<BookEntry> children;
}

/// `GET /api/documents/:id/epub-manifest`: a book's chapters, contents and
/// printed pages.
class BookManifest {
  const BookManifest({
    required this.spine,
    this.toc = const [],
    this.pages = const [],
    this.authors = const [],
    this.language,
    this.raw = const {},
  });

  factory BookManifest.fromJson(Map<String, Object?> json) {
    final meta = json['meta'];
    return BookManifest(
      raw: json,
      spine: [
        for (final s in _rows(json['spine']))
          (
            href: '${s['href'] ?? ''}',
            title: _str(s['title']),
            words: _int(s['words']) ?? 0,
          ),
      ],
      toc: [for (final e in _rows(json['toc'])) BookEntry.fromJson(e)],
      pages: [
        for (final p in _rows(json['pageList']))
          if (_int(p['chapter']) != null && p['page'] != null)
            (
              label: '${p['page']}',
              chapter: _int(p['chapter'])!,
              word: _int(p['word']) ?? 0,
            ),
      ],
      authors: meta is Map ? _strings(meta['authors']) : const [],
      language: meta is Map ? _str(meta['language']) : null,
    );
  }

  final List<({String href, String? title, int words})> spine;
  final List<BookEntry> toc;
  final List<({String label, int chapter, int word})> pages;
  final List<String> authors;
  final String? language;

  /// The answer as it came, for the copy on this phone.
  final Map<String, Object?> raw;
}

/// A source passage an answer was built from.
class Citation {
  const Citation({required this.excerpt, this.page, this.section});

  factory Citation.fromJson(Map<String, Object?> json) => Citation(
    excerpt: _str(json['excerpt'])?.trim() ?? '',
    page: _int(json['page']),
    section: _str(json['sectionHeading']),
  );

  final String excerpt;

  /// Real page number, or null when the server knew no pages.
  final int? page;
  final String? section;
}

/// `POST /api/documents/:id/query` → an answer and its sources.
class AskAnswer {
  const AskAnswer({
    required this.answer,
    this.citations = const [],
    this.crisis = false,
  });

  factory AskAnswer.fromJson(Map<String, Object?> json) => AskAnswer(
    answer: _str(json['answer']) ?? '',
    citations: [
      for (final c in _rows(json['citations'])) Citation.fromJson(c),
    ],
    crisis: json['crisis'] == true,
  );

  /// Markdown.
  final String answer;
  final List<Citation> citations;

  /// The question was about the person: the server's careful reply.
  final bool crisis;
}

/// One line of an earlier conversation about a document.
typedef ChatLine = ({bool question, AskAnswer answer});

typedef Flashcard = ({String front, String back});

/// Cards with two sides that say something; the server makes 40 at most.
List<Flashcard> flashcardsFrom(Object? json) => [
  for (final c in _rows(json))
    if ((_str(c['front'])?.trim() ?? '').isNotEmpty &&
        (_str(c['back'])?.trim() ?? '').isNotEmpty)
      (front: _str(c['front'])!.trim(), back: _str(c['back'])!.trim()),
].take(40).toList();

/// `POST /api/documents/:id/recap`: what came before a place.
class Recap {
  const Recap({required this.where, required this.points, required this.terms});

  factory Recap.fromJson(Map<String, Object?> json) => Recap(
    where: _str(json['where']) ?? '',
    points: _strings(json['points']),
    terms: [
      for (final t in _rows(json['terms']))
        if (_str(t['term']) != null)
          (term: _str(t['term'])!, meaning: _str(t['meaning']) ?? ''),
    ],
  );

  final String where;
  final List<String> points;
  final List<({String term, String meaning})> terms;
}

typedef BookHit = ({
  int chapter,
  int start,
  int end,
  String before,
  String match,
  String after,
});

/// `GET /api/documents/:id/epub-search`, word numbers within the chapter.
class BookHits {
  const BookHits({required this.hits, required this.more});

  factory BookHits.fromJson(Map<String, Object?> json) => BookHits(
    hits: [
      for (final h in _rows(json['hits']))
        (
          chapter: _int(h['chapter']) ?? 0,
          start: _int(h['start']) ?? 0,
          end: _int(h['end']) ?? 0,
          before: _str(h['before']) ?? '',
          match: _str(h['match']) ?? '',
          after: _str(h['after']) ?? '',
        ),
    ],
    more: json['more'] == true,
  );

  final List<BookHit> hits;
  final bool more;
}
