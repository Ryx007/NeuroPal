// The Dart port of packages/reader/src/text.js against the cases the
// JavaScript answers.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/core/reader_text.dart';

typedef Json = Map<String, dynamic>;

void main() {
  final cases = jsonDecode(
    File('test/fixtures/reader_text_cases.json').readAsStringSync(),
  ) as Json;
  List<List<dynamic>> pairs(String key) =>
      (cases[key] as List).cast<List<dynamic>>();

  for (final c in (cases['docs'] as List).cast<Json>()) {
    test('document: ${c['name']}', () {
      final limits = c['limits'] as Json;
      final d = shapeText(
        TextSource.fromJson((c['data'] as Json).cast<String, Object?>()),
        maxWords: limits['maxWords'] as int? ?? kPartMaxWords,
        minWords: limits['minWords'] as int? ?? kPartMinWords,
        longParagraph: limits['longParagraph'] as int? ?? kLongParagraph,
      );
      final out = c['out'] as Json;
      expect(d.words.join('\u241f'), out['words']);
      expect([for (final e in d.equations) [e.word, e.tex]], out['silent']);
      expect([
        for (final p in d.paragraphs)
          [p.start, p.end, p.canonical, p.kind.name],
      ], out['paragraphs']);
      expect([
        for (final p in d.paragraphs)
          p.text.length > 40 ? p.text.substring(0, 40) : p.text,
      ], out['texts']);
      expect([
        for (var i = 0; i < d.ends.length; i++)
          if (d.ends[i] == 1) i,
      ], out['ends']);
      expect([
        for (final x in d.chapters) [x.title, x.start, x.end],
      ], out['chapters']);
      expect([
        for (final p in d.parts) [p.start, p.end, p.first, p.last],
      ], out['parts']);
      expect([for (final a in d.anchors) [a.page, a.position]], out['anchors']);
      expect(d.speech.length, d.words.length);
      expect(d.chapterLengths, c['lengths']);
      for (final at in (c['at'] as List).cast<List<dynamic>>()) {
        final i = at[0] as int;
        expect([i, d.partAt(i), d.chapterAt(i)], at);
      }
      for (final m in (c['moves'] as List).cast<List<dynamic>>()) {
        final i = m[0] as int;
        final s = sentenceAt(d.ends, i);
        expect([
          i,
          s.first,
          s.last,
          sentenceBefore(d.ends, i),
          sentenceAfter(d.ends, i),
          paragraphBefore(d.paraOf, i),
          paragraphAfter(d.paraOf, i),
        ], m);
      }
      expect(
        jsonDecode(
          jsonEncode(d.blocksOf(d.parts.length - 1).take(12).toList()),
        ),
        c['blocks'],
      );
    });
  }

  test('equations are found the way Pandoc finds them', () {
    for (final [text, want] in pairs('equations')) {
      final m = nextEquation(text as String);
      expect(
        m == null
            ? null
            : {
                'start': m.start,
                'end': m.end,
                'tex': m.tex,
                'display': m.display,
              },
        want,
        reason: text,
      );
    }
  });

  test('equations in plain characters', () {
    for (final [tex, want] in pairs('shown')) {
      expect(equationText(tex as String), want, reason: tex);
    }
  });

  test('headings', () {
    for (final [line, want] in pairs('headings')) {
      expect(looksLikeHeading(line as String), want, reason: line);
    }
  });

  test('languages', () {
    for (final [text, want] in pairs('languages')) {
      final words = (text as String).split(' ')..removeWhere((w) => w.isEmpty);
      expect(detectLanguage(words), want, reason: text);
    }
  });

  test('a book of 250 000 words is ready in under a second', () {
    const sentence =
        'The photon pair leaves the crystal along two paths, whose angles '
        r'depend on the wavelength $\lambda_s$ and the temperature of it. ';
    final paragraph = sentence * 4;
    final text = List.filled(250000 ~/ 88 + 1, paragraph).join('\n\n');
    final watch = Stopwatch()..start();
    final d = shapeText(TextSource(text: text));
    watch.stop();
    expect(d.words.length, greaterThan(230000));
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });
}
