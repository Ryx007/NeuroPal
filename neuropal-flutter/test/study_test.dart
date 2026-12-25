// Study: the quiz as it comes from a model, what each tool sends, flashcards
// that are kept, and a passage about the person that isn't sent.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/data/backend.dart';
import 'package:neuropal/data/demo_source.dart';
import 'package:neuropal/data/file_vault.dart';
import 'package:neuropal/data/models.dart';
import 'package:neuropal/data/shelf.dart';
import 'package:neuropal/study/quiz_text.dart';
import 'package:neuropal/study/study_controller.dart';

import 'helpers/fakes.dart';
import 'helpers/library.dart';
import 'helpers/reader_app.dart';

class _Maker extends DemoDocumentSource {
  final List<(String, Map<String, Object?>)> asked = [];
  Completer<AskAnswer> next = Completer();

  @override
  Future<AskAnswer> study(String id, String tool, Map<String, Object?> body) {
    asked.add((tool, body));
    return next.future;
  }

  @override
  Future<List<Flashcard>> flashcards(String id, int count) async => [
    for (var i = 0; i < 3; i++) (front: 'Q$i', back: 'A$i'),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a quiz in Markdown', () {
    test('questions, levels, answers; numbers inside an answer stay there', () {
      final q = parseQuiz('''
Here is your quiz.

1. **[easy]** What is measured?
**Answer:** The light field:
1. position
2. direction

2. **[hard]** Why two detectors? **Answer:** One for each arm.
''')!;
      expect(q.intro, 'Here is your quiz.');
      expect([for (final i in q.items) (i.level, i.question)], [
        ('easy', 'What is measured?'),
        ('hard', 'Why two detectors?'),
      ]);
      expect(q.items.first.answer, 'The light field:\n1. position\n2. direction');
      expect(q.items.last.answer, 'One for each arm.');
    });

    test('other shapes models use', () {
      final q = parseQuiz('**Question 1:** What?\nA: This.\n\n### 2) And?\n*Answer*: That.')!;
      expect([for (final i in q.items) (i.question, i.answer)], [
        ('What?', 'This.'),
        ('And?', 'That.'),
      ]);
    });

    test('without that shape it is only text', () {
      expect(parseQuiz('I can’t make a quiz from this.'), isNull);
      expect(parseQuiz('1. One\n2. Two\n3. Three'), isNull);
    });
  });

  test('each tool sends what was picked; a result waits when it is done', () async {
    final source = _Maker();
    final study = StudyController()
      ..change('d', (s) => s.depth = 'quick')
      ..make(source, null, 'd', StudyTool.summary);
    expect(source.asked.single.$1, 'summarize');
    expect(source.asked.single.$2, {'depth': 'quick'});
    expect(study.of('d').work[StudyTool.summary]!.running, isTrue);
    // Another document has its own.
    expect(study.of('e').work[StudyTool.summary]!.running, isFalse);
    source.next.complete(const AskAnswer(answer: 'It images.'));
    await settle();
    final made = study.of('d').work[StudyTool.summary]!.result!;
    expect((made.label, made.answer.answer), ('Quick summary', 'It images.'));
  });

  test('stopped, nothing of it is kept; failed, it says why', () async {
    final source = _Maker();
    final study = StudyController()..make(source, null, 'd', StudyTool.quiz);
    study.cancel('d', StudyTool.quiz);
    source.next.complete(const AskAnswer(answer: '1. A?\nAnswer: B'));
    await settle();
    expect(study.of('d').work[StudyTool.quiz]!.result, isNull);

    source.next = Completer()
      ..completeError(const ApiException('limit', status: 429));
    unawaited(study.make(source, null, 'd', StudyTool.quiz));
    await settle();
    final failure = study.of('d').work[StudyTool.quiz]!.failure!;
    expect(failure.text, contains('today’s limit'));
    expect(failure.retry, isFalse);
  });

  test('a passage about the person never leaves the phone', () async {
    final source = _Maker();
    final study = StudyController()
      ..explain(source, null, 'd', 'I want to end my life');
    expect(source.asked, isEmpty);
    expect(study.of('d').work[StudyTool.explain]!.result!.answer.crisis, isTrue);
    study.explain(source, null, 'd', 'the  second order\ncorrelation');
    expect(source.asked.single.$2['passage'], 'the second order correlation');
  });

  test('flashcards: again and got it, and still there tomorrow', () async {
    final shelf = Shelf(MemoryVault(), 'me');
    final study = StudyController();
    await study.make(_Maker(), shelf, 'd', StudyTool.flashcards);
    study
      ..grade(shelf, 'd', known: false)
      ..grade(shelf, 'd', known: true);
    await settle();
    final later = StudyController();
    await later.readDeck(shelf, 'd');
    final deck = later.of('d').deck!;
    expect(deck.queue, [2, 0]);
    expect(deck.recalled, 1);
    // Signed out, nobody else finds them.
    await shelf.leave();
    expect(await shelf.deck('d'), isNull);
  });

  testWidgets('in the reader: a quiz whose answers show when they are asked for', (tester) async {
    final d = await Reading.open(
      tester,
      arrange: (l) => l.routes['POST /api/documents/$textId/quiz'] = (_) =>
          jsonResponse({'answer': '1. [easy] What?\nAnswer: This.\n\n2. [hard] Why?\nAnswer: Because.'}),
    );
    d.r.onOpen!('study');
    await d.settle();
    await d.tap(find.text('Quiz'));
    await d.tap(find.text('Make a quiz'));
    expect(find.text('Question 1 of 2, easy'), findsOneWidget);
    expect(find.textContaining('This.', findRichText: true), findsNothing);
    await d.tap(find.text('Show answer').first);
    expect(find.textContaining('This.', findRichText: true), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
