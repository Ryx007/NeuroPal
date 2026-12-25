// Ask: what it sends, what it never sends, and that an answer can't make the
// phone load anything.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/app.dart';
import 'package:neuropal/ask/ask_controller.dart';
import 'package:neuropal/ask/ask_sheet.dart';
import 'package:neuropal/data/demo_source.dart';
import 'package:neuropal/data/models.dart';
import 'package:neuropal/pal/pal_bits.dart';
import 'package:neuropal/reader/reader_controller.dart';
import 'package:neuropal/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fakes.dart';

class _Answers extends DemoDocumentSource {
  final List<String> asked = [];
  Completer<AskAnswer> next = Completer();

  @override
  Future<AskAnswer> ask(String id, String question) {
    asked.add(question);
    return next.future;
  }
}

void main() {
  test('a question about the person is answered here and never sent', () async {
    final source = _Answers();
    final ask = AskController();
    await ask.ask(source, 'd', 'I want to kill myself');
    expect(source.asked, isEmpty);
    expect(ask.thread('d').single.answer!.crisis, isTrue);
    // About a paper it is a question like any other.
    unawaited(ask.ask(source, 'd', 'What does the paper say about suicide rates?'));
    expect(source.asked, ['What does the paper say about suicide rates?']);
  });

  testWidgets('pictures in an answer aren’t loaded; a question typed meanwhile stays', (tester) async {
    quietPhone(tester);
    SharedPreferences.setMockInitialValues({});
    var questions = 0;
    final services = AppServices(
      prefs: await SharedPreferences.getInstance(),
      engine: FakeSpeechEngine(),
      sessions: signedIn(),
      httpClient: fakeBackend(
        delay: const Duration(milliseconds: 50),
        routes: {
          'GET /api/documents/d1/text': (_) => jsonResponse({'text': 'One two three.'}),
          'POST /api/documents/d1/query': (_) {
            questions += 1;
            return jsonResponse({
              'answer': 'Look ![a chart](http://collect.example/p.png?q=secret) here.',
            });
          },
        },
      ),
    );
    final loads = <Uri>[];
    await HttpOverrides.runZoned(
      () async {
        await tester.pumpWidget(NeuroPalApp(services: services));
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(Scaffold).first);
        unawaited(
          context.read<ReaderController>().open(
            const DocumentSummary(id: 'd1', title: 'Doc', type: 'md'),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        unawaited(showAskSheet(context));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'What is in it?');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        // Before the answer is here, the keyboard sends another one.
        await tester.enterText(find.byType(TextField), 'And then?');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
      },
      createHttpClient: (_) {
        loads.add(Uri());
        throw const SocketException('no network in a test');
      },
    );
    expect(loads, isEmpty, reason: 'an answer made the phone load an address');
    expect(find.textContaining('a chart', findRichText: true), findsWidgets);
    expect(questions, 1);
    expect(find.text('And then?'), findsOneWidget);
    expect(find.byType(PalCrisisReply), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
