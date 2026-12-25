// A stand-in for the reading page (assets/reader/page.html) that follows its
// protocol: it asks for chapters, turns screens of a fixed number of words,
// follows the voice, and says so. With it the reader is tested without a web
// view, from the commands it sends to the events it gets.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:neuropal/reader/books.dart';
import 'package:neuropal/reader/reader_session.dart';

/// Words as a stream: a sentence ends at a full stop, a paragraph where
/// [breaks] says.
WordStream streamOf(List<String> words, {Set<int> breaks = const {}}) {
  var p = 0;
  final paraOf = <int>[];
  for (var i = 0; i < words.length; i++) {
    if (breaks.contains(i)) p += 1;
    paraOf.add(p);
  }
  return WordStream(
    words: words,
    speech: words,
    ends: Uint8List.fromList([
      for (var i = 0; i < words.length; i++)
        words[i].endsWith('.') || i == words.length - 1 ? 1 : 0,
    ]),
    paraOf: paraOf,
    start: 0,
  );
}

class FakePage implements ReaderPage {
  FakePage(this.session, {this.screen = 40});

  final ReaderSession session;

  /// Words on a screen.
  final int screen;
  final List<PageMessage> sent = [];
  final Map<int, int> _words = {};
  int chapters = 0;
  int chapter = 0;
  int first = 0;
  ({int word, String reason})? _waiting;

  List<PageMessage> of(String type) => [
    for (final m in sent)
      if (m['type'] == type) m,
  ];
  PageMessage last(String type) => of(type).last;

  @override
  void send(PageMessage command) {
    sent.add(command);
    scheduleMicrotask(() => _do(command));
  }

  void emit(String type, [PageMessage m = const {}]) =>
      session.onPage({'type': type, ...m});

  void _do(PageMessage m) {
    switch (m['type']) {
      case 'open':
        chapters = m['chapters']! as int;
        _words.clear();
        final at = m['at']! as Map;
        _go(at['chapter'] as int, at['word'] as int, 'open');
      case 'go':
        _go(
          m['chapter']! as int,
          m['word'] as int? ?? 0,
          '${m['reason'] ?? 'go'}',
        );
      case 'chapter':
        final i = m['index']! as int;
        _words[i] = _count(i);
        final waiting = _waiting;
        if (i == chapter && waiting != null) {
          _waiting = null;
          _show(waiting.word, waiting.reason);
        }
      case 'turn':
        turn(m['dir']! as int);
      case 'speak' when m['follow'] == true:
        final word = m['word']! as int;
        if (m['chapter'] != chapter) {
          _go(m['chapter']! as int, word, 'voice');
        } else if (word < first || word >= first + screen) {
          _show(word, 'voice');
        }
    }
  }

  int _count(int i) {
    final book = session.book.value!;
    if (book.isEpub) return book.timeline.lengths[i];
    final end = i + 1 < book.parts
        ? book.position(i + 1, 0)
        : book.lastPosition + 1;
    return end - book.position(i, 0);
  }

  void _go(int to, int word, String reason) {
    chapter = to;
    if (_words.containsKey(to)) {
      _show(word, reason);
    } else {
      _waiting = (word: word, reason: reason);
      emit('need', {'chapter': to});
    }
  }

  void _show(int word, String reason) {
    final n = _words[chapter]!;
    first = word ~/ screen * screen;
    final end = math.max(first, math.min(n, first + screen) - 1);
    emit('page', {
      'chapter': chapter,
      'first': first,
      'last': end,
      'atStart': first == 0,
      'atEnd': end >= n - 1,
      'reason': reason,
    });
  }

  /// A swipe, or the `turn` command.
  void turn(int dir) {
    final to = first + dir * screen;
    if (to >= 0 && to < _words[chapter]!) {
      _show(to, 'turn');
    } else if (chapter + dir < 0 || chapter + dir >= chapters) {
      emit('bounds', {'dir': dir});
    } else {
      _go(chapter + dir, dir > 0 ? 0 : 1 << 30, 'turn');
    }
  }

  void select(int start, int end, String text, {Rect? box}) =>
      emit('select', {
        'chapter': chapter,
        'start': start,
        'end': end,
        'text': text,
        'done': true,
        'box': {
          'left': box?.left ?? 40,
          'top': box?.top ?? 300,
          'right': box?.right ?? 200,
          'bottom': box?.bottom ?? 330,
        },
      });

  void tap({
    int? word,
    int x = 200,
    int y = 400,
    bool twice = false,
    bool mouse = false,
  }) => emit('tap', {
    'chapter': chapter,
    'word': word ?? -1,
    'x': x,
    'y': y,
    'mouse': mouse,
    if (twice) 'double': true,
  });
}

/// The page of a widget test: nothing to see, attached like the web view.
class FakeReadingPage extends StatefulWidget {
  const FakeReadingPage({super.key, required this.session, this.onPage});
  final ReaderSession session;
  final ValueChanged<FakePage>? onPage;

  @override
  State<FakeReadingPage> createState() => _FakeReadingPageState();
}

class _FakeReadingPageState extends State<FakeReadingPage> {
  late final FakePage _page = FakePage(widget.session);

  @override
  void initState() {
    super.initState();
    widget.onPage?.call(_page);
    scheduleMicrotask(() => widget.session.attach(_page));
  }

  @override
  void dispose() {
    widget.session.detach(_page);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
