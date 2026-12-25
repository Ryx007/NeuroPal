// Cutting a stream of spoken words into utterances, one at a time.
//
// Android's TextToSpeech rejects utterances over about 4000 characters, and
// a book is one enormous string. An utterance ends where a sentence does, so
// the short silence between two of them is where a reader would breathe.
//
// Each chunk remembers where every spoken word starts in its text. The
// engine reports a CHARACTER offset; [TtsChunk.wordAt] turns that back into
// the word, which is what the highlight, the place and the page go by.

import 'books.dart';

/// Characters per utterance, at most.
const int kTtsChunkChars = 3000;

final RegExp _endsOpen = RegExp(r'[\p{L}\p{N}]$', unicode: true);

class TtsChunk {
  const TtsChunk._(this.text, this.words, this.offsets, this.end);

  final String text;

  /// The spoken words, as indexes in the stream (silent ones are left out).
  final List<int> words;

  /// Where each of them starts in [text].
  final List<int> offsets;

  /// The first word after the chunk.
  final int end;

  int get first => words.first;
  int get last => words.last;

  /// The word a character offset falls in: the last that starts at or
  /// before it.
  int wordAt(int offset) {
    var lo = 0;
    var hi = offsets.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (offsets[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return words[lo];
  }
}

/// The utterance that starts at word [from], never past [limit]. Null when
/// there is nothing left to say.
TtsChunk? cutChunk(
  WordStream stream,
  int from, {
  int? limit,
  int maxChars = kTtsChunkChars,
}) {
  final speech = stream.speech;
  final to = limit == null || limit > speech.length ? speech.length : limit;
  final text = StringBuffer();
  final words = <int>[];
  final offsets = <int>[];
  // After the last sentence that ended: words so far, characters so far.
  ({int words, int chars, int end})? sentence;

  var i = from < 0 ? 0 : from;
  for (; i < to; i++) {
    var word = speech[i];
    if (word.isNotEmpty) {
      // A heading or a caption without a full stop runs into what follows.
      final closes =
          i + 1 >= speech.length || stream.paraOf[i + 1] != stream.paraOf[i];
      if (closes && _endsOpen.hasMatch(word)) word = '$word.';
      if (words.isNotEmpty && text.length + word.length + 1 > maxChars) break;
      if (words.isNotEmpty) text.write(' ');
      offsets.add(text.length);
      words.add(i);
      text.write(word);
    }
    if (stream.ends[i] == 1 && words.isNotEmpty) {
      sentence = (words: words.length, chars: text.length, end: i + 1);
    }
  }
  if (words.isEmpty) return null;
  final cut = sentence;
  // Full: back to the end of the last whole sentence.
  if (i < to && cut != null) {
    return TtsChunk._(
      text.toString().substring(0, cut.chars),
      words.sublist(0, cut.words),
      offsets.sublist(0, cut.words),
      cut.end,
    );
  }
  return TtsChunk._(text.toString(), words, offsets, i);
}
