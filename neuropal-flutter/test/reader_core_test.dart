// The Dart port of packages/reader against the cases the JavaScript answers.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/core/reader_core.dart';

typedef Json = Map<String, dynamic>;

void main() {
  final cases = jsonDecode(
    File('test/fixtures/reader_cases.json').readAsStringSync(),
  ) as Json;
  List<Json> list(String key) => (cases[key] as List).cast<Json>();
  List<String> strings(Object? v) => (v! as List).cast<String>();
  ReaderTimeline timeline(Json input) => ReaderTimeline(
    epub: input['kind'] == 'epub',
    chapterWords: [
      for (final c in input['chapters'] as List) (c as Json)['words'] as int,
    ],
  );
  List<Annotation> parse(Object? v) => [
    for (final a in v! as List) Annotation.tryParse(a)!,
  ];
  List<Json> dump(Iterable<Annotation> items) => [
    for (final a in items) a.toJson(),
  ];
  String excerptOf(int s, int e) => 'words $s-$e';

  test('timelines', () {
    for (final c in list('timelines')) {
      final t = timeline(c['input'] as Json);
      expect(t.lengths, c['lengths']);
      expect(t.starts, c['starts']);
      expect(t.total, c['total']);
      for (final p in (c['positions'] as List).cast<Json>()) {
        final at = p['position'] as int;
        expect(t.offsetOf(at), p['offset'], reason: '$at');
        expect(t.chapterOf(at), p['chapter'], reason: '$at');
        expect(t.fractionOf(at), closeTo(p['fraction'] as num, 1e-12));
        expect(t.percentOf(at), p['percent'], reason: '$at');
        expect(t.wordsLeftInChapter(at), p['chapterLeft']);
        expect(t.wordsLeftInBook(at), p['bookLeft']);
      }
      for (final p in (c['offsets'] as List).cast<Json>()) {
        expect(t.positionAt(p['offset'] as int), p['position']);
      }
      for (final p in (c['fractions'] as List).cast<Json>()) {
        expect(
          t.positionAtFraction((p['fraction'] as num).toDouble()),
          p['position'],
          reason: '${p['fraction']}',
        );
      }
    }
  });

  test('pages and the status line', () {
    final books = list('timelines');
    for (final c in list('pages')) {
      final t = timeline(books[c['book'] as int]['input'] as Json);
      final pages = ReaderPages(
        t,
        anchors: [
          for (final a in (c['anchors'] as List).cast<Json>())
            ('${a['page']}', a['position'] as int),
        ],
        pageCount: c['pageCount'] as int,
      );
      final want = c['result'] as Json;
      expect(pages.real, want['real']);
      expect(pages.count, want['count']);
      expect(pages.last, want['last']);
      expect([
        for (final a in pages.anchors) {'label': a.label, 'offset': a.offset},
      ], want['anchors']);
      for (final p in (c['at'] as List).cast<Json>()) {
        expect(pages.labelAt(p['position'] as int), p['label'], reason: '$p');
        expect(pages.textAt(p['position'] as int), p['text']);
      }
      for (final p in (c['goTo'] as List).cast<Json>()) {
        expect(
          pages.positionOf(p['label'] as String),
          p['position'],
          reason: '$p',
        );
      }
      for (final p in (c['status'] as List).cast<Json>()) {
        expect(
          statusText(
            pages,
            p['position'] as int,
            p['wpm'] as num,
            p['mode'] as String,
          ),
          p['text'],
        );
      }
    }
    for (final c in list('durations')) {
      expect(
        durationText(c['words'] as num, c['wpm'] as num),
        c['text'],
        reason: '$c',
      );
    }
    for (final c in list('statuses')) {
      expect(nextStatus(c['mode'] as String), c['next']);
    }
  });

  test('places and recaps', () {
    ReaderPlace? place(Object? v) => v == null
        ? null
        : ReaderPlace((v as Json)['position'] as int, v['at'] as String);
    for (final c in list('places')) {
      final got = newerPlace(place(c['a']), place(c['b']));
      expect(
        got == null ? null : {'position': got.position, 'at': got.at},
        c['out'],
        reason: '$c',
      );
    }
    for (final c in list('recaps')) {
      expect(
        offerRecap(
          lastReadAt: c['lastReadAt'] as String?,
          now: c['now'] as String,
          fraction: (c['fraction'] as num).toDouble(),
        ),
        c['out'],
        reason: '$c',
      );
    }
  });

  test('folding and search', () {
    for (final c in list('fold')) {
      expect(
        foldText(c['input'] as String),
        c['folded'],
        reason: '${c['input']}',
      );
      expect(
        searchWord(c['input'] as String),
        c['word'],
        reason: '${c['input']}',
      );
    }
    final s = cases['search'] as Json;
    final words = strings(s['words']);
    final index = searchIndex(words);
    expect(index, s['index']);
    for (final c in (s['cases'] as List).cast<Json>()) {
      final q = searchQuery(c['query'] as String);
      expect(q, c['parsed'], reason: '$c');
      expect(
        [
          for (final h in searchWords(index, q, limit: c['limit'] as int))
            {'start': h.start, 'end': h.end},
        ],
        c['hits'],
        reason: '${c['query']}',
      );
    }
    for (final c in list('snippets')) {
      final got = searchSnippet(
        words,
        c['start'] as int,
        c['end'] as int,
        radius: c['radius'] as int,
      );
      expect(
        {'before': got.before, 'match': got.match, 'after': got.after},
        c['out'],
        reason: '$c',
      );
    }
  });

  test('annotations: cleaning, colours, merging', () {
    for (final c in list('colours')) {
      expect(highlightName(c['value']), c['name'], reason: '${c['value']}');
    }
    for (final c in list('normalize')) {
      expect(
        Annotation.tryParse(c['raw'])?.toJson(),
        c['out'],
        reason: '${c['raw']}',
      );
    }
    for (final c in list('merges')) {
      List<Annotation> valid(Object? v) => [
        for (final a in v! as List)
          if (Annotation.tryParse(a) case final Annotation x) x,
      ];
      expect(dump(mergeAnnotations(valid(c['a']), valid(c['b']))), c['out']);
      expect(dump(mergeAnnotations(valid(c['b']), valid(c['a']))), c['out']);
    }
  });

  test('annotations: highlighting, editing, deleting, bookmarks', () {
    for (final c in list('highlights')) {
      final r = c['range'] as Json;
      final got = addHighlight(
        parse(c['items']),
        id: r['id'] as String,
        wordStart: r['wordStart'] as int,
        wordEnd: r['wordEnd'] as int,
        color: r['color'] as String,
        note: r['note'] as String? ?? '',
        page: r['page'] as String?,
        now: c['now'] as String,
        excerptOf: excerptOf,
      );
      expect({'items': dump(got.items), 'id': got.id}, c['out'], reason: '$r');
    }
    for (final c in list('edits')) {
      final p = c['patch'] as Json;
      final got = editAnnotation(
        parse(c['items']),
        c['id'] as String,
        color: p['color'] as String?,
        note: p['note'] as String?,
        now: c['now'] as String,
      );
      expect(dump(got), c['out'], reason: '$p');
    }
    for (final c in list('deletions')) {
      expect(
        dump(
          deleteAnnotation(
            parse(c['items']),
            c['id'] as String,
            now: c['now'] as String,
          ),
        ),
        c['out'],
      );
    }
    for (final c in list('bookmarks')) {
      final items = parse(c['items']);
      final p = c['page'] as Json;
      expect([
        for (final a in bookmarksIn(items, p['start'] as int, p['end'] as int))
          a.id,
      ], c['on']);
      final got = toggleBookmark(
        items,
        id: p['id'] as String,
        start: p['start'] as int,
        end: p['end'] as int,
        excerpt: p['excerpt'] as String? ?? '',
        page: p['page'] == null ? null : '${p['page']}',
        now: c['now'] as String,
      );
      expect({'items': dump(got.items), 'added': got.added}, c['out']);
    }
  });

  test('re-anchoring', () {
    for (final c in list('reanchor')) {
      final i = c['input'] as Json;
      final got = reanchor(
        strings(c['words']),
        start: i['start'] as int,
        end: i['end'] as int,
        excerpt: i['excerpt'] as String,
      );
      expect(
        got == null
            ? null
            : {'start': got.start, 'end': got.end, 'moved': got.moved},
        c['out'],
        reason: '$i',
      );
    }
  });

  test('warmth, settings, layout', () {
    final w = cases['warmth'] as Json;
    for (final c in (w['night'] as List).cast<Json>()) {
      expect(nightWarmth(c['minutes'] as int), closeTo(c['out'] as num, 1e-12));
    }
    for (final c in (w['page'] as List).cast<Json>()) {
      expect(
        pageWarmth(c['setting'] as String, c['minutes'] as int),
        closeTo(c['out'] as num, 1e-12),
      );
    }
    for (final c in (w['colours'] as List).cast<Json>()) {
      expect(
        warmColor(c['hex'] as String, (c['warmth'] as num).toDouble()),
        c['out'],
        reason: '$c',
      );
    }
    for (final c in list('settings')) {
      expect(
        ReaderSettings.fromJson(c['raw']).toJson(),
        c['out'],
        reason: '${c['raw']}',
      );
    }
    for (final c in list('spacing')) {
      expect(
        readerWordSpacing((c['letter'] as num).toDouble()),
        closeTo(c['word'] as num, 1e-9),
      );
    }
    for (final c in cases['layouts'] as List) {
      final [width, height, size, margins, layout, out] = c as List;
      final l = ReaderPageLayout.of(
        width: (width as num).toDouble(),
        height: (height as num).toDouble(),
        size: (size as num).toDouble(),
        margins: margins as String,
        layout: layout as String,
      );
      expect(
        {
          'scroll': l.scroll,
          'columns': l.columns,
          'columnWidth': l.columnWidth,
          'gap': l.gap,
          'margin': l.margin,
        },
        out,
        reason: '$c',
      );
    }
  });

  test('the same options, colours and defaults', () {
    final o = cases['options'] as Json;
    expect(const ReaderSettings().toJson(), o['readerDefaults']);
    final options = o['readerOptions'] as Json;
    for (final e in kReaderChoices.entries) {
      expect(e.value, options[e.key], reason: e.key);
    }
    for (final e in kReaderRanges.entries) {
      expect({
        'min': e.value.min,
        'max': e.value.max,
        'step': e.value.step,
      }, options[e.key]);
    }
    expect([
      for (final c in kPageColours)
        {
          'name': c.name,
          'label': c.label,
          'dark': c.dark,
          'background': c.background,
          'text': c.text,
          'dim': c.dim,
        },
    ], o['pageColours']);
    expect([
      for (final h in kHighlights)
        {
          'name': h.name,
          'label': h.label,
          'light': h.light,
          'dark': h.dark,
          'underline': h.underline,
          'ink': h.ink,
          'inkDark': h.inkDark,
        },
    ], o['highlights']);
  });

  test('notes as Markdown', () {
    for (final c in list('exported')) {
      final split = c['split'] as int;
      expect(
        annotationsMarkdown(
          title: c['title'] as String,
          author: c['author'] as String,
          items: parse(c['items']),
          chapterOf: (a) => a.wordStart < split ? 'One' : 'Two',
        ),
        c['out'],
      );
    }
  });
}
