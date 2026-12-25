/// A text document (PDF, arXiv, Word, Markdown, plain text) as the reader
/// sees it: one stream of words that the page, the highlight, the voice, the
/// saved place, bookmarks and Ask's citations all share.
///
/// A port of packages/reader/src/text.js, which explains each rule. The two
/// are compared case by case in test/reader_text_test.dart, so change the
/// JavaScript first, run its sync script, then make this pass again.
library;

import 'dart:math' as math;
import 'dart:typed_data';

const int _dollar = 0x24;
const int _backslash = 0x5c;
const int _blank = 0x20;

/// JavaScript's `\s`: what its trim() and split() go by. (Dart's trim() also
/// takes U+0085.)
bool isJsSpace(int c) =>
    c == _blank ||
    (c >= 0x09 && c <= 0x0d) ||
    (c >= 0xa0 &&
        (c == 0xa0 ||
            c == 0x1680 ||
            (c >= 0x2000 && c <= 0x200a) ||
            c == 0x2028 ||
            c == 0x2029 ||
            c == 0x202f ||
            c == 0x205f ||
            c == 0x3000 ||
            c == 0xfeff));

String _trim(String s) {
  var a = 0;
  var b = s.length;
  while (a < b && isJsSpace(s.codeUnitAt(a))) {
    a += 1;
  }
  while (b > a && isJsSpace(s.codeUnitAt(b - 1))) {
    b -= 1;
  }
  return a == 0 && b == s.length ? s : s.substring(a, b);
}

/// `s.replace(/\s+/g, " ").trim()` for a stretch of a long text, without a
/// copy when there is nothing to change.
String _oneLine(String s, int from, int to) {
  var a = from;
  var b = to;
  while (a < b && isJsSpace(s.codeUnitAt(a))) {
    a += 1;
  }
  while (b > a && isJsSpace(s.codeUnitAt(b - 1))) {
    b -= 1;
  }
  var clean = true;
  for (var i = a; i < b && clean; i++) {
    final c = s.codeUnitAt(i);
    if (isJsSpace(c)) clean = c == _blank && s.codeUnitAt(i + 1) != _blank;
  }
  if (clean) return s.substring(a, b);
  final out = StringBuffer();
  var word = a;
  for (var i = a; i <= b; i++) {
    if (i < b && !isJsSpace(s.codeUnitAt(i))) continue;
    if (i > word) {
      if (out.isNotEmpty) out.writeCharCode(_blank);
      out.write(s.substring(word, i));
    }
    word = i + 1;
  }
  return out.toString();
}

// ---- equations ------------------------------------------------------------------

typedef EquationRange = ({int start, int end, String tex, bool display});

/// The next equation at or after [from], the way Pandoc finds them: no space
/// just inside the dollars and no digit right after the closing one, so
/// "$12 now or $8 later" is money. An escaped \$ is a dollar.
EquationRange? nextEquation(String s, [int from = 0]) {
  if (from > s.length) return null;
  int unit(int i) => i >= 0 && i < s.length ? s.codeUnitAt(i) : -1;
  int find(String what, int at) => at > s.length ? -1 : s.indexOf(what, at);
  var i = find(r'$', from);
  while (i != -1) {
    if (unit(i - 1) == _backslash) {
      i = find(r'$', i + 1);
      continue;
    }
    if (unit(i + 1) == _dollar) {
      final close = find(r'$$', i + 2);
      if (close == -1) return null;
      final tex = _trim(s.substring(i + 2, close));
      if (tex.isNotEmpty) {
        return (start: i, end: close + 2, tex: tex, display: true);
      }
      i = find(r'$', close + 2);
      continue;
    }
    var close = find(r'$', i + 1);
    while (close != -1 && unit(close - 1) == _backslash) {
      close = find(r'$', close + 1);
    }
    if (close == -1) return null;
    final after = unit(close + 1);
    final digit = after >= 0x30 && after <= 0x39;
    if (close > i + 1 &&
        unit(i + 1) != _blank &&
        unit(close - 1) != _blank &&
        !digit) {
      return (
        start: i,
        end: close + 1,
        tex: _trim(s.substring(i + 1, close)),
        display: false,
      );
    }
    i = close;
  }
  return null;
}

/// The LaTeX of a paragraph that is one equation and nothing else, or null.
String? equationParagraph(String p) {
  if (p.startsWith(r'\[') &&
      p.endsWith(r'\]') &&
      p.length > 4 &&
      p.indexOf(r'\]') == p.length - 2) {
    final tex = _trim(p.substring(2, p.length - 2));
    return tex.isEmpty ? null : tex;
  }
  if (p.isEmpty || p.codeUnitAt(0) != _dollar) return null;
  final m = nextEquation(p);
  return m != null && m.start == 0 && m.end == p.length ? m.tex : null;
}

const String _strongMath = '〈〉⟨⟩∆∂ˆ†∑∏∫√ℏ';
final Set<int> _strongUnits = _strongMath.codeUnits.toSet();
final Set<int> _mathUnits = '$_strongMath±×÷≈≠≡≤≥ωθφχψΨΦΩαβγδεσρλμνπ∞′″|'.codeUnits
    .toSet();
final Set<int> _operatorUnits = '=+−^_/-'.codeUnits.toSet();

/// What the text layer of a PDF makes of a typeset equation: mostly symbols
/// and one-letter words.
bool isSymbolParagraph(String p) {
  if (p.length < 8 || p.length > 500) return false;
  var strong = false;
  var symbols = 0;
  var words = 1;
  var short = 0;
  var letters = 0;
  for (var i = 0; i < p.length; i++) {
    final c = p.codeUnitAt(i);
    if (c == _blank) {
      if (letters <= 2) short += 1;
      letters = 0;
      words += 1;
      continue;
    }
    final lower = c | 32;
    if (lower >= 97 && lower <= 122) {
      letters += 1;
      continue;
    }
    if (_mathUnits.contains(c)) symbols += 1;
    if (_operatorUnits.contains(c)) symbols += 1;
    if (_strongUnits.contains(c)) strong = true;
  }
  if (letters <= 2) short += 1;
  return strong && symbols >= 6 && short / words > 0.55;
}

const Map<String, String> _greek = {
  'alpha': 'α', 'beta': 'β', 'gamma': 'γ', 'delta': 'δ', 'epsilon': 'ε', //
  'varepsilon': 'ε', 'zeta': 'ζ', 'eta': 'η', 'theta': 'θ', 'vartheta': 'ϑ',
  'iota': 'ι', 'kappa': 'κ', 'lambda': 'λ', 'mu': 'μ', 'nu': 'ν', 'xi': 'ξ',
  'pi': 'π', 'rho': 'ρ', 'sigma': 'σ', 'tau': 'τ', 'upsilon': 'υ', 'phi': 'φ',
  'varphi': 'φ', 'chi': 'χ', 'psi': 'ψ', 'omega': 'ω', 'Gamma': 'Γ',
  'Delta': 'Δ', 'Theta': 'Θ', 'Lambda': 'Λ', 'Xi': 'Ξ', 'Pi': 'Π',
  'Sigma': 'Σ', 'Phi': 'Φ', 'Psi': 'Ψ', 'Omega': 'Ω',
};
const Map<String, String> _symbol = {
  'hbar': 'ℏ', 'infty': '∞', 'partial': '∂', 'nabla': '∇', 'pm': '±', //
  'mp': '∓', 'times': '×', 'cdot': '·', 'approx': '≈', 'simeq': '≃',
  'sim': '∼', 'propto': '∝', 'equiv': '≡', 'neq': '≠', 'leq': '≤',
  'geq': '≥', 'll': '≪', 'gg': '≫', 'int': '∫', 'oint': '∮', 'sum': '∑',
  'prod': '∏', 'otimes': '⊗', 'oplus': '⊕', 'dagger': '†', 'dag': '†',
  'ast': '∗', 'star': '⋆', 'perp': '⊥', 'rightarrow': '→', 'to': '→',
  'Rightarrow': '⇒', 'leftrightarrow': '↔', 'langle': '⟨', 'rangle': '⟩',
  'ell': 'ℓ', 'prime': '′', 'degree': '°', 'circ': '∘', 'bullet': '•',
  'ldots': '…', 'cdots': '⋯', 'dots': '…', 'quad': ' ', 'qquad': ' ',
};
const Map<String, String> _raised = {
  '0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴', '5': '⁵', '6': '⁶', //
  '7': '⁷', '8': '⁸', '9': '⁹', '+': '⁺', '-': '⁻', 'n': 'ⁿ', 'i': 'ⁱ',
};
const Map<String, String> _lowered = {
  '0': '₀', '1': '₁', '2': '₂', '3': '₃', '4': '₄', '5': '₅', '6': '₆', //
  '7': '₇', '8': '₈', '9': '₉', '+': '₊', '-': '₋', 'a': 'ₐ', 'e': 'ₑ',
  'i': 'ᵢ', 'j': 'ⱼ', 'k': 'ₖ', 'm': 'ₘ', 'n': 'ₙ', 'o': 'ₒ', 'p': 'ₚ',
  'r': 'ᵣ', 's': 'ₛ', 't': 'ₜ', 'u': 'ᵤ', 'x': 'ₓ',
};

String? _mapAll(String text, Map<String, String> table) {
  final out = StringBuffer();
  for (final r in text.runes) {
    final m = table[String.fromCharCode(r)];
    if (m == null) return null;
    out.write(m);
  }
  return out.isEmpty ? null : out.toString();
}

const String _s = r'[\s\u00a0\ufeff]';
final RegExp _needsGroup = RegExp(r'[\s\u00a0\ufeff+=/−-]');
String _group(String x) {
  final t = _trim(x);
  return _needsGroup.hasMatch(t) ? '($t)' : t;
}

typedef _Rule = (RegExp, String Function(Match m));
final _Rule _leftRight = (
  RegExp(r'\\(?:left|right)(?![a-zA-Z])'),
  (_) => '',
);
final _Rule _thinSpace = (RegExp(r'\\[,;!:]'), (_) => ' ');

// From the innermost braces outwards, until nothing changes.
final List<_Rule> _inside = [
  (RegExp(r'\\(?:hat|widehat)\{([^{}])\}'), (m) => '${m[1]}\u0302'),
  (RegExp(r'\\(?:tilde|widetilde)\{([^{}])\}'), (m) => '${m[1]}\u0303'),
  (RegExp(r'\\bar\{([^{}])\}'), (m) => '${m[1]}\u0304'),
  (RegExp(r'\\dot\{([^{}])\}'), (m) => '${m[1]}\u0307'),
  (
    RegExp(
      r'\\(?:mathrm|mathbf|mathcal|mathbb|mathit|text|boldsymbol|operatorname|vec|hat|bar|tilde|widehat|widetilde|overline)\{([^{}]*)\}',
    ),
    (m) => m[1]!,
  ),
  (
    RegExp(r'\\[dt]?frac\{([^{}]*)\}\{([^{}]*)\}'),
    (m) => '${_group(m[1]!)}/${_group(m[2]!)}',
  ),
  (RegExp(r'\\sqrt\{([^{}]*)\}'), (m) => '√(${m[1]})'),
  (RegExp(r'\\braket\{([^{}|]*)\|([^{}]*)\}'), (m) => '⟨${m[1]}|${m[2]}⟩'),
  (RegExp(r'\\ket\{([^{}]*)\}'), (m) => '|${m[1]}⟩'),
  (RegExp(r'\\bra\{([^{}]*)\}'), (m) => '⟨${m[1]}|'),
  (RegExp(r'\^\{?\\(?:dagger|dag)(?![a-zA-Z])\}?'), (_) => '†'),
  (
    RegExp(r'\^\{([^{}]*)\}'),
    (m) => _mapAll(m[1]!, _raised) ?? '^(${m[1]})',
  ),
  (RegExp(r'_\{([^{}]*)\}'), (m) => _mapAll(m[1]!, _lowered) ?? '_(${m[1]})'),
];

final List<_Rule> _outside = [
  (
    RegExp('\\\\(?:hat|widehat)$_s+([A-Za-z])'),
    (m) => '${m[1]}\u0302',
  ),
  (RegExp('\\\\tilde$_s+([A-Za-z])'), (m) => '${m[1]}\u0303'),
  (RegExp('\\\\bar$_s+([A-Za-z])'), (m) => '${m[1]}\u0304'),
  (RegExp('\\\\vec$_s+([A-Za-z])'), (m) => m[1]!),
  (RegExp(r'\\sqrt(?![a-zA-Z])'), (_) => '√'),
  (
    RegExp(r'\^([^\s\u00a0\ufeff(\\])'),
    (m) => _raised[m[1]] ?? '^${m[1]}',
  ),
  (
    RegExp(r'_([^\s\u00a0\ufeff(\\])'),
    (m) => _lowered[m[1]] ?? '_${m[1]}',
  ),
  (
    RegExp(r'\\([a-zA-Z]+)'),
    (m) => _greek[m[1]] ?? _symbol[m[1]] ?? m[1]!,
  ),
  (RegExp(r'[{}]'), (_) => ''),
  (RegExp('$_s+'), (_) => ' '),
];

/// An equation in plain characters: readable, not typeset (search, quotes, a
/// page without KaTeX).
String equationText(String tex) {
  var s = _trim(tex);
  if (s.length > 4000) s = s.substring(0, 4000);
  String apply(String s, _Rule r) => s.replaceAllMapped(r.$1, r.$2);
  s = apply(apply(s, _leftRight), _thinSpace);
  for (var i = 0; i < 6; i++) {
    final before = s;
    s = _inside.fold(s, apply);
    if (s == before) break;
  }
  s = _trim(_outside.fold(s, apply));
  return s.isEmpty ? '▢' : s;
}

// ---- words ------------------------------------------------------------------------

/// A word's place in its paragraph; [tex] is null for a plain word.
typedef TextToken = ({int s, int e, String? tex});

List<TextToken> paragraphTokens(String p) {
  final out = <TextToken>[];
  void plain(int from, int to) {
    var s = from;
    while (s < to) {
      while (s < to && p.codeUnitAt(s) == _blank) {
        s += 1;
      }
      var e = s;
      while (e < to && p.codeUnitAt(e) != _blank) {
        e += 1;
      }
      if (e > s) out.add((s: s, e: e, tex: null));
      s = e;
    }
  }

  var at = 0;
  for (var m = nextEquation(p); m != null; m = nextEquation(p, m.end)) {
    plain(at, m.start);
    out.add((s: m.start, e: m.end, tex: m.tex));
    at = m.end;
  }
  plain(at, p.length);
  return out;
}

/// The paragraphs of a document's text, as the server's contents and page
/// anchors number them: between blank lines, white space made single spaces.
List<String> paragraphsOf(String text) {
  final out = <String>[];
  void add(int from, int to) {
    final p = _oneLine(text, from, to);
    if (p.isNotEmpty) out.add(p);
  }

  var start = 0;
  while (true) {
    final gap = text.indexOf('\n\n', start);
    if (gap == -1) break;
    add(start, gap);
    start = gap + 2;
    while (start < text.length && text.codeUnitAt(start) == 0x0a) {
      start += 1;
    }
  }
  add(start, text.length);
  return out;
}

/// How many words a paragraph has.
int paragraphWords(String p) =>
    equationParagraph(p) != null || isSymbolParagraph(p)
    ? 1
    : paragraphTokens(p).length;

// ---- sentences ----------------------------------------------------------------------

final Set<String> _abbreviations =
    ('e.g. i.e. etc. fig. figs. eq. eqs. ref. refs. al. dr. mr. mrs. ms. prof. '
            'vs. cf. approx. no. nos. vol. pp. p. sec. secs. ch. st. jr. sr. '
            'dept. univ. ed. eds. resp. viz. ca. tab. thm. lem. def. prop. '
            'dott. sig. pag. ecc. bzw. z.b. usw. nr.')
        .split(' ')
        .toSet();
const String _closers = '"”’)]»';
const String _openers = '"“‘([«';

bool _smallLetter(int c) => c >= 0x61 && c <= 0x7a;

/// Does [word] end a sentence? [next] is the word after it ("" for none, or
/// for an equation).
bool endsSentence(String word, String next) {
  var e = word.length;
  while (e > 0 && _closers.contains(word[e - 1])) {
    e -= 1;
  }
  if (e == 0) return false;
  final last = word[e - 1];
  if (last == '!' || last == '?' || last == '…') return true;
  if (last != '.') return false;
  var s = 0;
  while (s < e && _openers.contains(word[s])) {
    s += 1;
  }
  final bare = word.substring(s, e).toLowerCase();
  if (_abbreviations.contains(bare)) return false;
  if (bare.length == 2 && _smallLetter(bare.codeUnitAt(0))) {
    return false; // an initial
  }
  // "approx. three"
  return next.isEmpty || !_smallLetter(next.codeUnitAt(0));
}

/// Which words end a sentence (1) in any stream of words: this file's, or the
/// one an EPUB's page sends. The end of a paragraph always does.
Uint8List sentenceEnds(
  List<String> words,
  List<int> paraOf, [
  bool Function(int i)? atom,
]) {
  final out = Uint8List(words.length);
  final last = words.length - 1;
  for (var i = 0; i <= last; i++) {
    if (i == last || paraOf[i + 1] != paraOf[i]) {
      out[i] = 1;
    } else if (atom == null) {
      if (endsSentence(words[i], words[i + 1])) out[i] = 1;
    } else if (!atom(i) &&
        endsSentence(words[i], atom(i + 1) ? '' : words[i + 1])) {
      out[i] = 1;
    }
  }
  return out;
}

int _within(int i, int length) => math.min(math.max(0, i), math.max(0, length - 1));

int sentenceStart(Uint8List ends, int i) {
  var s = _within(i, ends.length);
  while (s > 0 && ends[s - 1] == 0) {
    s -= 1;
  }
  return s;
}

/// The first and last word of the sentence, both included.
({int first, int last}) sentenceAt(Uint8List ends, int i) {
  var e = _within(i, ends.length);
  while (e < ends.length - 1 && ends[e] == 0) {
    e += 1;
  }
  return (first: sentenceStart(ends, i), last: e);
}

/// Like the back button of a player: to the start of this sentence, or of the
/// one before when already there.
int sentenceBefore(Uint8List ends, int i) {
  final s = sentenceStart(ends, i);
  return i - s >= 2 || s == 0 ? s : sentenceStart(ends, s - 1);
}

int sentenceAfter(Uint8List ends, int i) =>
    math.min(math.max(0, ends.length - 1), sentenceAt(ends, i).last + 1);

int paragraphBefore(List<int> paraOf, int i) {
  int first(int k) {
    var s = k;
    while (s > 0 && paraOf[s - 1] == paraOf[k]) {
      s -= 1;
    }
    return s;
  }

  if (paraOf.isEmpty) return 0;
  final at = _within(i, paraOf.length);
  final s = first(at);
  return at - s >= 2 || s == 0 ? s : first(s - 1);
}

int paragraphAfter(List<int> paraOf, int i) {
  if (paraOf.isEmpty) return 0;
  var e = _within(i, paraOf.length);
  final p = paraOf[e];
  while (e < paraOf.length - 1 && paraOf[e] == p) {
    e += 1;
  }
  return e;
}

// ---- chapters --------------------------------------------------------------------------

final RegExp _headingWord = RegExp(
  '^(?:chapter|part|appendix|preface|introduction|bibliography|references|'
  'conclusions?|abstract|epilogue|prologue|capitolo|parte|appendice|'
  'prefazione|introduzione|bibliografia|conclusioni)(?![a-z])',
  caseSensitive: false,
);
final RegExp _numbered = RegExp(r'^\d{1,2}\.? +[A-Z]');
final RegExp _threeCapitals = RegExp('[A-Z]{3}');

/// Letters whose capital is more than one letter: JavaScript changes them in
/// toUpperCase(), Dart leaves them.
final RegExp _noCapital = RegExp(
  '[\u00df\u0149\u01f0\u0390\u03b0\u0587\u1e96-\u1e9a\u1f50-\u1f56'
  '\u1f80-\u1ffc\ufb00-\ufb17]',
);

/// Does this line look like a heading? (documents that came without contents)
bool looksLikeHeading(String p) {
  if (p.isEmpty || p.length > 70 || '.!?,;'.contains(p[p.length - 1])) {
    return false;
  }
  if (_headingWord.hasMatch(p) || _numbered.hasMatch(p)) return true;
  final first = p.codeUnitAt(0);
  return first >= 0x41 &&
      first <= 0x5a &&
      _threeCapitals.hasMatch(p) &&
      p == p.toUpperCase() &&
      !_noCapital.hasMatch(p);
}

final RegExp _notPlain = RegExp('[^a-z0-9]+');
String _squash(String s) => s.toLowerCase().replaceAll(_notPlain, '');

/// Is this paragraph the chapter's own heading line?
bool isTitleLine(String p, String title) {
  final a = _squash(p);
  final b = _squash(title);
  return b.length >= 3 &&
      (a == b || (a.startsWith(b) && a.length <= b.length + 24));
}

const int _minChapterParagraphs = 5;

/// What GET /documents/:id/text answers, as far as the reader needs it.
class TextSource {
  const TextSource({
    required this.text,
    this.toc = const [],
    this.pageMap = const [],
    this.pageCount = 0,
  });

  factory TextSource.fromJson(Map<String, Object?> json) {
    num? number(Object? v) => v is num && v.isFinite ? v : null;
    final toc = json['toc'];
    final pageMap = json['pageMap'];
    return TextSource(
      text: json['text'] is String ? json['text']! as String : '',
      toc: [
        if (toc is List)
          for (final e in toc)
            if (e is Map)
              (
                title: '${e['title'] ?? ''}',
                paragraph: number(e['startParagraph'])?.toInt(),
                page: number(e['startPage'])?.toInt(),
              ),
      ],
      pageMap: [
        if (pageMap is List)
          for (final e in pageMap)
            if (e is Map &&
                number(e['page']) != null &&
                number(e['startParagraph']) != null)
              (
                page: number(e['page'])!.toInt(),
                paragraph: number(e['startParagraph'])!.toInt(),
              ),
      ],
      pageCount: math.max(0, number(json['pageCount'])?.floor() ?? 0),
    );
  }

  final String text;
  final List<({String title, int? paragraph, int? page})> toc;

  /// The paragraph each printed page starts with.
  final List<({int page, int paragraph})> pageMap;
  final int pageCount;
}

typedef _Start = ({String title, int at});

// Paragraph index where each chapter starts, from the server's contents.
List<_Start>? _chaptersFromContents(TextSource data, int count) {
  final byPage = [...data.pageMap]..sort(
    (a, b) => a.page != b.page ? a.page - b.page : a.paragraph - b.paragraph,
  );
  final known = <({String title, int? at, int? guess})>[];
  for (var i = 0; i < data.toc.length; i++) {
    final entry = data.toc[i];
    final page = entry.page ?? 0;
    var at = (entry.paragraph ?? -1) >= 0 ? entry.paragraph : null;
    if (at == null && page != 0) {
      for (final e in byPage) {
        if (e.page > page) break;
        at = e.paragraph;
      }
    }
    final title = _oneLine(entry.title, 0, entry.title.length);
    known.add((
      title: title.isEmpty ? 'Chapter ${i + 1}' : title,
      at: at == null ? null : math.min(at, count - 1),
      // No text anchor and no page map: in proportion, between its
      // neighbours.
      guess: at == null && page != 0 && data.pageCount > 0
          ? math.min(
              count - 1,
              ((page - 1) / data.pageCount * count + 0.5).floor(),
            )
          : null,
    ));
  }
  final out = <_Start>[];
  for (var i = 0; i < known.length; i++) {
    final k = known[i];
    var at = k.at;
    if (at == null) {
      final guess = k.guess;
      if (guess == null) continue;
      var lo = -1;
      for (var j = i - 1; j >= 0 && lo < 0; j--) {
        lo = known[j].at ?? lo;
      }
      var hi = count;
      for (var j = i + 1; j < known.length && hi == count; j++) {
        hi = known[j].at ?? hi;
      }
      at = math.max(lo + 1, math.min(guess, hi - 1));
    }
    if (at >= count || (out.isNotEmpty && at <= out.last.at)) continue;
    out.add((title: k.title, at: at));
  }
  return out.length >= 2 ? out : null;
}

// … or from lines that look like headings, when they make a believable book.
List<_Start>? _chaptersFromHeadings(List<String> paragraphs) {
  final found = <_Start>[
    for (var i = 0; i < paragraphs.length; i++)
      if (looksLikeHeading(paragraphs[i])) (title: paragraphs[i], at: i),
  ];
  // Slivers (a contents page, running heads) belong to the chapter before.
  final out = <_Start>[];
  for (var k = 0; k < found.length; k++) {
    final end = k + 1 < found.length ? found[k + 1].at : paragraphs.length;
    if (end - found[k].at - 1 >= _minChapterParagraphs) out.add(found[k]);
  }
  return out.length >= 3 && out.length <= math.max(6, paragraphs.length / 15)
      ? out
      : null;
}

// ---- the whole document ---------------------------------------------------------------------

/// One chapter frame of the reading page holds at most about this many words
/// (a layout of 0.2 s).
const int kPartMaxWords = 12000;

/// A chapter starts on a new page unless the one before is shorter than this.
const int kPartMinWords = 1500;

/// A wall of text is broken at the next end of a sentence after this many
/// words.
const int kLongParagraph = 160;

enum ParagraphKind { text, heading, math }

/// Words [start] up to, not including, [end]; [canonical] is the server's
/// number for the paragraph.
typedef TextParagraph = ({
  int start,
  int end,
  int canonical,
  ParagraphKind kind,
  String text,
});
typedef TextChapter = ({String title, int start, int end});

/// What the reading page lays out at a time: words [start]…[end] (not
/// included), paragraphs [first]…[last] (not included).
typedef TextPart = ({int start, int end, int first, int last});

class TextDocument {
  const TextDocument({
    required this.words,
    required this.speech,
    required this.equations,
    required this.paragraphs,
    required this.paraOf,
    required this.ends,
    required this.chapters,
    required this.parts,
    required this.anchors,
    required this.pageCount,
  });

  final List<String> words;

  /// What the voice says for each word ("equation" for one).
  final List<String> speech;
  final List<({int word, String? tex})> equations;
  final List<TextParagraph> paragraphs;

  /// The paragraph of every word.
  final Int32List paraOf;

  /// 1 where a word ends a sentence.
  final Uint8List ends;

  /// Empty when the document has none.
  final List<TextChapter> chapters;
  final List<TextPart> parts;

  /// Printed pages, for [ReaderPages].
  final List<({int page, int position})> anchors;
  final int pageCount;

  /// The part (a "chapter" for the reading page) a word is in.
  int partAt(int word) => math.max(0, _rangeAt(parts, (p) => p.start, word));

  /// The chapter a word is in, -1 when the document has none.
  int chapterAt(int word) => _rangeAt(chapters, (c) => c.start, word);

  /// For [ReaderTimeline]: one chapter for the whole text when it has none.
  List<int> get chapterLengths => chapters.isEmpty
      ? [words.length]
      : [for (final c in chapters) c.end - c.start];

  /// One part as the reading page wants it (page/chapter.js, kind "text").
  List<Map<String, Object?>> blocksOf(int part) {
    final out = <Map<String, Object?>>[];
    for (var i = parts[part].first; i < parts[part].last; i++) {
      final p = paragraphs[i];
      if (p.kind == ParagraphKind.math) {
        final tex = equationParagraph(p.text);
        out.add({
          'kind': 'math',
          'tex': tex,
          'show': tex != null ? equationText(tex) : p.text,
        });
        continue;
      }
      final pieces = <Object?>[];
      var at = 0;
      for (
        var m = nextEquation(p.text);
        m != null;
        m = nextEquation(p.text, m.end)
      ) {
        if (m.start > at) pieces.add(p.text.substring(at, m.start));
        pieces.add({
          'tex': m.tex,
          'show': equationText(m.tex),
          if (m.display) 'display': true,
        });
        at = m.end;
      }
      if (pieces.isEmpty) {
        out.add({'kind': p.kind.name, 'text': p.text});
        continue;
      }
      if (at < p.text.length) pieces.add(p.text.substring(at));
      out.add({'kind': p.kind.name, 'parts': pieces});
    }
    return out;
  }
}

int _rangeAt<T>(List<T> list, int Function(T) startOf, int word) {
  var lo = 0;
  var hi = list.length - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (startOf(list[mid]) <= word) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return list.isEmpty ? -1 : lo;
}

/// A document's words, sentences, chapters and parts. The limits are for
/// tests.
TextDocument shapeText(
  TextSource data, {
  int maxWords = kPartMaxWords,
  int minWords = kPartMinWords,
  int longParagraph = kLongParagraph,
}) {
  final canonical = paragraphsOf(data.text);
  final pageMap = [...data.pageMap]..sort(
    (a, b) => a.paragraph != b.paragraph
        ? a.paragraph - b.paragraph
        : a.page - b.page,
  );

  final found =
      (canonical.isNotEmpty && data.toc.length >= 2
          ? _chaptersFromContents(data, canonical.length)
          : null) ??
      _chaptersFromHeadings(canonical);
  final titleAt = {for (final c in found ?? const <_Start>[]) c.at: c.title};

  final words = <String>[];
  final speech = <String>[];
  final equations = <({int word, String? tex})>[];
  final paragraphs = <TextParagraph>[];
  final paraOf = <int>[];
  final startOf = <int>[]; // canonical paragraph → its first word
  for (var c = 0; c < canonical.length; c++) {
    final p = canonical[c];
    final start = words.length;
    startOf.add(start);
    final tex = equationParagraph(p);
    if (tex != null || isSymbolParagraph(p)) {
      words.add(tex != null ? equationText(tex) : p);
      speech.add('equation');
      equations.add((word: start, tex: tex));
      paraOf.add(paragraphs.length);
      paragraphs.add((
        start: start,
        end: start + 1,
        canonical: c,
        kind: ParagraphKind.math,
        text: p,
      ));
      continue;
    }
    final tokens = paragraphTokens(p);
    final title = titleAt[c];
    final kind = title != null && isTitleLine(p, title)
        ? ParagraphKind.heading
        : ParagraphKind.text;
    var from = 0; // first token of the piece being made
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      final formula = t.tex;
      if (formula != null) {
        equations.add((word: words.length, tex: formula));
        words.add(equationText(formula));
        speech.add('equation');
      } else {
        final w = p.substring(t.s, t.e);
        words.add(w);
        speech.add(w);
      }
      paraOf.add(paragraphs.length);
      final next = i + 1 < tokens.length ? tokens[i + 1] : null;
      final wall =
          i + 1 - from >= longParagraph &&
          tokens.length - i - 1 >= longParagraph / 2;
      final cut =
          next == null ||
          (wall &&
              formula == null &&
              next.s > t.e &&
              endsSentence(
                words.last,
                next.tex != null ? '' : p.substring(next.s, next.e),
              ));
      if (cut) {
        paragraphs.add((
          start: start + from,
          end: start + i + 1,
          canonical: c,
          kind: kind,
          text: p.substring(tokens[from].s, t.e),
        ));
        from = i + 1;
      }
    }
  }
  final total = words.length;

  final starts = <({String title, int start})>[
    if (found != null && startOf[found.first.at] > 0)
      (title: 'Beginning', start: 0),
    for (final c in found ?? const <_Start>[])
      (title: c.title, start: startOf[c.at]),
  ];
  final chapters = <TextChapter>[
    for (var i = 0; i < starts.length; i++)
      (
        title: starts[i].title,
        start: starts[i].start,
        end: i + 1 < starts.length ? starts[i + 1].start : total,
      ),
  ];

  final isAtom = Uint8List(total);
  for (final e in equations) {
    isAtom[e.word] = 1;
  }

  return TextDocument(
    words: words,
    speech: speech,
    equations: equations,
    paragraphs: paragraphs,
    paraOf: Int32List.fromList(paraOf),
    ends: sentenceEnds(words, paraOf, (i) => isAtom[i] == 1),
    chapters: chapters,
    parts: _cutParts(paragraphs, chapters, total, maxWords, minWords),
    anchors: [
      for (final e in pageMap)
        if (e.paragraph >= 0 && e.paragraph < canonical.length)
          (page: e.page, position: startOf[e.paragraph]),
    ],
    pageCount: data.pageCount,
  );
}

// The pieces the reading page lays out one at a time. Each starts on a new
// page, so there are as few as possible: a paper is one piece; a book has one
// per chapter; a very long chapter is cut into even pieces between
// paragraphs.
List<TextPart> _cutParts(
  List<TextParagraph> paragraphs,
  List<TextChapter> chapters,
  int total,
  int maxWords,
  int minWords,
) {
  if (paragraphs.isEmpty) return const [(start: 0, end: 0, first: 0, last: 0)];
  final starts = [0];
  if (total > maxWords) {
    for (final c in chapters) {
      if (c.start - starts.last >= minWords && total - c.start >= minWords) {
        starts.add(c.start);
      }
    }
  }
  final cuts = <int>[];
  for (var i = 0; i < starts.length; i++) {
    final s = starts[i];
    final end = i + 1 < starts.length ? starts[i + 1] : total;
    final pieces = ((end - s) / maxWords).ceil();
    cuts.add(s);
    for (var k = 1; k < pieces; k++) {
      final goal = s + ((end - s) * k / pieces).floor();
      var lo = 0;
      var hi = paragraphs.length - 1;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (paragraphs[mid].start >= goal) {
          hi = mid;
        } else {
          lo = mid + 1;
        }
      }
      final at = paragraphs[lo].start;
      if (at >= goal && at > cuts.last && at < end) cuts.add(at);
    }
  }
  final parts = <TextPart>[];
  var p = 0;
  for (var i = 0; i < cuts.length; i++) {
    final end = i + 1 < cuts.length ? cuts[i + 1] : total;
    final first = p;
    while (p < paragraphs.length && paragraphs[p].start < end) {
      p += 1;
    }
    parts.add((start: cuts[i], end: end, first: first, last: p));
  }
  return parts;
}

// ---- which language it is in ------------------------------------------------------------------

const Map<String, String> _common = {
  'en':
      'the of and to in is that for with as are this be by on from we which it an can not',
  'it':
      'di che la il è per una un in con non del della le si sono dei nel come da più questo',
  'de':
      'der die und das ist von mit den für auf ein eine dem nicht im zu des sich wird auch werden',
  'fr':
      'de la le et les des est une un dans que pour en par sur du qui avec pas sont cette',
  'es':
      'de la que el en y los las del se por con una para es un como más al sus este',
  'pt':
      'de que o a e do da em um para os uma com não no na se por mais as dos',
  'nl':
      'de het een van en in is dat op te met voor zijn niet aan er ook als bij door',
};
final List<(String, Set<String>)> _commonSets = [
  for (final e in _common.entries) (e.key, e.value.split(' ').toSet()),
];
const List<(String, int, int)> _scripts = [
  ('ru', 0x0400, 0x04ff), ('el', 0x0370, 0x03ff), ('he', 0x0590, 0x05ff), //
  ('ar', 0x0600, 0x06ff), ('hi', 0x0900, 0x097f), ('bn', 0x0980, 0x09ff),
  ('ta', 0x0b80, 0x0bff), ('ja', 0x3040, 0x30ff), ('ko', 0xac00, 0xd7af),
  ('zh', 0x4e00, 0x9fff),
];

/// The language of a text, for the voice and the page: "en", "it", …, or null
/// when it can't be told. Looks at 1 500 words from the middle on (the start
/// of a paper is names and addresses).
String? detectLanguage(List<String> words) {
  final from = math.max(
    0,
    math.min(words.length ~/ 3, words.length - 1500),
  );
  final to = math.min(words.length, from + 1500);
  if (to <= from) return null;
  final letters = List.filled(_scripts.length, 0);
  var latin = 0;
  final hits = List.filled(_commonSets.length, 0);
  final different = List.generate(_commonSets.length, (_) => <String>{});
  for (var k = from; k < to; k++) {
    final raw = words[k];
    final w = raw.toLowerCase();
    for (var i = 0; i < _commonSets.length; i++) {
      if (!_commonSets[i].$2.contains(w)) continue;
      hits[i] += 1;
      different[i].add(w);
    }
    if (raw.isEmpty) continue;
    final c = raw.codeUnitAt(raw.length >> 1);
    if ((c >= 65 && c <= 122) || (c >= 0xc0 && c <= 0x24f)) {
      latin += 1;
    } else {
      final s = _scripts.indexWhere((s) => c >= s.$2 && c <= s.$3);
      if (s >= 0) letters[s] += 1;
    }
  }
  final most = letters.reduce(math.max);
  if (most > latin) {
    return letters[7] * 10 > most ? 'ja' : _scripts[letters.indexOf(most)].$1;
  }
  var best = 0;
  for (var i = 1; i < hits.length; i++) {
    if (hits[i] > hits[best]) best = i;
  }
  var second = 0;
  for (var i = 0; i < hits.length; i++) {
    if (i != best) second = math.max(second, hits[i]);
  }
  // (not one word many times: "y" is Spanish, and an axis)
  return different[best].length >= 3 &&
          hits[best] >= (to - from) * 0.08 &&
          hits[best] >= second * 1.15
      ? _commonSets[best].$1
      : null;
}
