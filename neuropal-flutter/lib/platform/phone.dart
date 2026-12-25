// The few things only the phone itself can do (MainActivity.kt): the screen's
// brightness and the volume keys while the reader is open, keeping it on
// during the calming steps, the system's share sheet, saying whether a screen
// reader is on, and minding the web view the reading page lives in.

import 'dart:async';

import 'package:flutter/services.dart';

class Phone {
  const Phone();

  static const _channel = MethodChannel('neuropal/phone');
  static final Map<int, VoidCallback> _guarded = {};
  static void Function(int dir)? _onVolumeKey;
  static void Function(bool on)? _onScreenReader;

  /// [value] from 0 to 1; null = the phone's own.
  Future<void> setBrightness(double? value) =>
      _ask('brightness', {'value': value});

  /// The screen stays on, also when nobody touches it.
  Future<void> keepAwake(bool on) => _ask('keepAwake', {'on': on});

  /// Opens the system's share sheet. False where there is none.
  Future<bool> share(String text, {String? title}) async =>
      await _ask('share', {'text': text, 'title': title}) == true;

  /// The volume keys go to [onKey] (1 for down, -1 for up) instead of the
  /// sound; null gives them back.
  Future<void> takeVolumeKeys(void Function(int dir)? onKey) {
    _onVolumeKey = onKey;
    return _ask('volumeKeys', {'take': onKey != null});
  }

  /// Tells [onChange] whether a screen reader is on, now and whenever that
  /// changes; null stops it. Where the phone can't say, it isn't called.
  Future<void> watchScreenReader(void Function(bool on)? onChange) async {
    _onScreenReader = onChange;
    if (onChange == null) return;
    final on = await _ask('screenReader', const {});
    if (on is bool && identical(_onScreenReader, onChange)) onChange(on);
  }

  /// The reading page's web view goes nowhere by itself, and when Android
  /// ends the process that draws it, [onGone] hears of it (left alone, that
  /// would end the app).
  Future<void> guardPage(int webView, VoidCallback onGone) {
    _guarded[webView] = onGone;
    return _ask('guardPage', {'id': webView});
  }

  static Future<void> _hear(MethodCall call) async {
    final argument = call.arguments;
    if (call.method == 'pageGone') _guarded.remove(argument)?.call();
    if (call.method == 'volumeKey' && argument is int) {
      _onVolumeKey?.call(argument);
    }
    if (call.method == 'screenReader' && argument is bool) {
      _onScreenReader?.call(argument);
    }
  }

  Future<Object?> _ask(String method, Map<String, Object?> arguments) async {
    _channel.setMethodCallHandler(_hear);
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      return null; // not on Android, or a test
    } on PlatformException {
      return null;
    }
  }
}
