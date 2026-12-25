// Speaks a stream of words through a SpeechEngine and says which word is
// being spoken.
//
// HOW IT KNOWS THE WORD
// 1. The engine reports the characters it is about to speak (Android
//    `onRangeStart`, iOS `willSpeakRange`); the chunk's offsets turn that
//    into a word.
// 2. Some engines never report ranges. Then the position is estimated from
//    the time and the voice's pace, in characters so that long words take
//    longer, until the first real range event retires the estimate.
// 3. Every chunk starts at its first word again.
//
// LATE EVENTS: after a stop or a jump, events of the utterance before can
// still be on their way. Each start gets its own number ([_run]); ranges
// carry their text and are matched with the chunk; a completion only counts
// once this utterance has started.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../data/settings_controller.dart' show VoiceChoice;
import 'books.dart';
import 'speech_engine.dart';
import 'tts_chunks.dart';
import 'wpm.dart';

/// Why the voice fell silent by itself.
enum PlayEnd {
  /// The last word was spoken.
  end,

  /// It came to [TtsPlayer.limit].
  limit,
}

/// How it speaks. [lang] is the document's language ("en", "it"), for when
/// no voice was chosen.
typedef VoiceSettings = ({
  VoiceChoice? voice,
  String lang,
  int wpm,
  double pitch,
});

class TtsPlayer {
  TtsPlayer(
    this.engine, {
    VoicePace? pace,
    TargetPlatform? platform,
    DateTime Function()? clock,
    this.tick = const Duration(milliseconds: 100),
    this.patience = const Duration(seconds: 8),
  }) : _pace = pace ?? VoicePace(),
       _platform = platform ?? defaultTargetPlatform,
       _now = clock ?? DateTime.now {
    engine
      ..onStart = _handleStart
      ..onComplete = _handleComplete
      ..onProgress = _handleProgress
      ..onError = _handleError;
  }

  final SpeechEngine engine;
  final VoicePace _pace;
  final TargetPlatform _platform;
  final DateTime Function() _now;
  final Duration tick;

  /// How long an utterance may take to start before it counts as failed (a
  /// voice from the network needs a moment).
  final Duration patience;

  /// The word being spoken, as an index in the stream.
  void Function(int word)? onWord;
  void Function(PlayEnd why)? onEnd;

  /// The engine failed; it is silent now. A sentence for the person.
  void Function(String message)? onError;

  /// Stops before this word. May be set while speaking; between two
  /// sentences, so that nothing is cut off.
  int? limit;

  int _run = 0;
  WordStream? _stream;
  VoiceSettings? _settings;
  VoiceSettings? _applied;
  TtsChunk? _chunk;
  double _rate = 0.5;
  bool _started = false;
  late DateTime _issuedAt = _now();
  DateTime? _startedAt;
  int _word = -1;
  bool _ranges = false;
  Timer? _ticker;
  Timer? _watch;

  /// A completion this soon after `speak`, without a start, belongs to the
  /// utterance before.
  static const _stale = Duration(milliseconds: 1500);

  bool get isPlaying => _chunk != null;

  /// Speaks [stream] from word [from] on.
  Future<void> play(WordStream stream, int from, VoiceSettings settings) async {
    final run = ++_run;
    _halt();
    await _quietly(engine.stop);
    if (run != _run) return; // paused, or sent elsewhere, meanwhile
    _stream = stream;
    _settings = settings;
    final problem = await _apply(settings);
    if (run != _run) return;
    if (problem != null) {
      onError?.call(problem);
      return;
    }
    _word = -1;
    _speak(run, from);
  }

  Future<void> stop() {
    _run++;
    _halt();
    return _quietly(engine.stop);
  }

  void dispose() {
    _run++;
    _halt();
    unawaited(_quietly(engine.stop));
    engine
      ..onStart = null
      ..onComplete = null
      ..onProgress = null
      ..onError = null;
  }

  // ---- inside --------------------------------------------------------------------

  Future<void> _quietly(Future<void> Function() call) async {
    try {
      await call();
    } on Object catch (e) {
      debugPrint('Speech engine: $e');
    }
  }

  void _halt() {
    _chunk = null;
    _ticker?.cancel();
    _ticker = null;
    _watch?.cancel();
    _watch = null;
  }

  String get _voiceKey {
    final s = _settings!;
    return s.voice?.name ?? 'default ${s.lang}';
  }

  /// Null, or why this voice can't be used.
  Future<String?> _apply(VoiceSettings s) async {
    final before = _applied;
    try {
      if (before == null || before.voice != s.voice || before.lang != s.lang) {
        _applied = null;
        _ranges = false;
        if (!await engine.setVoice(s.voice, s.lang)) {
          return 'This phone has no voice for ${languageName(s.lang)} yet. '
              'Add one in the phone’s text-to-speech settings.';
        }
      }
      if (before?.pitch != s.pitch) await engine.setPitch(s.pitch);
      _applied = s;
      await _setRate();
    } on Object catch (e) {
      debugPrint('Speech settings: $e');
    }
    return null;
  }

  Future<void> _setRate() async {
    final next = speechRate(_settings!.wpm, _pace.of(_voiceKey), _platform);
    // Nobody should hear a small correction.
    if ((next / _rate - 1).abs() < 0.02 && _rate != 0.5) return;
    _rate = next;
    await engine.setRate(next);
  }

  void _speak(int run, int from) {
    final stream = _stream!;
    final until = limit;
    if (until != null && from >= until) return _end(PlayEnd.limit);
    final chunk = cutChunk(stream, from, limit: until);
    if (chunk == null) {
      return _end(
        until != null && until < stream.speech.length
            ? PlayEnd.limit
            : PlayEnd.end,
      );
    }
    _chunk = chunk;
    _started = false;
    _startedAt = null;
    _issuedAt = _now();
    _emit(chunk.first);
    unawaited(
      engine.speak(chunk.text).catchError((Object e) {
        if (run == _run) _fail('The voice couldn’t read this.');
      }),
    );
    _watch?.cancel();
    _watch = Timer(patience, () {
      if (run == _run && !_started) {
        _fail(
          'The voice didn’t start. Look at the phone’s text-to-speech '
          'settings, or choose another voice.',
        );
      }
    });
    if (!_ranges) _ticker ??= Timer.periodic(tick, (_) => estimate());
  }

  void _end(PlayEnd why) {
    _run++;
    _halt();
    onEnd?.call(why);
  }

  void _fail(String message) {
    _run++;
    _halt();
    unawaited(_quietly(engine.stop));
    onError?.call(message);
  }

  void _emit(int word) {
    if (word == _word) return;
    final until = limit;
    // The limit was set while this chunk was being spoken.
    if (until != null && word >= until) {
      unawaited(_quietly(engine.stop));
      _end(PlayEnd.limit);
      return;
    }
    _word = word;
    onWord?.call(word);
  }

  void _handleStart() {
    if (_chunk == null || _started) return;
    _started = true;
    _startedAt = _now();
    _watch?.cancel();
  }

  void _handleProgress(String text, int start, int end) {
    final chunk = _chunk;
    if (chunk == null || text != chunk.text) return;
    _ranges = true;
    _ticker?.cancel();
    _ticker = null;
    _handleStart();
    _emit(chunk.wordAt(start));
  }

  void _handleComplete() {
    final chunk = _chunk;
    if (chunk == null) return;
    if (!_started && _now().difference(_issuedAt) < _stale) return;
    final since = _startedAt;
    if (since != null) {
      _pace.learn(
        _voiceKey,
        chunk.words.length,
        _now().difference(since),
        VoicePace.multiplierOf(_rate, _platform),
      );
    }
    final run = _run;
    // The next one at once; what was learned counts from there.
    _speak(run, chunk.end);
    if (run == _run) unawaited(_quietly(_setRate));
  }

  void _handleError(String message) {
    if (_chunk == null) return;
    debugPrint('Speech engine: $message');
    _fail('The voice stopped. Try again, or choose another voice.');
  }

  /// One step of the estimate (public so that tests can drive it).
  @visibleForTesting
  void estimate() {
    final chunk = _chunk;
    if (_ranges || chunk == null) return;
    final ms = _now().difference(_startedAt ?? _issuedAt).inMilliseconds;
    final perMinute =
        _pace.of(_voiceKey) * VoicePace.multiplierOf(_rate, _platform);
    final perWord = (chunk.text.length + 1) / chunk.words.length;
    final at = (ms * perMinute * perWord / 60000).floor();
    // It holds at the chunk's last word until the engine says it is done.
    _emit(math.min(chunk.wordAt(at), chunk.last));
  }
}

const Map<String, String> _languages = {
  'en': 'English', 'it': 'Italian', 'de': 'German', 'fr': 'French', //
  'es': 'Spanish', 'pt': 'Portuguese', 'nl': 'Dutch', 'hi': 'Hindi',
  'bn': 'Bengali', 'ta': 'Tamil', 'ja': 'Japanese', 'zh': 'Chinese',
  'ko': 'Korean', 'ru': 'Russian', 'ar': 'Arabic', 'he': 'Hebrew',
  'el': 'Greek', 'fa': 'Persian', 'ur': 'Urdu', 'pl': 'Polish',
  'sv': 'Swedish', 'da': 'Danish', 'no': 'Norwegian', 'fi': 'Finnish',
  'tr': 'Turkish', 'cs': 'Czech', 'uk': 'Ukrainian', 'la': 'Latin',
};

/// "it" → "Italian".
String languageName(String lang) =>
    _languages[languageOf(lang)] ?? lang.toUpperCase();

/// "it-IT" → "it".
String languageOf(String locale) =>
    locale.toLowerCase().split(RegExp('[-_]')).first;
