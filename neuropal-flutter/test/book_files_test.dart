// A saved book has to look right without a connection: its chapters get
// their saved pictures and styles inside.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/book_files.dart';

void main() {
  test('where a named file lies, and never outside the book', () {
    expect(bookPath('Text/ch1.xhtml', '../Images/a%20b.png'), 'Images/a b.png');
    expect(bookPath('ch1.xhtml', 'styles.css'), 'styles.css');
    expect(bookPath('Text/ch1.xhtml', '../../../../etc/passwd'), 'etc/passwd');
    for (final out in ['https://x.y/a.png', '//x.y/a.png', 'data:x', '#note', '']) {
      expect(bookPath('ch1.xhtml', out), isNull, reason: out);
    }
  });

  test('the files a chapter needs: pictures and styles, not links', () {
    expect(
      filesIn('Text/ch1.xhtml', '''
<link rel="stylesheet" href="../Styles/book.css"/>
<a href="ch2.xhtml">next</a>
<img src='../Images/plate.jpg'/>
<image xlink:href="../Images/cover.svg"/>
<img src="https://elsewhere.example/t.png"/>'''),
      {'Styles/book.css', 'Images/plate.jpg', 'Images/cover.svg'},
    );
    expect(
      filesIn('Styles/book.css', '@import "base.css"; p { background: url(../Images/dot.png) }'),
      {'Styles/base.css', 'Images/dot.png'},
    );
  });

  test('a hostile style sheet costs nothing', () {
    for (final css in [
      '@import x${' ' * 100000}',
      '@import x ' * 10000,
      'url(${' ' * 100000}',
      'url( ' * 20000,
    ]) {
      final clock = Stopwatch()..start();
      filesIn('Styles/book.css', css);
      expect(clock.elapsedMilliseconds, lessThan(2000), reason: css.substring(0, 12));
    }
  });

  test('a saved chapter carries them inside', () async {
    final files = {
      'Styles/book.css': '@import "base.css" screen; h1 { background: url(../Images/dot.png) }',
      'Styles/base.css': 'p { color: red } </style><script>',
      'Images/dot.png': 'DOT',
    };
    final chapter = await withSavedFiles(
      'Text/ch1.xhtml',
      '<link rel="stylesheet" href="../Styles/book.css"/>'
          '<img src="../Images/dot.png"/><img src="../Images/missing.png"/>',
      (path) async {
        final text = files[path];
        return text == null ? null : Uint8List.fromList(utf8.encode(text));
      },
    );
    final dot = 'data:image/png;base64,${base64Encode(utf8.encode('DOT'))}';
    expect(chapter, contains('<img src="$dot"/>'));
    expect(chapter, contains('background: url("$dot")'));
    expect(chapter, contains('@media screen {'));
    // What isn't saved stays as it was; a style can't end its own element.
    expect(chapter, contains('<img src="../Images/missing.png"/>'));
    expect(RegExp('</style', caseSensitive: false).allMatches(chapter), hasLength(1));
  });
}
