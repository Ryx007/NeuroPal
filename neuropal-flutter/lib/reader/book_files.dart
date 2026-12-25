// The files inside a book: which ones a chapter needs, and a saved chapter
// with its saved pictures and styles put inside it, because the page a
// chapter is shown in can't read this phone's files.

import 'dart:convert';
import 'dart:typed_data';

/// Where a file named in a book's file lies: "../images/a.png" from
/// "Text/ch1.xhtml" → "images/a.png". Null for an address outside the book.
String? bookPath(String from, String ref) {
  final r = ref.trim();
  if (r.isEmpty ||
      r.startsWith('#') ||
      r.startsWith('//') ||
      RegExp('^[A-Za-z][A-Za-z0-9+.-]*:').hasMatch(r)) {
    return null;
  }
  try {
    final base = Uri(
      scheme: 'http',
      host: 'book',
      pathSegments: ['', ...from.split('/')],
    );
    return Uri.decodeComponent(
      base.resolve(r).path.replaceFirst(RegExp('^/+'), ''),
    );
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

// Every quantifier has an end: without one, a book with "@import x" and a few
// thousand spaces after it held up the whole app for seconds.
final RegExp _reference = RegExp(
  '(\\s(?:src|xlink:href|href|poster)\\s{0,20}=\\s{0,20})'
  '("([^"]*)"|\'([^\']*)\')',
);
final RegExp _cssUrl = RegExp(
  'url\\(\\s{0,20}(?:"([^"]{0,2000})"|\'([^\']{0,2000})\''
  '|([^\'")\\s]{0,2000}))\\s{0,20}\\)',
);
final RegExp _cssImport = RegExp(
  '@import\\s{1,20}(?:url\\(\\s{0,20})?(?:"([^"]{0,2000})"|\'([^\']{0,2000})\''
  '|([^\'")\\s;]{1,2000}))(?:\\s{0,20}\\))?([^;]{0,500});',
);
final RegExp _link = RegExp(r'<link\b[^>]{0,4000}>', caseSensitive: false);

const Map<String, String> _types = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'avif': 'image/avif',
  'svg': 'image/svg+xml',
  'css': 'text/css',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff': 'font/woff',
  'woff2': 'font/woff2',
};

String _extension(String path) {
  final name = path.split(RegExp('[?#]')).first.split('/').last;
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

bool isStyleSheet(String path) => _extension(path) == 'css';
String _plain(String ref) => ref.replaceAll('&amp;', '&').split('#').first;

/// The files a chapter (or a style sheet) needs to look right.
Set<String> filesIn(String from, String source) {
  final out = <String>{};
  void add(String ref) {
    final path = bookPath(from, _plain(ref));
    if (path != null && path.isNotEmpty) out.add(path);
  }

  if (isStyleSheet(from)) {
    for (final rule in [_cssUrl, _cssImport]) {
      for (final m in rule.allMatches(source)) {
        add(m[1] ?? m[2] ?? m[3] ?? '');
      }
    }
  } else {
    for (final m in _reference.allMatches(source)) {
      final ref = m[3] ?? m[4] ?? '';
      final kind = _types[_extension(ref)] ?? '';
      if (kind.startsWith('image/') || kind == 'text/css') add(ref);
    }
  }
  return out;
}

String _inMedia(String css, String media) =>
    media.trim().isEmpty ? css : '@media ${media.trim()} {\n$css\n}';

/// A saved chapter with its saved pictures and styles inside: styles as
/// <style> (the page's policy allows no style sheet from data:), pictures as
/// data: addresses.
Future<String> withSavedFiles(
  String href,
  String xhtml,
  Future<Uint8List?> Function(String path) read,
) async {
  late final Future<Map<String, String>> Function(Set<String> paths, int depth)
  load;

  Future<String?> picture(String path) async {
    final type = _types[_extension(path)];
    final bytes = type == null ? null : await read(path);
    return bytes == null ? null : 'data:$type;base64,${base64Encode(bytes)}';
  }

  Future<String?> sheet(String path, int depth) async {
    final bytes = depth < 4 ? await read(path) : null;
    if (bytes == null) return null;
    final css = utf8.decode(bytes, allowMalformed: true);
    final inside = await load(filesIn(path, css), depth + 1);
    String? of(Match m) =>
        inside[bookPath(path, _plain(m[1] ?? m[2] ?? m[3] ?? ''))];
    return css
        .replaceAllMapped(_cssImport, (m) {
          final text = of(m);
          return text == null ? m[0]! : _inMedia(text, m[4] ?? '');
        })
        .replaceAllMapped(_cssUrl, (m) {
          final url = of(m);
          return url == null || !url.startsWith('data:')
              ? m[0]!
              : 'url("$url")';
        });
  }

  load = (paths, depth) async {
    final out = <String, String>{};
    for (final path in paths) {
      final data = isStyleSheet(path)
          ? await sheet(path, depth)
          : await picture(path);
      if (data != null) out[path] = data;
    }
    return out;
  };

  final files = await load(filesIn(href, xhtml), 0);
  if (files.isEmpty) return xhtml;
  String? file(String ref) => files[bookPath(href, _plain(ref))];
  String attribute(String tag, String name) {
    final m = RegExp(
      '\\s$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')',
      caseSensitive: false,
    ).firstMatch(tag);
    return m?[1] ?? m?[2] ?? '';
  }

  return xhtml
      .replaceAllMapped(_link, (m) {
        final tag = m[0]!;
        final rel = attribute(tag, 'rel').toLowerCase();
        final css = rel.contains('stylesheet') && !rel.contains('alternate')
            ? file(attribute(tag, 'href'))
            : null;
        if (css == null) return tag;
        final safe = _inMedia(css, attribute(tag, 'media')).replaceAll(
          RegExp('</style', caseSensitive: false),
          r'<\/style',
        );
        return '<style>$safe</style>';
      })
      .replaceAllMapped(_reference, (m) {
        final url = file(m[3] ?? m[4] ?? '');
        return url == null || !url.startsWith('data:')
            ? m[0]!
            : '${m[1]}"$url"';
      });
}
