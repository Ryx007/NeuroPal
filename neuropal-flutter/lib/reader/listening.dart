// What the phone does while the voice reads: controls on the lock screen and
// on a headset, silence for a call, and a service that keeps the app alive
// with the screen off (audio_service, audio_session). Reading itself happens
// in reader_session.dart; this only shows it to Android and passes on what
// the person presses there.

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';

/// What is being read aloud.
abstract interface class SpokenDocument {
  String get spokenTitle;
  String get spokenAuthor;
  bool get isSpeaking;

  void listen();
  void pause();
  void sentence(int dir);
  void stopVoice();
}

/// Without a phone around it (tests): nothing.
class Listening {
  const Listening();

  void begin(SpokenDocument doc) {}
  void update(SpokenDocument doc) {}
  void end(SpokenDocument doc) {}
}

/// The phone's own. It starts with the first word that is read aloud, and
/// when it can't be had the voice reads all the same.
class PhoneListening implements Listening {
  Future<_Controls?>? _starting;
  _Controls? _controls;

  static Future<_Controls?> _start() async {
    try {
      // The plugin keeps what goes wrong later to itself.
      AudioService.asyncError.listen(
        (e) => debugPrint('Lock screen controls: $e'),
      );
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
      return await AudioService.init(
        builder: () => _Controls(session).._follow(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'io.neuropal.flutter.listening',
          androidNotificationChannelName: 'Listening',
          androidNotificationChannelDescription:
              'Play and pause while a document is read aloud',
          // The service stays while the voice pauses: Android doesn't let an
          // app in the background start one again (after a call, say).
          androidStopForegroundOnPause: false,
          androidNotificationIcon: 'drawable/ic_listening',
        ),
      );
    } on Object catch (e) {
      debugPrint('No lock screen controls: $e');
      return null;
    }
  }

  @override
  void begin(SpokenDocument doc) {
    final controls = _controls;
    if (controls != null) return controls.begin(doc);
    unawaited(
      (_starting ??= _start()).then((c) {
        _controls = c;
        if (doc.isSpeaking) c?.begin(doc);
      }),
    );
  }

  @override
  void update(SpokenDocument doc) => _controls?.update(doc);
  @override
  void end(SpokenDocument doc) => _controls?.end(doc);
}

class _Controls extends BaseAudioHandler {
  _Controls(this._session);

  final AudioSession _session;
  SpokenDocument? _doc;

  /// A call or another app took the sound: the voice goes on after it.
  bool _interrupted = false;

  void _follow() {
    _session.interruptionEventStream.listen((e) {
      final doc = _doc;
      if (doc == null) return;
      if (e.begin) {
        if (!doc.isSpeaking) return;
        _interrupted = e.type != AudioInterruptionType.unknown;
        doc.pause();
      } else if (_interrupted) {
        _interrupted = false;
        doc.listen();
      }
    });
    // The headphones were pulled out.
    _session.becomingNoisyEventStream.listen((_) => _doc?.pause());
  }

  void begin(SpokenDocument doc) {
    _doc = doc;
    _interrupted = false;
    mediaItem.add(
      MediaItem(
        id: 'reading',
        title: doc.spokenTitle,
        artist: doc.spokenAuthor.isEmpty ? null : doc.spokenAuthor,
      ),
    );
    unawaited(_session.setActive(true));
    update(doc);
  }

  void update(SpokenDocument doc) {
    if (!identical(doc, _doc)) return;
    final speaking = doc.isSpeaking;
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.rewind,
          speaking ? MediaControl.pause : MediaControl.play,
          MediaControl.fastForward,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        processingState: AudioProcessingState.ready,
        playing: speaking,
      ),
    );
  }

  void end(SpokenDocument doc) {
    if (!identical(doc, _doc)) return;
    _doc = null;
    playbackState.add(PlaybackState());
    unawaited(_session.setActive(false));
    unawaited(super.stop());
  }

  // What is pressed on the lock screen, the headset or a watch. Forward and
  // back are a sentence, as in the reader.
  @override
  Future<void> play() async {
    _interrupted = false;
    _doc?.listen();
  }

  @override
  Future<void> pause() async {
    _interrupted = false;
    _doc?.pause();
  }

  @override
  Future<void> stop() async => _doc?.stopVoice();
  @override
  Future<void> rewind() async => _doc?.sentence(-1);
  @override
  Future<void> fastForward() async => _doc?.sentence(1);
  @override
  Future<void> skipToPrevious() async => _doc?.sentence(-1);
  @override
  Future<void> skipToNext() async => _doc?.sentence(1);
  @override
  Future<void> onTaskRemoved() async => _doc?.stopVoice();
}
