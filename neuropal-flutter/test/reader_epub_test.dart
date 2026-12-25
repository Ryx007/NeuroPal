// The Dart port of packages/reader/src/epub-words.js against the cases the
// JavaScript answers (and the reading page, in packages/reader/e2e).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/core/reader_epub.dart';

void main() {
  final cases = (jsonDecode(
    File('test/fixtures/reader_epub_cases.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();

  test('there are cases', () => expect(cases.length, greaterThan(10)));
  for (final c in cases) {
    test('a chapter: ${c['name']}', () {
      final t = chapterTokens(c['xhtml'] as String);
      expect({
        'words': t.words,
        'kinds': t.kinds,
        'pids': t.pids,
        'glue': t.glue,
        'quiet': [
          for (final (from, to) in t.quiet) [from, to],
        ],
      }, c['want']);
    });
  }

  test('half a file ends, whatever it ends with', () {
    const whole =
        '<html><body><p class="a">One <svg><g/></svg> &#x2026; <!-- x --> '
        '<a href="#n"><sup>1</sup></a> two</p><script>1</script></body></html>';
    for (var i = 0; i <= whole.length; i++) {
      final t = chapterTokens(whole.substring(0, i));
      expect(t.kinds.length, t.words.length);
    }
  });

  test('a chapter of 100 000 words is counted in under a second', () {
    final xhtml =
        '<body>${'<p>Light <em>leaves</em> the crystal &amp; goes on.</p>\n' * 14500}</body>';
    final watch = Stopwatch()..start();
    expect(chapterTokens(xhtml).words.length, greaterThan(100000));
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });
}
