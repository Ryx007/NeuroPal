// What the app asks of the phone while it reads aloud (audio_service): the
// lock screen's controls, and the service that keeps the voice alive with
// the screen off.

import 'dart:io';

import 'package:audio_service_platform_interface/audio_service_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/reader/listening.dart';

class _Phone extends AudioServicePlatform {
  final List<PlaybackStateMessage> states = [];
  String? title;
  String? icon;
  int stopped = 0;

  @override
  void setHandlerCallbacks(AudioHandlerCallbacks callbacks) {}
  @override
  Future<void> configure(ConfigureRequest request) async =>
      icon = request.config.androidNotificationIcon;
  @override
  Future<void> setState(SetStateRequest request) async =>
      states.add(request.state);
  @override
  Future<void> setMediaItem(SetMediaItemRequest request) async =>
      title = request.mediaItem.title;
  @override
  Future<void> setQueue(SetQueueRequest request) async {}
  @override
  Future<void> setAndroidPlaybackInfo(
    SetAndroidPlaybackInfoRequest request,
  ) async {}
  @override
  Future<void> stopService(StopServiceRequest request) async => stopped++;
}

class _Document implements SpokenDocument {
  @override
  String spokenTitle = 'Ghost imaging';
  @override
  String spokenAuthor = '';
  @override
  bool isSpeaking = true;

  @override
  void listen() {}
  @override
  void pause() {}
  @override
  void sentence(int dir) {}
  @override
  void stopVoice() {}
}

/// What the build keeps although only Dart names it.
bool _isKept(String icon) {
  final keep = File(
    'android/app/src/main/res/raw/keep.xml',
  ).readAsStringSync();
  return [
    for (final m in RegExp(r'@([a-z]+/[a-z_*]+)').allMatches(keep))
      RegExp('^${m[1]!.replaceAll('*', '.*')}\$'),
  ].any((kept) => kept.hasMatch(icon));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the phone hears of the voice, and has the buttons’ pictures', () async {
    final phone = _Phone();
    AudioServicePlatform.instance = phone;
    // Where the plugin would keep covers.
    final folder = Directory.systemTemp.createTempSync('np-listening');
    addTearDown(() => folder.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => folder.path,
        );
    final doc = _Document();
    final listening = PhoneListening()..begin(doc);
    // The plugin asks the real disk for its folder first.
    for (var i = 0; i < 250 && phone.states.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await pumpEventQueue();
    expect(phone.title, 'Ghost imaging');
    expect(phone.states.last.playing, isTrue);
    expect(phone.states.last.controls, hasLength(3));

    // A pause keeps the service.
    doc.isSpeaking = false;
    listening.update(doc);
    await pumpEventQueue();
    expect(phone.states.last.playing, isFalse);
    expect(
      phone.states.last.processingState,
      AudioProcessingStateMessage.ready,
    );
    expect(phone.stopped, 0);

    // Android 13 and later refuse a state with a button without a picture.
    final pictures = {
      phone.icon!,
      for (final state in phone.states)
        for (final control in state.controls) control.androidIcon,
    };
    expect(pictures, hasLength(5));
    expect(pictures.where((p) => !_isKept(p)), isEmpty);

    listening.end(doc);
    await pumpEventQueue();
    expect(
      phone.states.last.processingState,
      AudioProcessingStateMessage.idle,
    );
    expect(phone.stopped, greaterThan(0));
  });
}
