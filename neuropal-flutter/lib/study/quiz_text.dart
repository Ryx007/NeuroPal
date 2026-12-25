// The quiz the server writes: Markdown with numbered questions, each tagged
// **[easy]**, **[medium]** or **[hard]** and followed by "**Answer:**".
// Models drift from that, so this reads the common variants and gives up
// (null) when the text doesn't hold the shape; it is then shown as it came.
// The same rules as the web app's quizParse.ts.

typedef QuizItem = ({String? level, String question, String answer});
typedef Quiz = ({String intro, List<QuizItem> items});

final _level = RegExp(r'[\[(](easy|medium|hard)[\])]', caseSensitive: false);
final _questionHead = RegExp(
  r'^(?:(?:question|q)\s*(\d{1,2})\s*[.):]?|(\d{1,2})\s*[.):])',
  caseSensitive: false,
);
final _answerHead = RegExp(
  r'^(?:answer|ans\.?|a(?=\s*[:：]))\s*(?:\*\*|__|\*|_)?\s*[:：.]',
  caseSensitive: false,
);
final _inlineAnswer = RegExp(
  r'(?:\*\*|__)\s*answer\s*[:：]?\s*(?:\*\*|__)\s*[:：]?|\banswer\s*[:：]',
  caseSensitive: false,
);

/// A line without its block marks and the emphasis it opens with.
({String text, String wrap}) _bare(String line) {
  final s = line
      .trimLeft()
      .replaceFirst(RegExp(r'^(?:#{1,6}\s+|>\s?)'), '')
      .replaceFirst(RegExp(r'^[-*+]\s+(?=\S)'), '');
  final m = RegExp(r'^(\*\*|__|\*|_)(?=\S)').firstMatch(s);
  return m == null
      ? (text: s, wrap: '')
      : (text: s.substring(m.end), wrap: m[1]!);
}

int? _number(String line) {
  final m = _questionHead.firstMatch(_bare(line).text);
  return m == null ? null : int.parse(m[1] ?? m[2]!);
}

String? _answer(String line) {
  final b = _bare(line);
  final m = _answerHead.firstMatch(b.text);
  if (m == null) return null;
  final rest = b.text.substring(m.end);
  // "**Answer:** …": the emphasis closes right after the word.
  return (b.wrap.isEmpty
          ? rest
          : rest.replaceFirst(RegExp('^\\s*${RegExp.escape(b.wrap)}'), ''))
      .trim();
}

({String text, String? level}) _question(String line) {
  final b = _bare(line);
  var s = b.text.replaceFirst(_questionHead, '');
  var wrap = b.wrap;
  final closer = RegExp('^\\s*${RegExp.escape(wrap.isEmpty ? '**' : wrap)}');
  if (wrap.isNotEmpty && closer.hasMatch(s)) {
    // "**1.** What…": the emphasis only held the number.
    s = s.replaceFirst(closer, '');
    wrap = '';
  }
  String? level;
  final tag = _level.firstMatch(s);
  if (tag != null) {
    level = tag[1]!.toLowerCase();
    var start = tag.start;
    var end = tag.end;
    while (start > 0 && RegExp('[*_]').hasMatch(s[start - 1])) {
      start -= 1;
    }
    while (end < s.length && RegExp('[*_]').hasMatch(s[end])) {
      end += 1;
    }
    while (end < s.length && RegExp(r'[\s:–—-]').hasMatch(s[end])) {
      end += 1;
    }
    s = '${s.substring(0, start)} ${s.substring(end)}';
  }
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (wrap.isNotEmpty) {
    s = s.replaceFirst(RegExp('\\s*${RegExp.escape(wrap)}\$'), '');
  }
  // A bold run that the tag cut in half: the stray marker goes.
  if ('**'.allMatches(s).length.isOdd) {
    s = s.replaceFirst(RegExp(r'\*\*(?=[^*]*$)'), '');
  }
  return (text: s.trim(), level: level);
}

/// Numbers inside an answer ("1. … 2. …") don't start questions: with level
/// tags only a tagged line does, else only the next number.
Quiz? parseQuiz(String markdown) {
  final lines = markdown.replaceAll(RegExp(r'\r\n?'), '\n').split('\n');
  final byTag =
      lines.where((l) => _number(l) != null && _level.hasMatch(l)).length >= 2;
  final intro = <String>[];
  final drafts =
      <({int n, String? level, List<String> q, List<String>? a})>[];

  for (final line in lines) {
    final n = _number(line);
    final cur = drafts.isEmpty ? null : drafts.last;
    if (n != null &&
        (byTag ? _level.hasMatch(line) : cur == null || n == cur.n + 1)) {
      final (:text, :level) = _question(line);
      final split = _inlineAnswer.firstMatch(text);
      final inline = split != null && split.start > 0;
      drafts.add((
        n: n,
        level: level,
        q: [inline ? text.substring(0, split.start).trim() : text],
        a: inline ? [text.substring(split.end).trim()] : null,
      ));
    } else if (cur == null) {
      intro.add(line);
    } else if (cur.a != null) {
      cur.a!.add(line);
    } else if (_answer(line) case final rest?) {
      drafts.last = (n: cur.n, level: cur.level, q: cur.q, a: [rest]);
    } else {
      cur.q.add(line);
    }
  }

  final items = [
    for (final d in drafts)
      (
        level: d.level,
        question: d.q.join('\n').trim(),
        answer: (d.a ?? const []).join('\n').trim(),
      ),
  ];
  final answered = items
      .where((i) => i.question.isNotEmpty && i.answer.isNotEmpty)
      .length;
  if (items.isEmpty || answered < (items.length / 2).ceil()) return null;
  return (
    intro: intro.join('\n').trim(),
    items: [
      for (final i in items)
        if (i.question.isNotEmpty) i,
    ],
  );
}
