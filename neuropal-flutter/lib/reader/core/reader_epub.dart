/// The words of one EPUB chapter without a page. The reading page counts them
/// itself and its count is the one that rules; this one is for when there is
/// no page: with the screen off a web view gets no commands, and the voice
/// still has to go on into the next chapter.
///
/// A port of packages/reader/src/epub-words.js, which explains each rule; the
/// two are compared case by case in test/reader_epub_test.dart, so change the
/// JavaScript first, run its sync script, then make this pass again.
library;

import 'reader_text.dart';

/// A chapter's words as the page or [chapterTokens] counted them.
class ChapterTokens {
  const ChapterTokens({
    required this.words,
    required this.kinds,
    required this.pids,
    required this.glue,
    required this.quiet,
  });

  final List<String> words;

  /// "w" a word, "eq" an equation, "img" a picture or drawing.
  final List<String> kinds;

  /// The paragraph of each word.
  final List<int> pids;

  /// Words that go on the one before without a space: "un" + "likely".
  final List<int> glue;

  /// From…to, both included: words that count but aren't read aloud (text the
  /// markup hides, the little numbers that point to notes).
  final List<(int, int)> quiet;
}

const Map<String, String> _named = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", //
  'nbsp': '\u00a0', 'ensp': '\u2002', 'emsp': '\u2003', 'thinsp': '\u2009',
  'shy': '\u00ad', 'zwnj': '\u200c', 'zwj': '\u200d', 'ndash': '–',
  'mdash': '—', 'hellip': '…', 'bull': '•', 'middot': '·', 'prime': '′',
  'Prime': '″', 'lsquo': '‘', 'rsquo': '’', 'sbquo': '‚', 'ldquo': '“',
  'rdquo': '”', 'bdquo': '„', 'laquo': '«', 'raquo': '»', 'lsaquo': '‹',
  'rsaquo': '›', 'copy': '©', 'reg': '®', 'trade': '™', 'deg': '°',
  'plusmn': '±', 'times': '×', 'divide': '÷', 'minus': '−', 'micro': 'µ',
  'para': '¶', 'sect': '§', 'dagger': '†', 'Dagger': '‡', 'euro': '€',
  'pound': '£', 'yen': '¥', 'cent': '¢', 'frac12': '½', 'frac14': '¼',
  'frac34': '¾', 'sup1': '¹', 'sup2': '²', 'sup3': '³', 'ordf': 'ª',
  'ordm': 'º', 'iexcl': '¡', 'iquest': '¿', 'Agrave': 'À', 'Aacute': 'Á',
  'Acirc': 'Â', 'Atilde': 'Ã', 'Auml': 'Ä', 'Aring': 'Å', 'AElig': 'Æ',
  'Ccedil': 'Ç', 'Egrave': 'È', 'Eacute': 'É', 'Ecirc': 'Ê', 'Euml': 'Ë',
  'Igrave': 'Ì', 'Iacute': 'Í', 'Icirc': 'Î', 'Iuml': 'Ï', 'Ntilde': 'Ñ',
  'Ograve': 'Ò', 'Oacute': 'Ó', 'Ocirc': 'Ô', 'Otilde': 'Õ', 'Ouml': 'Ö',
  'Oslash': 'Ø', 'Ugrave': 'Ù', 'Uacute': 'Ú', 'Ucirc': 'Û', 'Uuml': 'Ü',
  'szlig': 'ß', 'agrave': 'à', 'aacute': 'á', 'acirc': 'â', 'atilde': 'ã',
  'auml': 'ä', 'aring': 'å', 'aelig': 'æ', 'ccedil': 'ç', 'egrave': 'è',
  'eacute': 'é', 'ecirc': 'ê', 'euml': 'ë', 'igrave': 'ì', 'iacute': 'í',
  'icirc': 'î', 'iuml': 'ï', 'ntilde': 'ñ', 'ograve': 'ò', 'oacute': 'ó',
  'ocirc': 'ô', 'otilde': 'õ', 'ouml': 'ö', 'oslash': 'ø', 'ugrave': 'ù',
  'uacute': 'ú', 'ucirc': 'û', 'uuml': 'ü', 'yuml': 'ÿ', 'oelig': 'œ',
  'OElig': 'Œ', 'scaron': 'š', 'Scaron': 'Š', 'alpha': 'α', 'beta': 'β',
  'gamma': 'γ', 'delta': 'δ', 'epsilon': 'ε', 'zeta': 'ζ', 'eta': 'η',
  'theta': 'θ', 'iota': 'ι', 'kappa': 'κ', 'lambda': 'λ', 'mu': 'μ',
  'nu': 'ν', 'xi': 'ξ', 'pi': 'π', 'rho': 'ρ', 'sigma': 'σ', 'tau': 'τ',
  'phi': 'φ', 'chi': 'χ', 'psi': 'ψ', 'omega': 'ω', 'Gamma': 'Γ',
  'Delta': 'Δ', 'Theta': 'Θ', 'Lambda': 'Λ', 'Pi': 'Π', 'Sigma': 'Σ',
  'Phi': 'Φ', 'Psi': 'Ψ', 'Omega': 'Ω', 'infin': '∞', 'part': '∂',
  'nabla': '∇', 'sum': '∑', 'prod': '∏', 'int': '∫', 'radic': '√',
  'asymp': '≈', 'ne': '≠', 'equiv': '≡', 'le': '≤', 'ge': '≥', 'rarr': '→',
  'larr': '←', 'harr': '↔', 'lang': '⟨', 'rang': '⟩',
};

final RegExp _entity = RegExp(
  '&(?:#([0-9]{1,7})|#[xX]([0-9a-fA-F]{1,6})|([A-Za-z][A-Za-z0-9]{1,31}));',
);

String _decode(String text) {
  if (!text.contains('&')) return text;
  return text.replaceAllMapped(_entity, (m) {
    final name = m[3];
    if (name != null) return _named[name] ?? m[0]!;
    final n = m[1] != null
        ? int.parse(m[1]!)
        : int.parse(m[2]!, radix: 16);
    return n > 0 && n <= 0x10ffff && !(n >= 0xd800 && n <= 0xdfff)
        ? String.fromCharCode(n)
        : '\ufffd';
  });
}

/// The end of a tag that starts at [lt], minding quoted attribute values.
int _tagEnd(String s, int lt) {
  var quote = 0;
  for (var i = lt + 1; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (quote != 0) {
      if (c == quote) quote = 0;
    } else if (c == 34 || c == 39) {
      quote = c;
    } else if (c == 62) {
      return i;
    }
  }
  return -1;
}

final Map<String, RegExp> _finders = {
  for (final name in ['class', 'epub:type', 'role', 'style'])
    name: RegExp(
      '\\s$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')',
      caseSensitive: false,
    ),
};
String _attribute(String tag, String name) {
  final m = _finders[name]!.firstMatch(tag);
  return m == null ? '' : _decode(m[1] ?? m[2]!);
}

Match? _firstFrom(RegExp re, String s, int from) {
  final found = re.allMatches(s, from).iterator;
  return found.moveNext() ? found.current : null;
}

final Map<String, RegExp> _drawings = {
  for (final name in ['svg', 'math'])
    name: RegExp(
      '<(/?)(?:[A-Za-z][\\w.-]*:)?$name(?=[\\s/>])',
      caseSensitive: false,
    ),
};

/// Where the element whose tag ended at [from] is closed (its own kind can be
/// inside it: an svg in an svg).
int _closing(String s, String name, int from) {
  final re = _drawings[name]!;
  var depth = 1;
  for (var m = _firstFrom(re, s, from); m != null;) {
    final gt = _tagEnd(s, m.start);
    if (gt < 0) return s.length;
    if (m[1]!.isNotEmpty) {
      depth -= 1;
    } else if (s[gt - 1] != '/') {
      depth += 1;
    }
    if (depth == 0) return gt + 1;
    m = _firstFrom(re, s, gt + 1);
  }
  return s.length;
}

const Set<String> _silent = {'script', 'style', 'noscript', 'template'};
final Map<String, RegExp> _silentEnds = {
  for (final name in _silent)
    name: RegExp('</$name\\s*>', caseSensitive: false),
};
const Set<String> _void = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', //
  'meta', 'param', 'source', 'track', 'wbr',
};
const Set<String> _blocks = {
  'p', 'div', 'li', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', //
  'figcaption', 'td', 'th', 'dt', 'dd', 'pre', 'section', 'article', 'aside',
};
final RegExp _hidden = RegExp(
  r'(?:^|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden)',
  caseSensitive: false,
);
final RegExp _body = RegExp(r'<body\b', caseSensitive: false);
final RegExp _tagStart = RegExp('[A-Za-z/!?]');
final RegExp _tagName = RegExp(r'^</?([A-Za-z][^\s/>]*)');
final RegExp _prefix = RegExp('^(?:m|mml|svg):');
final RegExp _math = RegExp('math', caseSensitive: false);
final RegExp _href = RegExp(r'\shref\s*=', caseSensitive: false);
final RegExp _noteref = RegExp(r'(?:^|\s)noteref(?:\s|$)');
final RegExp _hiddenAttribute = RegExp(
  r'\shidden(?=[\s=/>])',
  caseSensitive: false,
);

typedef _Element = ({String name, int block, bool silent, bool sup, bool link});

ChapterTokens chapterTokens(String s) {
  final words = <String>[];
  final kinds = <String>[];
  final pids = <int>[];
  final glue = <int>[];
  final quiet = <(int, int)>[];
  final stack = <_Element>[]; // the elements around
  var made = 0; // blocks so far; 0 is the body
  int? lastBlock;
  var pid = -1;
  var open = false; // the text just before ended in the middle of a word

  void enter() {
    final block = stack.isEmpty ? 0 : stack.last.block;
    if (block == lastBlock) return;
    lastBlock = block;
    pid += 1;
    open = false;
  }

  void add(String word, String kind) {
    if (stack.isNotEmpty && stack.last.silent) {
      if (quiet.isNotEmpty && quiet.last.$2 == words.length - 1) {
        quiet.last = (quiet.last.$1, words.length);
      } else {
        quiet.add((words.length, words.length));
      }
    }
    words.add(word);
    kinds.add(kind);
    pids.add(pid);
  }

  void text(int from, int to) {
    final t = _decode(s.substring(from, to));
    if (t.isEmpty) return;
    var began = false;
    var at = -1; // where the word being read starts
    for (var i = 0; i <= t.length; i++) {
      final inWord = i < t.length && !isJsSpace(t.codeUnitAt(i));
      if (inWord) {
        if (at < 0) at = i;
      } else if (at >= 0) {
        if (!began) {
          began = true;
          enter();
          if (open && at == 0) glue.add(words.length);
        }
        add(t.substring(at, i), 'w');
        at = -1;
      }
    }
    open = began && !isJsSpace(t.codeUnitAt(t.length - 1));
  }

  void atom({required bool equation}) {
    enter();
    open = false;
    add(equation ? '[equation]' : '[image]', equation ? 'eq' : 'img');
  }

  var i = 0;
  final body = _body.firstMatch(s);
  if (body != null) {
    final e = _tagEnd(s, body.start);
    i = e > 0 ? e + 1 : s.length;
  }
  while (i < s.length) {
    final lt = s.indexOf('<', i);
    if (lt < 0) {
      text(i, s.length);
      break;
    }
    final next = lt + 1 < s.length ? s[lt + 1] : '';
    if (!_tagStart.hasMatch(next)) {
      text(i, lt + 1); // a bare "<" is text
      i = lt + 1;
      continue;
    }
    if (lt > i) text(i, lt);
    if (s.startsWith('<!--', lt)) {
      final e = lt + 4 > s.length ? -1 : s.indexOf('-->', lt + 4);
      i = e < 0 ? s.length : e + 3;
      continue;
    }
    final declares = next == '!' || next == '?';
    final gt = declares ? s.indexOf('>', lt) : _tagEnd(s, lt);
    if (gt < 0) break;
    i = gt + 1;
    if (declares) continue;
    final tag = s.substring(lt, gt + 1);
    final name = (_tagName.firstMatch(tag)?[1] ?? '')
        .toLowerCase()
        .replaceFirst(_prefix, '');
    if (next == '/') {
      if (name == 'body') break;
      final k = stack.lastIndexWhere((e) => e.name == name);
      if (k >= 0) stack.length = k;
      continue;
    }
    if (name == 'br') {
      open = false;
      continue;
    }
    if (name == 'img') {
      atom(equation: _math.hasMatch(_attribute(tag, 'class')));
      continue;
    }
    if (name == 'svg' || name == 'math') {
      atom(equation: name == 'math' || _math.hasMatch(_attribute(tag, 'class')));
      if (!tag.endsWith('/>')) i = _closing(s, name, i);
      continue;
    }
    if (tag.endsWith('/>') || _void.contains(name)) continue;
    if (_silent.contains(name)) {
      final m = _firstFrom(_silentEnds[name]!, s, i);
      i = m?.end ?? s.length;
      continue;
    }
    final outer = stack.isEmpty ? null : stack.last;
    final block = _blocks.contains(name) ? (made += 1) : outer?.block ?? 0;
    final sup = name == 'sup' || (outer?.sup ?? false);
    final bare = tag.length == name.length + 2; // <p>, <em>
    final link =
        (!bare && name == 'a' && _href.hasMatch(tag)) || (outer?.link ?? false);
    final silent =
        (outer?.silent ?? false) ||
        (name == 'sup' && link) ||
        (!bare &&
            // the little number that points to a note
            ((name == 'a' && sup) ||
                _noteref.hasMatch(_attribute(tag, 'epub:type')) ||
                _attribute(tag, 'role') == 'doc-noteref' ||
                _hiddenAttribute.hasMatch(tag) ||
                _hidden.hasMatch(_attribute(tag, 'style'))));
    stack.add((name: name, block: block, silent: silent, sup: sup, link: link));
  }
  return ChapterTokens(
    words: words,
    kinds: kinds,
    pids: pids,
    glue: glue,
    quiet: quiet,
  );
}
