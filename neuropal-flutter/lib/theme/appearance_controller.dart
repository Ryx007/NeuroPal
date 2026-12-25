// Owns the person's appearance object (skin, the settings of each, Pal, Home)
// and the palette resolved from it.
//
// The whole normalised object is saved on the device after every change;
// look_sync.dart keeps it in step with the account.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'appearance.dart';
import 'classic_palette.dart';
import 'np_style.dart';
import 'pal.dart';
import 'signal_palette.dart';
import 'token_palette.dart';

class AppearanceController extends ChangeNotifier {
  AppearanceController({required SharedPreferences prefs}) : _prefs = prefs {
    Object? saved;
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        saved = jsonDecode(raw);
      } on FormatException {
        saved = null; // corrupt → defaults (normalizeAppearance repairs)
      }
    }
    _apply(normalizeAppearance(saved));
  }

  static const _key = 'np.appearance';

  final SharedPreferences _prefs;

  late Appearance _appearance;
  late TokenPalette _palette;
  NpStyle? _style;
  NpStyle? _stillStyle;

  Appearance get appearance => _appearance;
  TokenPalette get palette => _palette;

  /// The style for widgets; [reduceMotion] = the OS setting.
  NpStyle style({required bool reduceMotion}) => reduceMotion
      ? (_stillStyle ??= NpStyle.fromPalette(_palette, reduceMotion: true))
      : (_style ??= NpStyle.fromPalette(_palette));

  /// The Signal preset the current settings match, if any.
  String? get signalPreset => matchPreset(_appearance.signal);

  /// Changes what is named; everything else stays as it is.
  void change({
    String? skin,
    Map<String, Object?> signal = const {},
    Map<String, Object?> classic = const {},
    Map<String, Object?> pal = const {},
  }) => adopt(
    _appearance.copyWith(
      skin: skin,
      signal: normalizeSignal({..._appearance.signal.toJson(), ...signal}),
      classic: normalizeClassic({..._appearance.classic.toJson(), ...classic}),
      pal: normalizePal({..._appearance.pal.toJson(), ...pal}),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    ),
  );

  void _apply(Appearance next) {
    _appearance = next;
    _palette = resolveAppearancePalette(next);
    _style = null;
    _stillStyle = null;
  }

  /// Takes a whole look as it is, its time included (another device's).
  void adopt(Appearance next) {
    _apply(normalizeAppearance(next));
    notifyListeners();
    unawaited(_prefs.setString(_key, jsonEncode(_appearance.toJson())));
  }
}
