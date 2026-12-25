// Ask: what it sends, what it never sends, that an answer can't make the
// phone load anything, and that its sources lead into the text.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neuropal/ask/answer_text.dart';
import 'package:neuropal/ask/ask_controller.dart';
import 'package:neuropal/data/backend.dart';
import 'package:neuropal/data/demo_source.dart';
import 'package:neuropal/data/models.dart';
import 'package:neuropal/pal/crisis_answer.dart';

import 'helpers/fakes.dart';
import 'helpers/library.dart';
import 'helpers/reader_app.dart';

class _Answers extends DemoDocumentSource {
  final List<String> asked = [];
  Completer<AskAnswer> next = Completer();
  List<ChatLine> earlier = const [];

  @override
  Future<AskAnswer> ask(String id, String question) {
    asked.add(question);
    return next.future;
  }

  @override
  Future<List<ChatLine>> chat(String id) async => earlier;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a question about the person is answered here and never sent', () {
    final source = _Answers();
    final ask = AskController();
    ask.send(source, 'd', 'I want to kill myself');
    expect(source.asked, isEmpty);
    expect(ask.of('d').messages.last.answer!.crisis, isTrue);
    // About a paper it is a question like any other.
    ask.send(source, 'd', 'What does the paper say about suicide rates?');
    expect(source.asked, ['What does the paper say about suicide rates?']);
  });

  test('one at a time; an unanswered one can be asked again', () async {
    final source = _Answers();
    final ask = AskController();
    expect(ask.send(source, 'd', 'First?'), isTrue);
    expect(ask.send(source, 'd', 'Second?'), isFalse);
    source.next.completeError(const ApiException('Busy.', status: 503));
    await settle();
    final failed = ask.of('d').messages.single;
    expect(failed.error, 'Busy.');
    source.next = Completer()..complete(const AskAnswer(answer: 'Yes.'));
    ask.again(source, 'd', failed);
    await settle();
    expect(source.asked, ['First?', 'First?']);
    expect([for (final m in ask.of('d').messages) m.answer?.answer ?? m.text], [
      'First?',
      'Yes.',
    ]);
    ask.clear();
    expect(ask.of('d').messages, isEmpty);
  });

  test('selected words go with the question, once; earlier ones come first', () async {
    final source = _Answers()
      ..earlier = const [
        (question: true, answer: AskAnswer(answer: 'What is CPI?')),
        (question: false, answer: AskAnswer(answer: 'Imaging.')),
      ];
    final ask = AskController()..quote('d', 'the  second\norder');
    ask.send(source, 'd', 'Why?');
    expect(source.asked.single, 'Why?\n\n“the second order”');
    expect(ask.of('d').quote, isNull);
    await ask.loadHistory(source, 'd');
    expect(ask.of('d').messages.first.text, 'What is CPI?');
    expect(ask.of('d').messages, hasLength(3));
  });

  testWidgets('a source leads into the text; pictures aren’t loaded; what is typed meanwhile stays', (tester) async {
    var questions = 0;
    final answer = Completer<http.Response>();
    final loads = <int>[];
    await HttpOverrides.runZoned(
      () async {
        final d = await Reading.open(
          tester,
          arrange: (l) => l.routes['POST /api/documents/$textId/query'] = (r) {
            questions += 1;
            expect((jsonDecode(r.body) as Map)['question'], 'What is in it?');
            return jsonResponse({
              'answer':
                  'Look ![a chart](http://collect.example/p.png?q=secret) at '
                  r'$\alpha^2$ [1].',
              'citations': [
                {
                  'page': 3,
                  'excerpt': 'gamma31 gamma32 gamma33 gamma34 gamma35',
                },
              ],
            });
          },
        );
        answer.complete(http.Response('', 200));
        d.r.onOpen!('ask');
        await d.settle();
        await tester.enterText(find.byType(TextField), 'What is in it?');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.enterText(find.byType(TextField), 'And then?');
        await d.settle();
        expect(find.textContaining('a chart', findRichText: true), findsWidgets);
        expect(find.textContaining('α²', findRichText: true), findsWidgets);
        expect(find.text('And then?'), findsOneWidget);
        expect(find.byType(CrisisAnswer), findsNothing);
        await d.tap(find.text('Page 3'));
        expect(d.r.position.value, 431);
        expect(d.page.last('go')['flash'], [431, 435]);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
      },
      createHttpClient: (_) {
        loads.add(1);
        throw const SocketException('no network in a test');
      },
    );
    expect(loads, isEmpty, reason: 'an answer made the phone load an address');
    expect(questions, 1);
  });

  test('copied as plain words', () {
    expect(
      plainText('## Result\n\n**Bold** and _it_, see [here](http://x.y).\n\n* one\n* two\n\n'
          r'$E = mc^2$'),
      'Result\n\nBold and it, see here.\n\n- one\n- two\n\nE = mc²',
    );
  });
}
