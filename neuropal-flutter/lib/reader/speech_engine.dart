// The on-device speech engine behind a small interface.
//
// WHY an interface: the playback logic (utterances, word sync, the estimate)
// lives in TtsPlayer and is tested with a fake engine; FlutterTtsEngine is
// the thin real adapter around flutter_tts. All voices are the device's own.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../data/settings_controller.dart';
import 'tts_player.dart' show languageOf;

/// A voice as reported by the engine.
class TtsVoice {
  const TtsVoice({
    required this.name,
    required this.locale,
    this.identifier,
    this.quality,
    this.networkRequired = false,
  });

  final String name;
  final String locale;
  final String? identifier;

  /// Engine wording: "very high", "high", "normal", "enhanced", "premium"…
  final String? quality;

  /// Android voices that stream from a server.
  final bool networkRequired;

  VoiceChoice toChoice() =>
      VoiceChoice(name: name, locale: locale, identifier: identifier);

  /// For sorting: the best on-device quality first.
  int get score {
    final q = (quality ?? '').toLowerCase();
    final better = RegExp(
      'enhanced|premium|neural|natural',
      caseSensitive: false,
    );
    return (q.contains('premium') || q == 'very high' ? 120 : 0) +
        (q.contains('enhanced') || q == 'high' ? 100 : 0) +
        (better.hasMatch(name) ? 50 : 0) -
        (networkRequired ? 30 : 0);
  }
}

typedef ProgressCallback = void Function(String text, int start, int end);

abstract class SpeechEngine {
  /// Engine events. Set once by TtsPlayer.
  VoidCallback? onStart;
  VoidCallback? onComplete;
  ProgressCallback? onProgress;
  void Function(String message)? onError;

  Future<void> setRate(double rate);
  Future<void> setPitch(double pitch);

  /// [voice], or the engine's own for [lang] ("it"). False when the phone
  /// has none for that language.
  Future<bool> setVoice(VoiceChoice? voice, String lang);

  /// Starts speaking [text], replacing whatever was being spoken. Returns
  /// as soon as the engine accepted it; completion arrives via [onComplete].
  Future<void> speak(String text);
  Future<void> stop();
  Future<List<TtsVoice>> voices();
}

/// The country a language is asked for with, where the phone's own doesn't
/// say.
const Map<String, String> _homes = {
  'en': 'en-US', 'it': 'it-IT', 'de': 'de-DE', 'fr': 'fr-FR', 'es': 'es-ES', //
  'pt': 'pt-PT', 'nl': 'nl-NL', 'hi': 'hi-IN', 'bn': 'bn-IN', 'ta': 'ta-IN',
  'ja': 'ja-JP', 'zh': 'zh-CN', 'ko': 'ko-KR', 'ru': 'ru-RU', 'el': 'el-GR',
  'he': 'he-IL', 'pl': 'pl-PL', 'sv': 'sv-SE', 'da': 'da-DK', 'no': 'nb-NO',
  'fi': 'fi-FI', 'tr': 'tr-TR', 'cs': 'cs-CZ', 'uk': 'uk-UA',
};

class FlutterTtsEngine extends SpeechEngine {
  final FlutterTts _tts = FlutterTts();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= () async {
    _tts.setStartHandler(() => onStart?.call());
    _tts.setCompletionHandler(() => onComplete?.call());
    _tts.setProgressHandler((text, start, end, word) {
      onProgress?.call(text, start, end);
    });
    _tts.setErrorHandler((message) => onError?.call('$message'));
    // Completion arrives through the handler above; speak() must not wait
    // for it (iOS never resolves that future after stop()).
    await _tts.awaitSpeakCompletion(false);
    if (Platform.isIOS) {
      await _tts.setSharedInstance(true);
      // Play even with the silent switch on, like an audiobook.
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        [
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
        ],
        IosTextToSpeechAudioMode.spokenAudio,
      );
    }
  }();

  @override
  Future<void> setRate(double rate) async {
    await _init();
    await _tts.setSpeechRate(rate);
  }

  @override
  Future<void> setPitch(double pitch) async {
    await _init();
    await _tts.setPitch(pitch);
  }

  @override
  Future<bool> setVoice(VoiceChoice? voice, String lang) async {
    await _init();
    if (voice != null) return await _tts.setVoice(voice.toJson()) != 0;
    final code = languageOf(lang);
    final own = PlatformDispatcher.instance.locale;
    for (final tag in {
      if (own.languageCode == code) own.toLanguageTag(),
      ?_homes[code],
      code,
    }) {
      if (await _tts.isLanguageAvailable(tag) == true) {
        await _tts.setLanguage(tag);
        return true;
      }
    }
    return false;
  }

  @override
  Future<void> speak(String text) async {
    await _init();
    await _tts.speak(text);
  }

  @override
  Future<void> stop() async {
    await _init();
    await _tts.stop();
  }

  @override
  Future<List<TtsVoice>> voices() async {
    await _init();
    final raw = await _tts.getVoices;
    return [
      if (raw is List)
        for (final v in raw)
          if (v is Map && '${v['name'] ?? ''}'.isNotEmpty)
            TtsVoice(
              name: '${v['name']}',
              locale: '${v['locale'] ?? ''}',
              identifier: v['identifier'] as String?,
              quality: v['quality'] as String?,
              networkRequired: '${v['network_required']}' == '1',
            ),
    ]..sort((a, b) {
      final d = b.score - a.score;
      return d != 0 ? d : a.name.compareTo(b.name);
    });
  }
}
