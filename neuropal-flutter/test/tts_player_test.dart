// The voice's player: one utterance after the other, the word from the
// engine's ranges or from the clock, and events that come too late.

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/tts_player.dart';
import 'package:neuropal/reader/wpm.dart';

import 'helpers/fakes.dart';
import 'helpers/reading.dart';

void main() {
  late FakeSpeechEngine engine;
  late TtsPlayer player;
  late DateTime now;
  late List<int> words;
  late List<PlayEnd> ends;
  late List<String> errors;

  // Sentences of ten words: several utterances of at most 3000 characters.
  final book = streamOf([
    for (var i = 0; i < 1500; i++) i % 10 == 9 ? 'word$i.' : 'word$i',
  ]);
  const at = (voice: null, lang: 'en', wpm: 180, pitch: 1.0);

  TtsPlayer make([VoicePace? pace]) => TtsPlayer(
    engine,
    pace: pace,
    platform: TargetPlatform.android,
    clock: () => now,
  )
    ..onWord = words.add
    ..onEnd = ends.add
    ..onError = errors.add;

  setUp(() {
    engine = FakeSpeechEngine();
    now = DateTime(2026, 10, 23, 12);
    words = [];
    ends = [];
    errors = [];
    player = make();
  });
  tearDown(() => player.dispose());

  test('starts at the word it is given, whole sentences at a time', () async {
    await player.play(book, 15, at);
    expect(engine.spoken, hasLength(1));
    expect(engine.last, startsWith('word15 word16'));
    expect(engine.last, endsWith('.'));
    expect(words, [15]);
    expect(player.isPlaying, isTrue);
  });

  test('goes through the whole text and says when it is over', () async {
    await player.play(book, 0, at);
    for (var i = 0; i < 20 && ends.isEmpty; i++) {
      engine
        ..fireStart()
        ..fireComplete();
    }
    expect(engine.spoken.join(' ').split(' '), book.words);
    expect(ends, [PlayEnd.end]);
    expect(player.isPlaying, isFalse);
  });

  test('a range is the word, and the clock is silent from then on', () async {
    await player.play(streamOf(['alpha', 'beta', 'gamma.']), 0, at);
    engine
      ..fireStart()
      ..fireRange(6, 10);
    expect(words.last, 1);
    now = now.add(const Duration(seconds: 30));
    player.estimate();
    expect(words.last, 1);
    engine.fireRange(11, 16);
    expect(words.last, 2);
  });

  test('what an earlier utterance still says is ignored', () async {
    await player.play(streamOf(['alpha', 'beta', 'gamma.']), 0, at);
    engine
      ..fireStart()
      ..fireRange(6, 10, text: 'something from before');
    expect(words, [0]);
    // Its completion, too: this one hasn't begun.
    await player.play(book, 0, at);
    engine.fireComplete();
    expect(engine.spoken, hasLength(2));
    engine
      ..fireStart()
      ..fireComplete();
    expect(engine.spoken, hasLength(3));
  });

  test('without ranges the clock moves on, and waits at the last word', () async {
    await player.play(streamOf(['one', 'two', 'three', 'four.']), 0, at);
    engine.fireStart();
    now = now.add(const Duration(milliseconds: 750));
    player.estimate();
    expect(words.last, inInclusiveRange(1, 2));
    now = now.add(const Duration(minutes: 5));
    player.estimate();
    expect(words.last, 3);
    expect(ends, isEmpty);
  });

  test('the set speed is what is heard: the voice’s own pace is learned', () async {
    // This voice speaks 240 words a minute at its natural speed.
    final pace = VoicePace();
    player.dispose();
    player = make(pace);
    const natural = 240;
    await player.play(book, 0, at);
    for (var i = 0; i < 6; i++) {
      final n = engine.last.split(' ').length;
      final speed = VoicePace.multiplierOf(engine.rate!, TargetPlatform.android);
      engine.fireStart();
      now = now.add(
        Duration(milliseconds: (n / (natural * speed) * 60000).round()),
      );
      engine.fireComplete();
    }
    final heard =
        natural * VoicePace.multiplierOf(engine.rate!, TargetPlatform.android);
    expect(heard, closeTo(180, 8));
  });

  test('a limit set meanwhile ends it between two words', () async {
    await player.play(book, 0, at);
    engine
      ..fireStart()
      ..fireRange(0, 5);
    player.limit = 10;
    engine.reach(9);
    expect(ends, isEmpty);
    engine.reach(10);
    expect(ends, [PlayEnd.limit]);
    expect(words.last, 9);
    expect(player.isPlaying, isFalse);
  });

  test('stopping is silence, whatever still arrives', () async {
    await player.play(book, 0, at);
    await player.stop();
    engine
      ..fireStart()
      ..fireRange(0, 4)
      ..fireComplete();
    expect(engine.spoken, hasLength(1));
    expect(player.isPlaying, isFalse);
    expect(ends, isEmpty);
  });

  test('a phone without a voice for the language says which', () async {
    engine.speaks = {'en'};
    await player.play(book, 0, (voice: null, lang: 'it', wpm: 180, pitch: 1));
    expect(engine.spoken, isEmpty);
    expect(errors.single, contains('Italian'));
  });

  test('a voice that never starts, or breaks off, is said', () {
    fakeAsync((time) {
      player.play(book, 0, at);
      time.elapse(const Duration(seconds: 9));
      expect(errors.single, contains('didn’t start'));
      expect(player.isPlaying, isFalse);

      player.play(book, 0, at);
      time.flushMicrotasks();
      engine
        ..fireStart()
        ..fireError('synthesis failed');
      expect(errors.last, contains('The voice stopped'));
      expect(player.isPlaying, isFalse);
    });
  });

  test('silent words are passed over', () async {
    final s = streamOf(['Look', '[image]', 'here.']);
    await player.play(
      s.withSpeech(['Look', '', 'here.']),
      0,
      at,
    );
    expect(engine.last, 'Look here.');
    engine.reach(1);
    expect(words, [0, 2]);
  });
}
