// What the library says about a document, in words; which ones a filter
// shows, and in which order.

import '../data/models.dart';
import '../reader/core/reader_core.dart';
import '../reader/reader_session.dart' show failureWords;

typedef DocumentFacts = ({
  /// Why there is nothing to read.
  String? failed,

  /// "35 min left"; "Preparing 62%"; "Finished".
  String line,
});

DocumentFacts factsOf(DocumentSummary doc, int wpm) {
  final read = doc.readingProgress;
  final words = doc.wordCount ?? 0;
  final left = words > 0 ? durationText(words * (1 - read), wpm) : null;
  return (
    failed: doc.isFailed ? failureWords(doc) : null,
    line: doc.isProcessing
        ? 'Preparing ${percent(doc.ingestProgress)}'
        : doc.isFailed
        ? 'Not ready'
        : doc.isFinished
        ? 'Finished'
        : read > 0
        ? left == null
              ? '${percent(read)} read'
              : '$left left'
        : left ?? 'Not started',
  );
}

String percent(double part) => '${(part.clamp(0, 1) * 100).round()}%';

/// What a kind of file is called.
String documentKind(String type) => switch (type) {
  'pdf' => 'PDF',
  'epub' => 'EPUB',
  'docx' => 'Word',
  'pptx' => 'Slides',
  'md' => 'Markdown',
  'txt' => 'Text',
  'djvu' => 'DjVu',
  'arxiv' => 'arXiv',
  'web' => 'Web page',
  'note' => 'Note',
  _ => type.toUpperCase(),
};

/// "3 days ago"; null when it isn't known.
String? ago(String? iso, DateTime now) {
  final at = DateTime.tryParse(iso ?? '');
  if (at == null) return null;
  final s = now.difference(at).inSeconds;
  if (s < 90) return 'just now';
  if (s < 3600) return '${(s / 60).round()} min ago';
  if (s < 86400) return '${(s / 3600).round()} h ago';
  final days = (s / 86400).round();
  if (days == 1) return 'yesterday';
  return days < 14 ? '$days days ago' : dayText(iso);
}

const List<String> _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// "24 December 2026"
String? dayText(String? iso) {
  final at = DateTime.tryParse(iso ?? '')?.toLocal();
  return at == null ? null : '${at.day} ${_months[at.month - 1]} ${at.year}';
}

String megabytes(int bytes) =>
    '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

String counted(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

// ---- which ones, and in which order ------------------------------------------------

enum LibraryFilter {
  all('All'),
  reading('Reading'),
  unread('Unread'),
  finished('Finished'),
  pdf('PDF'),
  epub('EPUB'),
  notes('Notes');

  const LibraryFilter(this.label);
  final String label;

  bool shows(DocumentSummary d) => switch (this) {
    all => true,
    reading => d.readingProgress > 0 && !d.isFinished,
    unread => d.readingProgress == 0 && !d.isFinished,
    finished => d.isFinished,
    pdf => d.hasPages || d.type == 'djvu',
    epub => d.isEpub,
    notes => d.type == 'md' || d.type == 'txt',
  };
}

enum LibraryOrder {
  read('Last read'),
  added('Last added'),
  title('Title'),
  author('Author');

  const LibraryOrder(this.label);
  final String label;

  int compare(DocumentSummary a, DocumentSummary b) => switch (this) {
    read => _first([
      _newer(a.lastReadAt, b.lastReadAt),
      _newer(a.createdAt, b.createdAt),
    ]),
    added => _newer(a.createdAt, b.createdAt),
    title => _words(a.title, b.title),
    // Without an author: after the others.
    author => _first([
      (a.authors.isEmpty ? 1 : 0) - (b.authors.isEmpty ? 1 : 0),
      _words(a.author, b.author),
      _words(a.title, b.title),
    ]),
  };

  static int _first(List<int> steps) =>
      steps.firstWhere((s) => s != 0, orElse: () => 0);
  static int _newer(String? a, String? b) => (b ?? '').compareTo(a ?? '');
  static int _words(String a, String b) => foldText(a).compareTo(foldText(b));
}

/// Every word that was typed is in the title or an author, accents aside.
bool matchesQuery(DocumentSummary doc, String query) {
  final words = searchQuery(query);
  if (words.isEmpty) return true;
  final hay = '${doc.title} ${doc.subtitle ?? ''} ${doc.author}'
      .split(RegExp(r'\s+'))
      .map(searchWord)
      .join(' ');
  return words.every(hay.contains);
}
