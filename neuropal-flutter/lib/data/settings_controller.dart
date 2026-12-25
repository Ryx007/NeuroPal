// App-wide preferences that are not part of the appearance object: the demo
// library, how the reader looks, how the voice speaks, what is kept on this
// phone. Every setter saves at once, so nothing is lost if Android stops the
// app.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../reader/core/reader_core.dart';
import '../reader/tts_player.dart' show languageOf;
import '../reader/wpm.dart';

/// A TTS voice as the person picked it (enough to select it again later).
@immutable
class VoiceChoice {
  const VoiceChoice({required this.name, required this.locale, this.identifier});

  static VoiceChoice? fromJson(Object? json) => json is Map
      ? VoiceChoice(
          name: '${json['name'] ?? ''}',
          locale: '${json['locale'] ?? ''}',
          identifier: json['identifier'] as String?,
        )
      : null;

  final String name;
  final String locale;

  /// iOS voice identifier (Android voices are addressed by name).
  final String? identifier;

  Map<String, String> toJson() => {
    'name': name,
    'locale': locale,
    'identifier': ?identifier,
  };

  @override
  bool operator ==(Object other) =>
      other is VoiceChoice &&
      other.name == name &&
      other.locale == locale &&
      other.identifier == identifier;

  @override
  int get hashCode => Object.hash(name, locale, identifier);
}

class SettingsController extends ChangeNotifier {
  SettingsController(this._prefs)
    : _demoMode = _prefs.getBool(_kDemo) ?? false,
      _keepDocuments = _prefs.getBool(_kKeep) ?? true,
      _sayEquations = _prefs.getBool(_kEquations) ?? true,
      _wpm = clampWpm(_prefs.getInt(_kWpm) ?? kDefaultWpm),
      _pitch = (_prefs.getDouble(_kPitch) ?? 1).clamp(0.5, 1.5),
      _brightness = _prefs.getDouble(_kBrightness)?.clamp(0.0, 1.0) {
    _reader = ReaderSettings.fromJson(_json(_kReader) ?? _oldReader());
    final voices = _json(_kVoices);
    if (voices is Map) {
      for (final MapEntry(:key, :value) in voices.entries) {
        final v = VoiceChoice.fromJson(value);
        if (v != null && v.name.isNotEmpty) _voices['$key'] = v;
      }
    } else {
      // The one voice of the app before voices were kept per language.
      final old = VoiceChoice.fromJson(_json('np.reader.voice'));
      if (old != null && old.name.isNotEmpty) {
        _voices[languageOf(old.locale)] = old;
      }
    }
  }

  static const _kDemo = 'np.demoMode';
  static const _kKeep = 'np.keepDocuments';
  static const _kReader = 'np.reader.look';
  static const _kWpm = 'np.reader.wpm';
  static const _kPitch = 'np.reader.pitch';
  static const _kVoices = 'np.reader.voices';
  static const _kEquations = 'np.reader.equations';
  static const _kBrightness = 'np.reader.brightness';

  final SharedPreferences _prefs;

  bool _demoMode;
  bool _keepDocuments;
  bool _sayEquations;
  int _wpm;
  double _pitch;
  double? _brightness;
  late ReaderSettings _reader;
  final Map<String, VoiceChoice> _voices = {};

  Object? _json(String key) {
    try {
      return jsonDecode(_prefs.getString(key) ?? 'null');
    } on FormatException {
      return null; // a corrupt value just means the default
    }
  }

  /// What the app kept before the shared reader.
  Map<String, Object?> _oldReader() => {
    'font': switch (_prefs.getString('np.reader.font')) {
      'Atkinson Hyperlegible' => 'atkinson',
      'Lora' || 'Fraunces' => 'serif',
      _ => 'skin',
    },
    'size': ?_prefs.getDouble('np.reader.fontSize'),
    'lineHeight': ?_prefs.getDouble('np.reader.lineHeight'),
  };

  /// "Demo library (offline)": bundled samples instead of the server. Only
  /// when asked for; the app never fakes data by itself.
  bool get demoMode => _demoMode;

  /// Opened documents stay readable without a connection.
  bool get keepDocuments => _keepDocuments;

  /// The voice says "equation" for one; else nothing.
  bool get sayEquations => _sayEquations;

  /// Words a minute, for the voice and for "35 min left".
  int get wpm => _wpm;
  double get pitch => _pitch;

  /// The screen while the reader is open; null = the phone's own.
  double? get brightness => _brightness;
  ReaderSettings get reader => _reader;

  /// The voice picked for a language; null = the phone's own for it.
  VoiceChoice? voiceFor(String lang) => _voices[languageOf(lang)];

  void _changed(Future<bool> saved) {
    unawaited(saved);
    notifyListeners();
  }

  void setDemoMode(bool value) {
    if (value == _demoMode) return;
    _demoMode = value;
    _changed(_prefs.setBool(_kDemo, value));
  }

  void setKeepDocuments(bool value) {
    if (value == _keepDocuments) return;
    _keepDocuments = value;
    _changed(_prefs.setBool(_kKeep, value));
  }

  void setSayEquations(bool value) {
    if (value == _sayEquations) return;
    _sayEquations = value;
    _changed(_prefs.setBool(_kEquations, value));
  }

  void setWpm(int value) {
    final v = clampWpm(value);
    if (v == _wpm) return;
    _wpm = v;
    _changed(_prefs.setInt(_kWpm, v));
  }

  void setPitch(double value) {
    final v = (value.clamp(0.5, 1.5) * 10).round() / 10;
    if (v == _pitch) return;
    _pitch = v;
    _changed(_prefs.setDouble(_kPitch, v));
  }

  void setBrightness(double? value) {
    if (value == _brightness) return;
    _brightness = value;
    _changed(
      value == null
          ? _prefs.remove(_kBrightness)
          : _prefs.setDouble(_kBrightness, value),
    );
  }

  void setVoice(String lang, VoiceChoice? voice) {
    final key = languageOf(lang);
    if (_voices[key] == voice) return;
    if (voice == null) {
      _voices.remove(key);
    } else {
      _voices[key] = voice;
    }
    _changed(
      _prefs.setString(
        _kVoices,
        jsonEncode({for (final e in _voices.entries) e.key: e.value.toJson()}),
      ),
    );
  }

  /// Changes some of how the reader looks and behaves.
  void setReader(Map<String, Object?> change) =>
      restoreReader(_reader.patch(change));

  void restoreReader(ReaderSettings settings) {
    if (settings == _reader) return;
    _reader = settings;
    _changed(_prefs.setString(_kReader, jsonEncode(settings.toJson())));
  }
}
