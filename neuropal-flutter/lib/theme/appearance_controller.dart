// Owns the user's appearance object (skin, Classic theme × accent, Signal
// settings) and the palette resolved from it.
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
import 'signal_palette.dart';
import 'token_palette.dart';
import 'tokens.g.dart';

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

  void setSkin(String skin) =>
      _update(_appearance.copyWith(skin: skin == 'signal' ? 'signal' : 'classic'));

  void setClassicTheme(String theme) => _update(
    _appearance.copyWith(
      skin: 'classic',
      classic: normalizeClassic({
        'theme': theme,
        'accent': _appearance.classic.accent,
      }),
    ),
  );

  void setClassicAccent(String accent) => _update(
    _appearance.copyWith(
      skin: 'classic',
      classic: normalizeClassic({
        'theme': _appearance.classic.theme,
        'accent': accent,
      }),
    ),
  );

  void applySignalPreset(String name) {
    final preset = kSignalPresets[name];
    if (preset == null) return;
    _update(
      _appearance.copyWith(skin: 'signal', signal: normalizeSignal(preset)),
    );
  }

  void _apply(Appearance next) {
    _appearance = next;
    _palette = resolveAppearancePalette(next);
    _style = null;
    _stillStyle = null;
  }

  void _update(Appearance next) => adopt(
    next.copyWith(updatedAt: DateTime.now().toUtc().toIso8601String()),
  );

  /// Takes a whole look as it is, its time included (another device's).
  void adopt(Appearance next) {
    _apply(normalizeAppearance(next));
    notifyListeners();
    unawaited(_prefs.setString(_key, jsonEncode(_appearance.toJson())));
  }
}
