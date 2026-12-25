// The reading session: which document is open, its tokenized text, and
// playback (play/pause/seek, speed, tone, voice).
//
// It lives above the screens, so listening continues when you open the
// drawer, the Library or Settings (a "now playing" bar brings you back).
// Opening another document — or switching the demo library on/off —
// ends the current session.
//
// The word being spoken is published separately through [cursor] (a tiny
// ChangeNotifier): it changes several times a second, and only the widgets
// that show it should rebuild — not the whole reader.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../data/backend.dart';
import '../data/document_source.dart';
import '../data/models.dart';
import '../data/settings_controller.dart';
import '../platform/widget_bridge.dart';
import '../services.dart';
import 'core/reader_place.dart';
import 'place_keeper.dart';
import 'reader_document.dart';
import 'speech_engine.dart';
import 'tts_player.dart';
import 'wpm.dart';

/// The word the voice is on (global word index).
class WordCursor extends ChangeNotifier {
  int _index = 0;
  int get index => _index;
  set index(int value) {
    if (value == _index) return;
    _index = value;
    notifyListeners();
  }
}

enum ReaderPhase {
  /// No document open.
  idle,

  /// Fetching / preparing the text.
  loading,

  /// The backend is still ingesting the document.
  processing,

  /// Ingest failed on the backend.
  failed,

  /// Loading failed (network or backend error).
  error,

  /// Text ready to read and play.
  ready,
}

class ReaderController extends ChangeNotifier with WidgetsBindingObserver {
  ReaderController(
    this.services, {
    TargetPlatform? platform,
    this.statusPollInterval = const Duration(seconds: 4),
    this.settingsDebounce = const Duration(milliseconds: 500),
  }) : _platform = platform ?? defaultTargetPlatform,
       _player = TtsPlayer(services.engine) {
    _player
      ..onWord = _onWord
      ..onFinished = _onFinished
      ..onError = _onSpeechError;
    _appliedSignature = _settingsSignature();
    settings.addListener(_onSettingsChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  final AppServices services;
  final TargetPlatform _platform;
  final TtsPlayer _player;
  final Duration statusPollInterval;
  final Duration settingsDebounce;

  final WordCursor cursor = WordCursor();

  SettingsController get settings => services.settings;

  DocumentSummary? _doc;
  DocumentSource? _source;
  ReaderDocument? _content;
  ReaderPhase _phase = ReaderPhase.idle;
  String? _error;
  bool _playing = false;
  String? _speechError;
  int _loadToken = 0;
  Timer? _statusPoll;
  Timer? _restart;
  late String _appliedSignature;
  PlaceKeeper? _place;
  bool _disposed = false;

  DocumentSummary? get document => _doc;
  ReaderDocument? get content => _content;
  ReaderPhase get phase => _phase;

  /// Why loading failed, in words.
  String? get error => _error;
  bool get playing => _playing;

  /// Set when the speech engine stopped with an error.
  String? get speechError => _speechError;

  /// The source the open document came from (for Ask and progress).
  DocumentSource? get source => _source;
  bool get hasSession => _doc != null;

  // ---- opening / loading -----------------------------------------------

  /// Opens [doc]. Re-opening the document that is already open keeps the
  /// session (and playback) as it is.
  Future<void> open(DocumentSummary doc) async {
    final same = _doc?.id == doc.id;
    // Already open (or on its way): keep the session as it is.
    if (same &&
        (_phase == ReaderPhase.ready || _phase == ReaderPhase.loading)) {
      return;
    }
    // Still processing and nothing new to load: the status poll continues.
    if (same && _phase == ReaderPhase.processing && !doc.isReady) return;
    // The last one saves its place behind our back: nobody waits for it.
    unawaited(close());
    _doc = doc;
    _source = services.source;
    _content = null;
    _error = null;
    _speechError = null;
    cursor.index = 0;
    await _load();
  }

  /// Tries again after an error.
  Future<void> retry() async {
    final doc = _doc;
    final source = _source;
    if (doc == null || source == null) return;
    _phase = ReaderPhase.loading;
    _error = null;
    _notify();
    try {
      _doc = await source.getDocument(doc.id);
    } on ApiException catch (e) {
      _phase = ReaderPhase.error;
      _error = e.message;
      _notify();
      return;
    }
    await _load();
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    final doc = _doc!;
    final source = _source!;
    _statusPoll?.cancel();

    // The text is only fetched once ingest is done (before that, binary
    // formats would come back as mojibake).
    if (!doc.isReady) {
      _phase = doc.isFailed ? ReaderPhase.failed : ReaderPhase.processing;
      _notify();
      if (doc.isProcessing) _pollStatus();
      return;
    }

    _phase = ReaderPhase.loading;
    _notify();
    try {
      final place = _place = PlaceKeeper(
        id: doc.isEpub ? '${doc.id}-text' : doc.id,
        // A book's place is a chapter and a word in it, which this plain
        // text doesn't know: it stays on this phone.
        source: doc.isEpub || source.isDemo ? null : source,
        shelf: services.shelf,
        epub: false,
        describe: _describe,
        onServerPlace: _onServerPlace,
        clock: services.clock,
      );
      final placed = place.load().then((_) => place.ask());
      final answer = await source.getText(doc.id);
      await placed;
      if (token != _loadToken) return;
      final content = await readerDocumentInBackground(answer);
      if (token != _loadToken) return;

      _content = content;
      cursor.index = place.state.position.clamp(
        0,
        math.max(0, content.wordCount - 1),
      );
      place.shown();
      _phase = ReaderPhase.ready;
      _notify();
    } on ApiException catch (e) {
      if (token != _loadToken) return;
      _phase = ReaderPhase.error;
      _error = e.message;
      _notify();
    }
  }

  void _pollStatus() {
    _statusPoll?.cancel();
    _statusPoll = Timer.periodic(statusPollInterval, (_) async {
      final doc = _doc;
      final source = _source;
      if (doc == null || source == null) return;
      try {
        final fresh = await source.getDocument(doc.id);
        if (_doc?.id != fresh.id) return;
        _doc = fresh;
        if (fresh.isReady || fresh.isFailed) {
          _statusPoll?.cancel();
          await _load();
        } else {
          _notify(); // show the new stage / percentage
        }
      } on ApiException {
        // keep polling; the Library banner explains connection problems
      }
    });
  }

  /// Ends the session: stops speech and saves the resume point.
  Future<void> close() async {
    _loadToken++;
    _statusPoll?.cancel();
    _restart?.cancel();
    if (_playing) {
      _playing = false;
      unawaited(_player.stop());
    }
    _place?.close();
    _place = null;
    _doc = null;
    _source = null;
    _content = null;
    _phase = ReaderPhase.idle;
    _notify();
  }

  // ---- playback ------------------------------------------------------------

  Future<void> togglePlay() => _playing ? pause() : play();

  Future<void> play() async {
    final content = _content;
    if (content == null || content.isEmpty || _playing) return;
    var from = cursor.index;
    // Play on a finished document starts again from the top.
    if (from >= content.wordCount - 1) from = 0;
    cursor.index = from;
    _playing = true;
    _speechError = null;
    _notify();
    await _applyEngineSettings();
    if (!_playing) return; // paused while the engine was being set up
    await _player.play(content.speechWords, from, wpm: settings.wpm);
  }

  Future<void> pause() async {
    if (!_playing) return;
    _playing = false;
    _restart?.cancel();
    _notify();
    _place?.leave();
    await _player.stop();
  }

  /// Jumps to [wordIndex]; keeps playing if it was playing.
  Future<void> seekTo(int wordIndex) async {
    final content = _content;
    if (content == null || content.isEmpty) return;
    final target = wordIndex.clamp(0, content.wordCount - 1);
    cursor.index = target;
    if (_playing) {
      await _player.play(content.speechWords, target, wpm: settings.wpm);
    }
    _place?.move(target);
  }

  /// Back/forward one paragraph. "Back" first returns to the start of the
  /// current paragraph, like an audiobook's back button.
  Future<void> skipParagraph(int delta) async {
    final content = _content;
    if (content == null || content.paragraphs.isEmpty) return;
    final i = content.paragraphIndexForWord(cursor.index);
    final current = content.paragraphs[i];
    var target = i + delta;
    if (delta < 0 && cursor.index > current.startWord + 2) target = i;
    target = target.clamp(0, content.paragraphs.length - 1);
    await seekTo(content.paragraphs[target].startWord);
  }

  Future<List<TtsVoice>> voices() => services.engine.voices();

  void dismissSpeechError() {
    _speechError = null;
    _notify();
  }

  Future<void> _applyEngineSettings() async {
    final engine = services.engine;
    try {
      await engine.setRate(speechRateForWpm(settings.wpm, _platform));
      await engine.setPitch(pitchForTone(settings.tone));
      await engine.setVoice(settings.voice);
    } on Object catch (e) {
      debugPrint('TTS settings not applied: $e');
    }
  }

  String _settingsSignature() {
    final v = settings.voice;
    return '${settings.wpm}|${settings.tone}|${v?.name}|${v?.locale}';
  }

  void _onSettingsChanged() {
    // Demo library switched: this document belongs to the other source.
    if (_doc != null && _source != null && _source!.isDemo != settings.demoMode) {
      unawaited(close());
      return;
    }
    final signature = _settingsSignature();
    if (signature == _appliedSignature) return;
    final before = _appliedSignature.split('|');
    final after = signature.split('|');
    final voiceChanged = before[2] != after[2] || before[3] != after[3];
    final wpmChanged = before[0] != after[0];
    _appliedSignature = signature;
    if (wpmChanged || voiceChanged) _player.resetPace(voiceChanged: voiceChanged);
    if (!_playing) return;
    // Apply mid-playback, debounced so dragging the speed slider doesn't
    // restart the engine for every step.
    _restart?.cancel();
    _restart = Timer(settingsDebounce, () async {
      final content = _content;
      if (!_playing || content == null) return;
      await _applyEngineSettings();
      if (!_playing) return;
      await _player.play(content.speechWords, cursor.index, wpm: settings.wpm);
    });
  }

  void _onWord(int wordIndex) {
    cursor.index = wordIndex;
    _place?.move(wordIndex, PlaceMove.voice);
  }

  void _onFinished() {
    _playing = false;
    final content = _content;
    if (content != null && content.wordCount > 0) {
      cursor.index = content.wordCount - 1;
      _place?.move(cursor.index);
    }
    _notify();
  }

  void _onSpeechError(String message) {
    _playing = false;
    _speechError = message;
    _notify();
    _place?.leave();
  }

  // ---- progress --------------------------------------------------------------

  PlaceFacts? _describe(int position) {
    final doc = _doc;
    final content = _content;
    if (doc == null || content == null || content.isEmpty) return null;
    final last = content.wordCount - 1;
    // Same formula as the Expo reader (word / total), 1.0 when finished.
    final progress = position >= last ? 1.0 : position / content.wordCount;
    // The iOS "Resume reading" widget follows the same position.
    WidgetBridge.instance.setReading(
      id: doc.id,
      title: doc.title,
      progress: progress,
    );
    return (
      progress: progress,
      lastWordIndex: position,
      lastPage: null,
      chapter: content.chapterAt(position)?.mark.title ?? '',
    );
  }

  /// Another device read on: go there, unless the voice is reading.
  void _onServerPlace() {
    final place = _place;
    final content = _content;
    if (place == null || content == null || !place.state.go || _playing) return;
    place.shown();
    cursor.index = place.state.position.clamp(0, content.wordCount - 1);
    _notify();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Backgrounding is the last reliable moment before a possible OS kill.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _place?.leave();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _place?.close();
    _statusPoll?.cancel();
    _restart?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    settings.removeListener(_onSettingsChanged);
    _player.dispose();
    cursor.dispose();
    super.dispose();
  }
}
