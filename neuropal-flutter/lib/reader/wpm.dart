// Words per minute → the speech engine's rate.
//
// Engines have no "words per minute", only a multiplier where 1.0 is the
// voice's own pace, and every voice has its own. [VoicePace] times what is
// spoken and remembers it per voice; until a voice has been heard, 175 is
// what Google's and Samsung's voices do on prose.
//
//   Android  linear. flutter_tts doubles the value it is given, so 0.5 is
//            Android's 1.0.
//   iOS      0.5 is normal and 1.0 is about three times as fast: not linear.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const int kMinWpm = 80;
const int kMaxWpm = 450;
const int kDefaultWpm = 180;
const double kTypicalPace = 175;

int clampWpm(int wpm) => wpm.clamp(kMinWpm, kMaxWpm);

/// The value for `FlutterTts.setSpeechRate` that makes a voice of [pace]
/// (words per minute at its natural speed) speak [wpm].
double speechRate(int wpm, double pace, TargetPlatform platform) {
  final multiplier = clampWpm(wpm) / pace;
  if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
    return (multiplier <= 1 ? 0.5 * multiplier : 0.5 + 0.25 * (multiplier - 1))
        .clamp(0.1, 1.0);
  }
  return (multiplier / 2).clamp(0.1, 1.5);
}

/// How fast each voice really speaks, learned from listening to it.
class VoicePace {
  VoicePace([this._prefs]) {
    try {
      final saved = jsonDecode(_prefs?.getString(_key) ?? '{}');
      if (saved is! Map) return;
      for (final MapEntry(:key, :value) in saved.entries) {
        if (value case [final num words, final num minutes]
            when words > 0 && minutes > 0) {
          _heard['$key'] = (words.toDouble(), minutes.toDouble());
        }
      }
    } on FormatException {
      // Unreadable: listen again.
    }
  }

  static const _key = 'np.reader.pace';

  /// The typical value counts as this many words heard.
  static const _lean = 60;

  final SharedPreferences? _prefs;

  /// voice → (words, minutes they would have taken at its natural speed).
  final Map<String, (double, double)> _heard = {};

  double of(String voice) {
    final (words, minutes) = _heard[voice] ?? (0.0, 0.0);
    return ((words + _lean) / (minutes + _lean / kTypicalPace)).clamp(
      70.0,
      400.0,
    );
  }

  /// [words] were spoken in [time] at [multiplier] times the voice's own
  /// speed.
  void learn(String voice, int words, Duration time, double multiplier) {
    final natural = words / (time.inMilliseconds / 60000) / multiplier;
    // A pause, a call, a clock that jumped: no measure of a voice.
    if (words < 25 || !natural.isFinite || natural < 60 || natural > 450) {
      return;
    }
    var (w, m) = _heard[voice] ?? (0.0, 0.0);
    if (w > 1500) (w, m) = (w / 2, m / 2); // recent speech counts more
    _heard[voice] = (w + words, m + words / natural);
    while (_heard.length > 30) {
      _heard.remove(_heard.keys.first);
    }
    _prefs?.setString(
      _key,
      jsonEncode({
        for (final MapEntry(:key, :value) in _heard.entries)
          key: [value.$1.round(), double.parse(value.$2.toStringAsFixed(3))],
      }),
    );
  }

  /// The multiplier [speechRate] stands for.
  static double multiplierOf(double rate, TargetPlatform platform) =>
      platform == TargetPlatform.iOS || platform == TargetPlatform.macOS
      ? (rate <= 0.5 ? rate / 0.5 : 1 + (rate - 0.5) / 0.25)
      : math.max(0.01, rate * 2);
}
