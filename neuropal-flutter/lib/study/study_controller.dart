// Study: material made from a document by the server's AI: a summary, a quiz,
// a cheat sheet, flashcards, an explanation of a passage. What was made and
// what is being made live outside the panel, one set for each document:
// closing it keeps a result, and a request goes on meanwhile.

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../ask/answer_text.dart' show plainText;
import '../data/backend.dart';
import '../data/document_source.dart';
import '../data/models.dart';
import '../data/shelf.dart';
import '../pal/crisis.dart';
import '../widgets/announce.dart';
import 'quiz_text.dart';

enum StudyTool {
  summary('Summary', 'summary', 'summarize'),
  quiz('Quiz', 'quiz', 'quiz'),
  cheatSheet('Cheat sheet', 'cheat sheet', 'cheatsheet'),
  flashcards('Flashcards', 'flashcards', 'flashcards'),
  explain('Explain', 'explanation', 'explain');

  const StudyTool(this.label, this.noun, this.route);
  final String label;
  final String noun;
  final String route;
}

const Map<String, String> kDepths = {
  'quick': 'Quick',
  'intuitive': 'Intuitive',
  'comprehensive': 'Comprehensive',
};
const Map<String, String> kDifficulties = {
  'mixed': 'Mixed',
  'easy': 'Easy',
  'hard': 'Hard',
};

typedef StudyFailure = ({String text, bool retry});

class StudyResult {
  const StudyResult(this.answer, {required this.label, this.quiz});
  final AskAnswer answer;

  /// "Intuitive summary"; "10 questions, mixed".
  final String label;
  final Quiz? quiz;
}

class StudyWork {
  int _run = 0;
  DateTime? startedAt;
  StudyResult? result;
  StudyFailure? failure;

  bool get running => startedAt != null;
}

/// Cards and how far one is in them: "Again" puts a card at the end of
/// [queue], "Got it" takes it out.
class Deck {
  Deck({required this.cards, List<int>? queue, this.recalled = 0})
    : queue = queue ?? [for (var i = 0; i < cards.length; i++) i];

  static Deck? fromJson(Object? json) {
    if (json is! Map) return null;
    final cards = flashcardsFrom(json['cards']);
    if (cards.isEmpty) return null;
    final queue = json['queue'];
    final recalled = json['recalled'];
    return Deck(
      cards: cards,
      queue: queue is List
          ? {
              for (final i in queue)
                if (i is int && i >= 0 && i < cards.length) i,
            }.toList()
          : null,
      recalled: recalled is int ? recalled.clamp(0, cards.length) : 0,
    );
  }

  final List<Flashcard> cards;
  final List<int> queue;
  final int recalled;

  Map<String, Object?> toJson() => {
    'cards': [
      for (final c in cards) {'front': c.front, 'back': c.back},
    ],
    'queue': queue,
    'recalled': recalled,
  };
}

class DocumentStudy {
  StudyTool tool = StudyTool.summary;
  String depth = 'intuitive';
  String explainDepth = 'intuitive';
  int questions = 10;
  String difficulty = 'mixed';
  int cards = 15;

  /// The words to explain.
  String? passage;
  final Map<StudyTool, StudyWork> work = {
    for (final t in StudyTool.values) t: StudyWork(),
  };

  /// The quiz's questions whose answer shows.
  Set<int> revealed = const {};
  Deck? deck;
  bool flipped = false;
  bool _deckRead = false;

  String labelOf(StudyTool tool) => switch (tool) {
    StudyTool.summary => '${kDepths[depth]} summary',
    StudyTool.quiz =>
      '$questions questions, ${kDifficulties[difficulty]!.toLowerCase()}',
    StudyTool.cheatSheet => 'Cheat sheet',
    StudyTool.flashcards => '$cards cards',
    StudyTool.explain => '${kDepths[explainDepth]} explanation',
  };
}

class StudyController extends ChangeNotifier {
  StudyController({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, DocumentStudy> _documents = {};
  bool _disposed = false;

  DocumentStudy of(String id) => _documents[id] ??= DocumentStudy();

  void change(String id, void Function(DocumentStudy s) edit) {
    edit(of(id));
    _notify();
  }

  /// The cards of an earlier day.
  Future<void> readDeck(Shelf? shelf, String id) async {
    final s = of(id);
    if (s._deckRead || shelf == null) return;
    s._deckRead = true;
    final deck = Deck.fromJson(await shelf.deck(id));
    if (deck == null || s.deck != null) return;
    s.deck = deck;
    _notify();
  }

  void _setDeck(Shelf? shelf, String id, Deck deck) {
    final s = of(id);
    s
      ..deck = deck
      ..flipped = false;
    unawaited(shelf?.saveDeck(id, deck.toJson()));
    _notify();
  }

  /// "Got it" puts the card away, "Again" brings it back later.
  void grade(Shelf? shelf, String id, {required bool known}) {
    final deck = of(id).deck;
    if (deck == null || deck.queue.isEmpty) return;
    final [head, ...rest] = deck.queue;
    _setDeck(
      shelf,
      id,
      Deck(
        cards: deck.cards,
        queue: known ? rest : [...rest, head],
        recalled: deck.recalled + (known ? 1 : 0),
      ),
    );
  }

  void shuffle(Shelf? shelf, String id) {
    final deck = of(id).deck;
    if (deck == null) return;
    final order = [for (var i = 0; i < deck.cards.length; i++) i]
      ..shuffle(Random());
    _setDeck(shelf, id, Deck(cards: deck.cards, queue: order));
  }

  /// Explain a passage: it takes the place of the one before.
  void explain(DocumentSource source, Shelf? shelf, String id, String words) {
    final text = words.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return;
    final s = of(id);
    final work = s.work[StudyTool.explain]!;
    work
      .._run += 1
      ..startedAt = null
      ..result = null
      ..failure = null;
    s
      ..passage = text.substring(0, min(2000, text.length))
      ..tool = StudyTool.explain;
    // About a person, not about the paper: it never leaves this phone.
    if (looksLikeOwnCrisis(text)) {
      work.result = const StudyResult(
        AskAnswer(answer: kCrisisReply, crisis: true),
        label: '',
      );
      _notify();
      announce(kCrisisReply);
      return;
    }
    unawaited(make(source, shelf, id, StudyTool.explain));
  }

  Future<void> make(
    DocumentSource source,
    Shelf? shelf,
    String id,
    StudyTool tool,
  ) async {
    final s = of(id);
    final work = s.work[tool]!;
    if (work.running || (tool == StudyTool.explain && s.passage == null)) {
      return;
    }
    final run = ++work._run;
    bool gone() => run != work._run || !identical(_documents[id], s);
    final label = s.labelOf(tool);
    work
      ..startedAt = _clock()
      ..failure = null;
    _notify();
    announce('Working on it. You can keep reading.');
    try {
      final String words;
      if (tool == StudyTool.flashcards) {
        final cards = await source.flashcards(id, s.cards);
        if (gone()) return;
        _setDeck(shelf, id, Deck(cards: cards));
        words = '${cards.length} flashcards are ready.';
      } else {
        final answer = await source.study(id, tool.route, switch (tool) {
          StudyTool.summary => {'depth': s.depth},
          StudyTool.quiz => {
            'count': s.questions,
            'difficulty': s.difficulty,
          },
          StudyTool.explain => {'passage': s.passage, 'depth': s.explainDepth},
          _ => const {},
        });
        if (gone()) return;
        final quiz = tool == StudyTool.quiz ? parseQuiz(answer.answer) : null;
        work.result = StudyResult(answer, label: label, quiz: quiz);
        if (tool == StudyTool.quiz) s.revealed = const {};
        final text = plainText(answer.answer).replaceAll('\n', ' ');
        words = quiz != null
            ? 'The quiz is ready: ${quiz.items.length} questions.'
            : 'The ${tool.noun} is ready. '
                  '${text.substring(0, min(160, text.length))}';
      }
      announce(words);
    } on ApiException catch (e) {
      if (gone()) return;
      work.failure = failureOf(e, tool.noun);
      announce(work.failure!.text);
    }
    work.startedAt = null;
    _notify();
  }

  /// Stops waiting. (The server may still finish; nothing of it is kept.)
  void cancel(String id, StudyTool tool) {
    of(id).work[tool]!
      .._run += 1
      ..startedAt = null;
    _notify();
    announce('Stopped.');
  }

  static StudyFailure failureOf(ApiException e, String what) => switch (e) {
    ApiException(timedOut: true) => (
      text:
          'The $what took too long, so it was stopped. Try again, or pick '
          'something shorter.',
      retry: true,
    ),
    ApiException(unreachable: true) => (text: e.message, retry: true),
    ApiException(status: 409) => (
      text: 'This document is still being prepared. Try again in a minute.',
      retry: true,
    ),
    ApiException(status: 429, :final retryAfterSec?) => (
      text: 'Too many at once. Wait $retryAfterSec s, then try again.',
      retry: true,
    ),
    ApiException(status: 429) => (
      text:
          'You’ve reached today’s limit for AI answers. It resets at midnight '
          '(UTC). Reading and listening still work.',
      retry: false,
    ),
    ApiException(status: 503) => (
      text: 'The AI is busy right now. Try again in a little while.',
      retry: true,
    ),
    ApiException(status: 404) => (
      text: 'This document isn’t in your library any more.',
      retry: false,
    ),
    ApiException(status: final status?) when status >= 500 => (
      text: 'The $what didn’t work this time. Trying again often helps.',
      retry: true,
    ),
    _ => (text: e.message, retry: true),
  };

  /// The session ended: nothing of this account stays.
  void clear() {
    _documents.clear();
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
