// Cutting words into utterances: at sentences, never too long, and every
// character leads back to its word.

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/tts_chunks.dart';

import 'helpers/reading.dart';

void main() {
  test('ends where a sentence does', () {
    final s = streamOf('One two three. Four five six. Seven eight.'.split(' '));
    final c = cutChunk(s, 0, maxChars: 32)!;
    expect(c.text, 'One two three. Four five six.');
    expect((c.first, c.last, c.end), (0, 5, 6));
    expect(cutChunk(s, c.end, maxChars: 32)!.text, 'Seven eight.');
    expect(cutChunk(s, 8), isNull);
  });

  test('a sentence longer than an utterance is cut between words', () {
    final s = streamOf([for (var i = 0; i < 100; i++) 'word']);
    final c = cutChunk(s, 0, maxChars: 23)!;
    expect(c.text, 'word word word word');
    expect(c.end, 4);
  });

  test('characters lead back to words', () {
    final s = streamOf(['alpha', 'beta', 'gamma.']);
    final c = cutChunk(s, 0)!;
    expect([for (final i in [0, 4, 5, 6, 10, 11, 40]) c.wordAt(i)], [
      0, 0, 0, 1, 1, 2, 2, //
    ]);
  });

  test('a heading without a full stop doesn’t run into the text', () {
    final s = streamOf(['Results', 'We', 'found', 'it.'], breaks: {1});
    final c = cutChunk(s, 0)!;
    expect(c.text, 'Results. We found it.');
    expect(c.wordAt(9), 1);
  });

  test('silent words take no room, and a limit is the end', () {
    final s = streamOf(['Look', '[image]', 'here.', 'More.']);
    final quiet = s.withSpeech(['Look', '', 'here.', 'More.']);
    expect(cutChunk(quiet, 0)!.words, [0, 2, 3]);
    expect(cutChunk(quiet, 0, limit: 3)!.text, 'Look here.');
    expect(cutChunk(quiet, 1, limit: 2), isNull);
  });
}
