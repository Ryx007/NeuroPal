// The reader without a screen: a session against a stand-in for the reading
// page (test/helpers/reading.dart) and a small fake server.

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/core/reader_core.dart';
import 'package:neuropal/reader/outbox.dart';
import 'package:neuropal/reader/reader_session.dart';
import 'package:neuropal/services.dart';

import 'helpers/fakes.dart';
import 'helpers/library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeLibrary library;
  late AppServices services;
  final open = <OpenDocument>[];

  setUp(() async {
    library = FakeLibrary();
    services = await library.services();
  });
  tearDown(() {
    for (final d in open) {
      d.session.close();
    }
    open.clear();
  });

  Future<OpenDocument> read(
    String id, {
    bool listen = false,
    AppServices? on,
  }) async {
    final d = await OpenDocument.of(library, on ?? services, id, listen: listen);
    open.add(d);
    return d;
  }

  void stoodAt(String id, Map<String, Object?> place, [String at = '2026-12-20T10:00:00.000Z']) =>
      library.places[id] = {...place, 'positionAt': at, 'lastOpenedAt': at};

  group('the place', () {
    test('opens where the server says, and has nothing to tell it', () async {
      stoodAt(textId, {'progress': 0.4, 'lastWordIndex': 245});
      final d = await read(textId);
      expect(d.session.phase.value, ReadingPhase.open);
      expect(d.page.last('open')['at'], {'chapter': 0, 'word': 245});
      expect(d.session.position.value, 245);
      expect(d.session.page.value.first, 240);
      expect(d.session.place.state.unsent, isFalse);
      d.session.hidden();
      await settle();
      expect(library.sent, isEmpty);
    });

    test('reading by eye moves it: the first word on the screen', () async {
      stoodAt(textId, {'progress': 0.4, 'lastWordIndex': 245});
      final d = await read(textId);
      d.page.turn(1);
      expect(d.session.position.value, 280);
      d.session.hidden();
      await settle();
      expect(library.sent.single['lastWordIndex'], 280);
      expect(library.sent.single['lastPage'], 2);
      expect(library.sent.single['progress'], closeTo(280 / 600, 0.01));
    });

    test('a jump keeps the way back, a page turn needs none', () async {
      stoodAt(textId, {'progress': 0.4, 'lastWordIndex': 245});
      final d = await read(textId);
      d.session.go(560);
      await settle();
      expect(d.session.position.value, 560);
      expect(d.session.back.value, 245);
      d.session.goBack();
      await settle();
      expect((d.session.position.value, d.session.back.value), (245, null));
      d.page.turn(1);
      expect(d.session.back.value, isNull);
    });

    test('read on elsewhere: coming back goes there, with a way back', () async {
      stoodAt(textId, {'progress': 0.4, 'lastWordIndex': 245});
      final d = await read(textId);
      d.page.turn(-1);
      d.session.hidden();
      stoodAt(textId, {'lastWordIndex': 560}, '2026-12-24T12:00:00.000Z');
      d.session.returned();
      await settle();
      expect((d.session.position.value, d.session.back.value), (560, 200));
      expect(d.page.last('go')['reason'], 'open');
    });

    test('in a book it is a chapter and a word of it', () async {
      stoodAt(bookId, {'progress': 0.5, 'lastPage': 2, 'lastWordIndex': 44});
      final d = await read(bookId);
      expect(d.page.last('open')['at'], {'chapter': 2, 'word': 44});
      d.page.turn(1);
      d.session.hidden();
      await settle();
      expect(library.sent.single['lastPage'], 2);
      expect(library.sent.single['lastWordIndex'], 80);
    });

    test('the last page read is the whole document', () async {
      final d = await read(textId);
      d.session.lastPage();
      await settle();
      d.session.hidden();
      await settle();
      expect(library.sent.last['progress'], 1);
      d.page.turn(1);
      expect(d.session.finished.value, isTrue);
    });
  });

  group('the page', () {
    test('a page that starts again gets everything, at the place', () async {
      final d = await read(textId);
      d.session.go(300);
      await settle();
      d.page.sent.clear();
      d.session.attach(d.page);
      await settle();
      expect(d.page.sent.first['type'], 'style');
      expect(d.page.last('open')['at'], {'chapter': 0, 'word': 300});
    });

    test('its colours are the skin’s, or the page colour that was chosen', () async {
      final d = await read(textId);
      Map look() => d.page.last('style')['look']! as Map;
      expect((look()['colours'] as Map)['background'], '#111113');
      services.settings.setReader({'page': 'sepia'});
      await settle();
      expect((look()['colours'] as Map)['background'], '#F3EBDD');
      expect(look()['dark'], isFalse);
    });

    test('with a screen reader the text runs on, unless pages were chosen', () async {
      final d = await read(textId);
      Object? layout() => (d.page.last('style')['settings']! as Map)['layout'];
      expect(layout(), 'auto');
      d.session.setWindow(barsBeside: true, screenReader: true);
      expect(layout(), 'scroll');
      services.settings.setReader({'layout': 'one'});
      expect(layout(), 'one');
      // Its bars are always there: nothing hides them.
      d.session.toggleBars();
      expect((d.session.bars.value, d.session.skim.value), (true, false));
    });

    test('a chapter that can’t be had says so, with a way to try again', () async {
      final d = await read(bookId);
      library.online = false;
      d.session.go(packPosition(3, 0));
      await settle();
      final error = d.page.last('chapterError');
      expect(error['index'], 3);
      expect(error['message'], contains('isn’t on this device yet'));
      library.online = true;
      d.page.emit('retry', {'chapter': 3});
      await settle();
      expect(d.page.last('chapter')['index'], 3);
    });

    test('a link goes out only when it is one', () async {
      final d = await read(bookId);
      final out = <Uri>[];
      d.session.onLink = out.add;
      for (final href in ['https://example.org/a', 'javascript:alert(1)', 'file:///etc/hosts']) {
        d.page.emit('link', {'href': href, 'external': true, 'chapter': 0});
      }
      expect(out.map((u) => '$u'), ['https://example.org/a']);
      final folder = services.source.bookFolder(bookId, 'c0.xhtml', null);
      d.page.emit('link', {'href': '${folder}c2.xhtml', 'external': true, 'chapter': 0});
      await settle();
      expect(d.session.position.value, packPosition(2, 0));
      expect(d.session.back.value, 0);
    });

    test('nonsense from the page is only nonsense', () async {
      final d = await read(textId);
      for (final m in <PageMessage>[
        {'type': 'page'},
        {'type': 'page', 'chapter': 'x', 'first': double.nan, 'last': -4},
        {'type': 'select', 'done': true, 'start': '1'},
        {'type': 'need', 'chapter': 99},
        {'type': 'mark', 'id': 7},
        {'type': 'link'},
        {'type': null},
      ]) {
        d.session.onPage(m);
      }
      await settle();
      expect(d.session.phase.value, ReadingPhase.open);
    });
  });

  group('listening', () {
    test('starts at the place and tells the page each word', () async {
      stoodAt(textId, {'progress': 0.4, 'lastWordIndex': 245});
      final d = await read(textId);
      d.session.listen();
      await settle();
      expect(library.engine.last, startsWith('beta45 beta46'));
      library.engine.reach(3);
      expect(d.session.voiceAt.value, 248);
      expect(d.session.position.value, 248);
      expect(d.page.last('speak')['word'], 248);
      expect(d.page.last('speak')['sentence'], [240, 249]);
    });

    test('the page turns with the voice', () async {
      final d = await read(textId);
      d.session.listen();
      await settle();
      library.engine.reach(41);
      await settle();
      expect(d.session.page.value.first, 40);
      expect(d.session.voice.value.away, isFalse);
    });

    test('looking elsewhere leaves the voice alone, and there is a way back', () async {
      final d = await read(textId);
      d.session.listen();
      await settle();
      library.engine.reach(2);
      d.page.turn(1);
      expect(d.session.voice.value.away, isTrue);
      expect(d.session.position.value, 2);
      library.engine.reach(3);
      expect(d.page.last('speak')['follow'], isFalse);
      d.session.backToVoice();
      await settle();
      expect(d.session.page.value.first, 0);
      expect(d.session.voice.value.away, isFalse);
    });

    test('one tap calls the controls, also on a word; two send the voice there', () async {
      final d = await read(textId);
      d.session.listen();
      await settle();
      d.page.tap(word: 25);
      await settle();
      expect(d.session.skim.value, isTrue);
      expect(library.engine.last, startsWith('Alpha0'));
      d.page.emit('leaveSkim');
      d.page.tap(word: 25, twice: true);
      await settle();
      expect(library.engine.last, startsWith('alpha25'));
      expect(d.session.skim.value, isFalse);
      // A mouse has no swipe to protect: one click is enough.
      d.page.tap(word: 12, mouse: true);
      await settle();
      expect(library.engine.last, startsWith('alpha12'));
      // Beside the words there is nothing to hear.
      d.page.tap(twice: true);
      expect(d.session.skim.value, isTrue);
    });

    test('a sentence back and on, playing or paused', () async {
      final d = await read(textId);
      d.session.listen();
      await settle();
      library.engine.reach(14);
      d.session.sentence(1);
      await settle();
      expect(library.engine.last, startsWith('Alpha20'));
      d.session.pause();
      d.session.sentence(-1);
      await settle();
      expect(d.session.voiceAt.value, 10);
      expect(d.session.isSpeaking, isFalse);
      d.session.listen();
      await settle();
      expect(library.engine.last, startsWith('Alpha10'));
    });

    test('goes on over a chapter without words; note numbers are silent', () async {
      final d = await read(bookId);
      d.session.listen();
      await settle();
      expect(library.engine.lang, 'it');
      library.engine
        ..fireStart()
        ..fireComplete();
      await settle();
      expect(library.engine.last, startsWith('Two begins here.'));
      library.engine.reach(2);
      // "here." is the fourth word: the number before it counts.
      expect(d.session.position.value, packPosition(2, 3));
    });

    test('to the end: the document is finished', () async {
      final d = await read(textId);
      d.session.listen(590);
      await settle();
      library.engine
        ..fireStart()
        ..fireComplete();
      await settle();
      expect(d.session.finished.value, isTrue);
      expect(d.session.voice.value.on, isFalse);
      d.session.hidden();
      await settle();
      expect(library.sent.last['progress'], 1);
    });

    test('the sleep timer stops at the end of the chapter', () async {
      final d = await read(textId);
      d.session.listen(150);
      await settle();
      d.session.setSleep((kind: SleepKind.chapter, minutes: 0));
      library.engine.reach(49);
      expect(d.session.voice.value.playing, isTrue);
      library.engine.reach(50);
      expect(d.session.voice.value.playing, isFalse);
      expect(d.session.voice.value.sleep, isNull);
      expect(d.session.voiceAt.value, 200);
      expect(d.session.toasts.now!.text, contains('sleep timer'));
    });

    test('a phone without the language says so, in the bar', () async {
      library.engine.speaks = {'en'};
      final d = await read(bookId, listen: true);
      expect(d.session.voice.value.playing, isFalse);
      expect(d.session.voice.value.message, contains('no voice for Italian'));
    });

    test('with the page out of sight the voice goes on without it', () async {
      final d = await read(bookId, listen: true);
      d.session.hidden();
      final told = d.page.sent.length;
      library.engine
        ..reach(5)
        ..fireComplete();
      await settle();
      expect(library.engine.last, startsWith('Two begins'));
      expect(d.page.sent.skip(told).where((m) => m['type'] == 'speak'), isEmpty);
      d.session.returned();
      await settle();
      expect(d.page.last('speak')['chapter'], 2);
    });
  });

  group('bookmarks and highlights', () {
    test('a bookmark goes and comes back', () async {
      final d = await read(textId);
      d.page.emit('corner');
      expect(d.session.bookmarked, isTrue);
      expect(d.page.last('ribbon')['on'], isTrue);
      d.session.bookmark();
      expect(d.session.bookmarked, isFalse);
      d.session.toasts.undo();
      expect(d.session.bookmarked, isTrue);
      d.session.hidden();
      await settle();
      expect(library.marks.last['kind'], 'bookmark');
      expect(library.marks.last['deletedAt'], isNull);
    });

    test('words are coloured, noted, and taken back with Undo', () async {
      final d = await read(textId);
      d.page.select(5, 8, 'alpha5 alpha6 alpha7 alpha8');
      d.session.highlight('green');
      final a = d.session.markList.value.single;
      expect((a.wordStart, a.wordEnd, a.color), (5, 8, 'green'));
      expect(a.excerpt, 'alpha5 alpha6 alpha7 alpha8');
      expect((d.page.last('marks')['items']! as List).single['color'], 'green');
      d.session
        ..saveNote(a.id, 'Look this up ')
        ..remove(a.id);
      expect(d.session.markList.value, isEmpty);
      d.session.toasts.undo();
      expect(d.session.markList.value.single.note, 'Look this up');
      expect(d.session.notesMarkdown(), contains('Look this up'));
    });

    test('a note on fresh words makes the highlight first', () async {
      final d = await read(textId);
      d.page.select(5, 8, 'alpha5 …');
      final id = d.session.noteTarget();
      expect(d.session.markOf(id!)!.isHighlight, isTrue);
      expect(d.session.selection.value, isNull);
    });
  });

  group('around it', () {
    test('search finds, goes there, and leaves the way back', () async {
      final d = await read(textId);
      await d.session.find('GAMMA12 gamma13');
      final now = d.session.search.value;
      expect(now.hits, hasLength(1));
      d.session.openHit(0);
      await settle();
      expect(d.session.position.value, 412);
      expect(d.page.last('go')['flash'], [412, 413]);
      expect(d.session.back.value, 0);
    });

    test('a page is found by its number, and one that isn’t there is not', () async {
      final d = await read(textId);
      expect(d.session.goToPage('3'), isTrue);
      expect(d.session.goToPage('99'), isFalse);
      await settle();
      expect(d.session.position.value, 400);
    });

    test('“Catch me up” after days, and only with something to catch up on', () async {
      stoodAt(textId, {'progress': 0.4, 'lastWordIndex': 245});
      final early = await read(textId);
      expect(early.session.canCatchUp, isFalse);
      expect(early.session.recapOffered.value, isFalse);
      stoodAt(textId, {'progress': 0.6, 'lastWordIndex': 360});
      final late = await read(textId);
      expect(late.session.recapOffered.value, isTrue);
      stoodAt(textId, {'progress': 0.6, 'lastWordIndex': 360}, '2026-12-24T09:00:00.000Z');
      final today = await read(textId);
      expect(today.session.recapOffered.value, isFalse);
    });

    test('original pages are a look, not a move; Listen leads back to the text', () async {
      stoodAt(textId, {'progress': 0.4, 'lastWordIndex': 245});
      final d = await read(textId);
      d.session.showOriginal();
      expect(d.session.original.value, 2);
      d.session.turn(1);
      expect((d.session.original.value, d.session.position.value), (3, 245));
      d.session.listen();
      await settle();
      expect(d.session.original.value, isNull);
      expect(library.engine.last, startsWith('Gamma0'));
      expect(d.session.toasts.now!.text, contains('flowing text'));
    });

    test('Back closes the innermost thing first', () async {
      final d = await read(textId);
      d.session.setSkim(true);
      d.page.select(5, 8, 'words');
      expect(d.session.escape(), isTrue);
      expect((d.session.selection.value, d.session.skim.value), (null, true));
      expect(d.session.escape(), isTrue);
      expect(d.session.skim.value, isFalse);
      expect(d.session.escape(), isFalse);
    });

    test('keys', () async {
      final d = await read(textId);
      final opened = <String>[];
      d.session.onOpen = opened.add;
      expect(d.session.key('ArrowRight'), isTrue);
      await settle();
      expect(d.session.page.value.first, 40);
      d.session
        ..key('/')
        ..key('t')
        ..key('s');
      expect(opened, ['search', 'contents', 'study']);
      d.session.key(' ');
      await settle();
      expect(d.session.isSpeaking, isTrue);
      expect(d.session.key('x'), isFalse);
    });
  });

  group('without a connection', () {
    Future<void> kept() =>
        Future<void>.delayed(const Duration(milliseconds: 1900)).then((_) => settle());

    for (final id in [textId, bookId]) {
      test('$id: what was opened once opens again, at the place', () async {
        final first = await read(id);
        await kept();
        first.page.turn(1);
        first.session.close();
        await settle();

        library.online = false;
        final d = await read(id, on: await library.services());
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(d.session.phase.value, ReadingPhase.open);
        expect(d.session.offline.value, isTrue);
        expect(d.session.position.value, 40);
        d.session.listen();
        await settle();
        expect(library.engine.spoken, isNotEmpty);
      });
    }

    test('what was never opened says what to do', () async {
      library.online = false;
      final d = await read(textId);
      expect(d.session.problem.value!.kind, ProblemKind.offline);
      expect(d.session.problem.value!.text, contains('Connect once'));
      library.online = true;
      d.session.retry();
      await settle();
      expect(d.session.phase.value, ReadingPhase.open);
    });

    test('read on elsewhere meanwhile: this phone\'s place waits until it is opened', () async {
      final d = await read(textId);
      library.online = false;
      d.page.turn(1);
      d.session.close();
      await settle();
      library.online = true;
      stoodAt(textId, {'progress': 0.8, 'lastWordIndex': 500}, '2026-01-01T10:00:00.000Z');
      final later = await library.services();
      await Outbox(later, isOpen: (_) => false).send();
      expect(library.sent, isEmpty);
      final again = await read(textId, on: later);
      await settle();
      expect(again.session.position.value, 40);
      expect(again.session.back.value, 500);
    });

    test('a place from then is sent when the server is back', () async {
      final d = await read(textId);
      library.online = false;
      d.page.turn(1);
      d.session.bookmark();
      d.session.close();
      await settle();
      expect(library.sent, isEmpty);
      library.online = true;
      final later = await library.services();
      await Outbox(later, isOpen: (_) => false).send();
      expect(library.sent.single['lastWordIndex'], 40);
      expect(library.sent.single['at'], isNotNull);
      expect(library.marks.single['kind'], 'bookmark');
    });
  });

  test('a document that is prepared opens by itself; one that failed says why', () async {
    var ready = false;
    library.rows[0] = row(textId, 'Ghost imaging', status: 'embedding', more: {'progress': 0.6});
    final text = library.routes['GET /api/documents/$textId/text']!;
    library.routes['GET /api/documents/$textId/text'] = (r) =>
        ready ? text(r) : jsonResponse({'error': 'not ready'}, 409);
    final d = await read(textId);
    expect(d.session.phase.value, ReadingPhase.preparing);
    expect(d.session.doc.value.ingestProgress, 0.6);
    // There is text before the server is through with it.
    ready = true;
    await Future<void>.delayed(const Duration(milliseconds: 3200));
    await settle();
    expect(d.session.phase.value, ReadingPhase.open);
    expect(d.session.doc.value.isProcessing, isTrue);

    library.rows[1] = row(bookId, 'Un libro', type: 'epub', status: 'failed', more: {
      'ingestError': 'file is encrypted',
    });
    library.routes['GET /api/documents/$bookId/epub-manifest'] = (_) =>
        jsonResponse({'error': 'failed'}, 409);
    final locked = await read(bookId);
    expect(locked.session.problem.value!.kind, ProblemKind.failed);
    expect(locked.session.problem.value!.text, contains('locked with a password'));
  });
}
