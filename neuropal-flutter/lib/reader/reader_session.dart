// The reader of one document: everything that isn't drawing. It owns the
// book, the place, the voice, bookmarks and highlights, search, and what is
// open around the page. The screen shows its notifiers and calls its
// methods; the reading page (assets/reader/page.html) is a [ReaderPage] that
// takes commands and sends events. A spoken word or a turned page repaints
// only what shows it, and the session goes on without a screen: listening
// continues while the person looks at the library or the phone is locked.
//
// The rules it follows are docs/READER-UX.md; the web app's reader.ts is the
// same class in TypeScript.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';

import '../data/backend.dart';
import '../data/document_source.dart';
import '../data/models.dart';
import '../data/shelf.dart';
import '../platform/widget_bridge.dart';
import '../services.dart';
import '../shell/toasts.dart';
import '../widgets/announce.dart';
import 'books.dart';
import 'core/reader_core.dart';
import 'core/reader_epub.dart';
import 'core/reader_place.dart';
import 'core/reader_text.dart';
import 'keep.dart';
import 'listening.dart';
import 'marks.dart';
import 'place_keeper.dart';
import 'reader_look.dart';
import 'reader_state.dart';
import 'tts_player.dart';

export 'reader_state.dart';

typedef PageMessage = Map<String, Object?>;

/// The reading page, as the session sees it. (The app's is a web view; tests
/// have their own.)
abstract interface class ReaderPage {
  void send(PageMessage command);
}

/// How far the server's idea of the place may wait before the document opens
/// at this phone's own.
const Duration _patienceSaved = Duration(milliseconds: 1200);
const Duration _patienceNew = Duration(milliseconds: 2500);
const Duration _pollEvery = Duration(seconds: 3);

/// With fewer words before the place there is nothing to catch up on.
const int kRecapWords = 300;

/// Reading without touching anything still counts as reading for this long.
const double _idleSeconds = 180;

class ReaderSession implements SpokenDocument {
  ReaderSession(
    this.services,
    DocumentSummary document, {
    this.askFirst = false,
    this.listenFirst = false,
  }) : id = document.id,
       source = services.source,
       shelf = services.shelf,
       doc = ValueNotifier(document) {
    marks = Marks(
      id: id,
      source: _server,
      shelf: shelf,
      onChange: () {
        markList.value = marks.live;
        _paintMarks();
      },
    );
    place = PlaceKeeper(
      id: id,
      source: _server,
      shelf: shelf,
      epub: document.isEpub,
      describe: _facts,
      onServerPlace: _adopt,
      near: (a, b) => a == b || (book.value?.apart(a, b) ?? 301) <= 300,
      clock: services.clock,
    );
    _player = TtsPlayer(services.engine, pace: services.voicePace)
      ..onWord = _spoke
      ..onEnd = _voiceEnded
      ..onError = _voiceFailed;
    services.settings.addListener(_onSettings);
    _spoken = _voiceSettings();
    _dressed = services.settings.reader;
  }

  final AppServices services;
  final String id;
  final DocumentSource source;
  final Shelf? shelf;

  /// Asked for when it was opened (the library's "Ask about it", "Listen").
  final bool askFirst;
  final bool listenFirst;

  /// The demo library has nobody to tell.
  DocumentSource? get _server => source.isDemo ? null : source;

  late final Marks marks;
  late final PlaceKeeper place;
  late final TtsPlayer _player;

  // ---- what the screen shows ------------------------------------------------------

  final ValueNotifier<ReadingPhase> phase = ValueNotifier(ReadingPhase.opening);
  final ValueNotifier<ReadingProblem?> problem = ValueNotifier(null);
  final ValueNotifier<DocumentSummary> doc;
  final ValueNotifier<Book?> book = ValueNotifier(null);

  /// Shown from this phone's copy because the server can't be asked.
  final ValueNotifier<bool> offline = ValueNotifier(false);

  /// Where the person (or the voice) is.
  final ValueNotifier<int> position = ValueNotifier(0);
  final ValueNotifier<PageNow> page = ValueNotifier((
    first: 0,
    last: 0,
    atStart: true,
    atEnd: false,
  ));

  /// "Back to page …"
  final ValueNotifier<int?> back = ValueNotifier(null);

  /// The controls are open (the page is a card between the bars).
  final ValueNotifier<bool> skim = ValueNotifier(false);

  /// Where the bars stand beside the page (see [setWindow]): they are there.
  final ValueNotifier<bool> bars = ValueNotifier(true);
  final ValueNotifier<ReaderSelection?> selection = ValueNotifier(null);
  final ValueNotifier<List<Annotation>> markList = ValueNotifier(const []);
  final ValueNotifier<VoiceNow> voice = ValueNotifier(const VoiceNow());

  /// The word the voice is on.
  final ValueNotifier<int?> voiceAt = ValueNotifier(null);

  /// Original pages: the one in view; null = flowing text.
  final ValueNotifier<int?> original = ValueNotifier(null);
  final ValueNotifier<bool> recapOffered = ValueNotifier(false);
  final ValueNotifier<RecapNow> recap = ValueNotifier(const RecapNow());
  final ValueNotifier<bool> finished = ValueNotifier(false);
  final ValueNotifier<SearchNow> search = ValueNotifier(const SearchNow());
  final Toasts toasts = Toasts();

  /// The type size while two fingers change it.
  final ValueNotifier<int?> pinching = ValueNotifier(null);

  /// Something the screen has to open: "ask", "note", "calm".
  void Function(String panel)? onOpen;

  /// Leads out of the document.
  void Function(Uri link)? onLink;

  // ---- inside --------------------------------------------------------------------

  ReaderPage? _page;
  Book? _shown;
  PageDress? _dress;
  String _styleKey = '';
  bool _beside = false;
  bool _screenReader = false;
  ({int top, int bottom}) _insets = (top: 24, bottom: 64);
  ({int top, int bottom}) _skimBars = (top: 64, bottom: 150);
  double _pageWidth = 0;
  ({String script, String css})? _math;

  final Completer<void> _placeAsked = Completer();
  String? _stamp;
  bool _started = false;
  bool _closed = false;
  bool _hidden = false;
  bool _checking = false;
  DateTime? _active;

  WordStream? _stream;
  int _carry = 0;
  late VoiceSettings _spoken;
  late ReaderSettings _dressed;
  Timer? _settle;
  Timer? _sleepTimer;
  Timer? _poll;
  Timer? _evening;
  Timer? _keepSoon;
  int _searching = 0;
  Keeper? _keeper;

  String _now() => readerStamp(services.clock());

  void _tell(PageMessage m) => _page?.send(m);

  void _setVoice(VoiceNow Function(VoiceNow v) change) =>
      voice.value = change(voice.value);

  // ---- life --------------------------------------------------------------------------

  void start() {
    _active = services.clock();
    // The page follows the evening, a little at a time.
    _evening = Timer.periodic(const Duration(minutes: 5), (_) => _restyle());
    unawaited(_load());
  }

  /// The document is closed: its place and marks go, the voice stops.
  void close() {
    if (_closed) return;
    draft?.call();
    _read(sign: false);
    if (voice.value.on) stopVoice();
    _closed = true;
    place.close();
    marks.close();
    _player.dispose();
    services.settings.removeListener(_onSettings);
    _keeper?.stop();
    for (final t in [
      _settle,
      _sleepTimer,
      _poll,
      _evening,
      _keepSoon,
    ]) {
      t?.cancel();
    }
    toasts.clear();
    _page = null;
    onOpen = null;
    onLink = null;
  }

  /// The app goes to the background: a phone may stop it any moment.
  void hidden() {
    draft?.call();
    _hidden = true;
    _read(sign: false);
    place.leave();
    marks.leave();
  }

  /// Back in front: another device may have read on.
  void returned() {
    _hidden = false;
    _active = services.clock();
    unawaited(place.ask());
    unawaited(marks.sync());
    _restyle();
    if (voice.value.on) _point();
    if (problem.value?.kind == ProblemKind.offline) {
      retry();
    } else if (offline.value) {
      unawaited(_check());
    }
  }

  /// The reading page is on the screen. [width] in logical pixels.
  void attach(ReaderPage page) {
    _page = page;
    ready();
  }

  /// The page said hello: it starts empty (also after its process was
  /// killed), so it gets everything again, at the current place.
  void ready() {
    _styleKey = '';
    _shown = null;
    _restyle();
    _showBook();
  }

  void detach(ReaderPage page) {
    if (!identical(_page, page)) return;
    _page = null;
    _shown = null;
  }

  // ---- opening ---------------------------------------------------------------------------

  Future<void> _load() async {
    unawaited(
      place.load().then((_) => place.ask()).whenComplete(() {
        if (!_placeAsked.isCompleted) _placeAsked.complete();
      }),
    );
    unawaited(
      marks.load().then((_) async {
        _repair();
        await marks.sync();
        _repair();
      }),
    );
    final saved = await shelf?.document(id);
    if (_closed) return;
    if (saved != null && await _openSaved(saved)) {
      if (_closed) return;
    }
    await _check();
  }

  Future<bool> _openSaved(SavedDocument saved) async {
    final shelf = this.shelf!;
    final Book? found;
    if (saved.doc.isEpub) {
      final json = await shelf.manifest(id);
      found = json is Map ? _epub(saved.doc, BookManifest.fromJson(json.cast())) : null;
    } else {
      final text = await shelf.text(id);
      found = text == null ? null : await _text(saved.doc, text);
    }
    if (found == null || _closed) return false;
    _stamp = saved.stamp;
    unawaited(
      shelf.saveAbout(
        saved.copyWith(usedAt: services.clock().millisecondsSinceEpoch),
      ),
    );
    await _openBook(found, place.state.known ? Duration.zero : _patienceSaved);
    return true;
  }

  bool get _sayEquations => services.settings.sayEquations;

  Future<Book?> _text(DocumentSummary doc, Uint8List answer) async {
    try {
      return await TextBook.open(doc, answer, sayEquations: _sayEquations);
    } on FormatException {
      return null;
    }
  }

  Book? _epub(DocumentSummary doc, BookManifest manifest) =>
      manifest.spine.isEmpty
      ? null
      : EpubBook(
          doc: doc,
          manifest: manifest,
          source: source,
          shelf: shelf,
          sayEquations: _sayEquations,
        );

  /// Ask the server for the document, open what there is, and look again
  /// while it is being prepared.
  Future<void> _check() async {
    if (_checking || _closed) return;
    _checking = true;
    _poll?.cancel();
    try {
      await _checkOnce();
    } finally {
      _checking = false;
    }
    if (!_closed && doc.value.isProcessing && !offline.value) {
      _poll = Timer(_pollEvery, () => unawaited(_check()));
    }
  }

  Future<void> _checkOnce() async {
    final DocumentSummary now;
    try {
      now = await source.getDocument(id);
    } on ApiException catch (e) {
      if (_closed) return;
      if (book.value != null) {
        offline.value = e.unreachable;
      } else {
        _trouble(e);
      }
      return;
    }
    if (_closed) return;
    if (doc.value.isProcessing && now.isReady) {
      announce('“${now.title}” is ready.');
    }
    // (one document's own answer has no reading progress in it)
    doc.value = now.copyWith(
      readingProgress: doc.value.readingProgress,
      lastReadAt: doc.value.lastReadAt,
    );
    offline.value = false;

    final stamp = now.ingestFinishedAt;
    final newer = !now.isEpub && now.isReady && stamp != _stamp;
    if (book.value == null || newer) {
      try {
        final Book? found;
        Uint8List? answer;
        BookManifest? manifest;
        if (now.isEpub) {
          manifest = await source.getManifest(id);
          found = _epub(now, manifest);
        } else {
          answer = await source.getText(id);
          found = await _text(now, answer);
        }
        if (_closed) return;
        if (found != null) {
          _stamp = stamp;
          await _openBook(found, _patienceNew);
          if (now.isReady) _keep(now, answer: answer, manifest: manifest);
        } else if (!now.isProcessing) {
          _fail(
            ProblemKind.failed,
            now.isFailed
                ? failureWords(now)
                : 'No readable text was found in this document.',
          );
        } else {
          phase.value = ReadingPhase.preparing;
        }
      } on ApiException catch (e) {
        if (_closed || book.value != null) return;
        if (e.status == 409) {
          if (now.isFailed) {
            _fail(ProblemKind.failed, failureWords(now), now.ingestError);
          } else {
            phase.value = ReadingPhase.preparing;
          }
        } else {
          _trouble(e);
        }
      }
    }
  }

  /// The copy on this phone, a moment after the page is up.
  void _keep(DocumentSummary doc, {Uint8List? answer, BookManifest? manifest}) {
    final shelf = this.shelf;
    if (shelf == null || !services.settings.keepDocuments || source.isDemo) {
      return;
    }
    _keeper?.stop();
    final keeper = _keeper = Keeper(source: source, shelf: shelf);
    _keepSoon?.cancel();
    _keepSoon = Timer(const Duration(milliseconds: 1500), () async {
      try {
        if (answer != null) await keeper.keepText(doc, answer);
        if (manifest != null) await keeper.keepBook(doc, manifest);
      } on ApiException {
        // No connection: the next opening goes on.
      }
    });
  }

  void _fail(ProblemKind kind, String text, [String? detail]) {
    problem.value = (kind: kind, text: text, detail: detail);
    phase.value = ReadingPhase.problem;
  }

  void _trouble(ApiException e) => switch (e.status) {
    404 || 400 => _fail(
      ProblemKind.missing,
      'This document isn’t in your library any more.',
    ),
    null when e.unreachable => _fail(
      ProblemKind.offline,
      'This document isn’t on this device yet. Connect once to open it.',
    ),
    _ => _fail(
      ProblemKind.error,
      'This document couldn’t be opened. ${e.message}',
    ),
  };

  void retry() {
    problem.value = null;
    phase.value = ReadingPhase.opening;
    unawaited(place.ask());
    unawaited(_check());
  }

  Future<void> processAgain() async {
    try {
      await source.processAgain(id);
    } on ApiException catch (e) {
      say(e.message);
      return;
    }
    announce('Processing again.');
    problem.value = null;
    phase.value = ReadingPhase.preparing;
    _poll?.cancel();
    _poll = Timer(const Duration(milliseconds: 1200), () => unawaited(_check()));
  }

  /// A book is here: show it where the person was. Waits a moment for the
  /// server to say where that is.
  Future<void> _openBook(Book found, Duration patience) async {
    await _placeAsked.future.timeout(patience, onTimeout: () {});
    if (_closed) return;
    final again = book.value != null;
    if (voice.value.on) stopVoice();
    _stream = null;
    place.shown();
    final at = found.within(place.state.position);
    _shown = null;
    position.value = at;
    page.value = (first: at, last: at, atStart: false, atEnd: false);
    book.value = found;
    place.dropNearBack();
    back.value = place.state.back;
    problem.value = null;
    phase.value = ReadingPhase.open;
    _repair();
    _showBook();
    if (place.state.unsent) unawaited(place.send());
    if (again || _started) return;
    _started = true;
    recapOffered.value =
        canCatchUp &&
        offerRecap(
          lastReadAt: place.lastReadAt,
          now: _now(),
          fraction: found.timeline.fractionOf(at),
        );
    if (askFirst) {
      onOpen?.call('ask');
    } else if (listenFirst) {
      listen();
    }
  }

  void _showBook() {
    final book = this.book.value;
    if (_page == null || book == null || identical(_shown, book)) return;
    if (_dress == null) return;
    _shown = book;
    _restyle();
    final at = book.locate(position.value);
    _tell({
      'type': 'open',
      'chapters': book.parts,
      'at': {'chapter': at.part, 'word': at.word},
    });
    if (skim.value) _sendSkim();
    _paintMarks();
    if (voice.value.on) _point();
  }

  /// A document processed again: highlights look for their words.
  void _repair() {
    final book = this.book.value;
    if (book == null || book.isEpub) return;
    final words = book.stream(0)!.words;
    final at = _now();
    var moved = false;
    final next = [
      for (final a in marks.all)
        if (a.isDeleted || a.excerpt.isEmpty)
          a
        else
          switch (reanchor(
            words,
            start: a.wordStart,
            end: a.wordEnd,
            excerpt: a.excerpt,
          )) {
            (:final start, :final end, moved: true) => () {
              moved = true;
              return Annotation.tryParse({
                ...a.toJson(),
                'wordStart': start,
                'wordEnd': a.isBookmark ? start : end,
                'updatedAt': laterStamp(at, a.updatedAt),
              })!;
            }(),
            _ => a,
          },
    ];
    if (moved) marks.change(sortAnnotations(next));
  }

  // ---- the look ---------------------------------------------------------------------------

  /// The skin's colours, and the width of the page area.
  void setDress(PageDress dress, double width) {
    _pageWidth = width;
    if (dress == _dress) return;
    _dress = dress;
    _restyle();
    _showBook();
  }

  /// [barsBeside]: there is room (a wide window with a mouse) or need (a
  /// screen reader) for the bars to stay beside the page, which then isn't
  /// shrunk for them. With a [screenReader] the text runs on without pages,
  /// unless the person chose pages.
  void setWindow({required bool barsBeside, required bool screenReader}) {
    if (screenReader != _screenReader) {
      _screenReader = screenReader;
      bars.value = true;
      _restyle();
    }
    if (barsBeside == _beside) return;
    _beside = barsBeside;
    if (barsBeside && skim.value) {
      skim.value = false;
      _sendSkim();
    }
  }

  /// Room the app keeps free above and below the text.
  void setInsets(double top, double bottom) {
    final next = (top: top.ceil(), bottom: bottom.ceil());
    if (next == _insets) return;
    _insets = next;
    _restyle();
  }

  /// What stands above and below the card while the controls are open.
  void setSkimBars(double top, double bottom) {
    _skimBars = (top: top.ceil(), bottom: bottom.ceil());
    if (skim.value) _sendSkim();
  }

  void _restyle() {
    final dress = _dress;
    if (dress == null || _page == null || _hidden) return;
    var settings = services.settings.reader;
    if (_screenReader && settings.layout == 'auto') {
      settings = settings.patch({'layout': 'scroll'});
    }
    final epub = book.value?.isEpub ?? doc.value.isEpub;
    final look = pageLook(settings, dress, epub: epub, now: services.clock());
    final style = <String, Object?>{
      'type': 'style',
      'settings': settings.toJson(),
      'look': look,
      'insets': {'top': _insets.top, 'bottom': _insets.bottom},
    };
    final key = jsonEncode(style);
    if (key == _styleKey) return;
    _styleKey = key;
    final font = fontFor(settings, signal: dress.signal, epub: epub);
    if (font == null) {
      _tell({...style, 'fontCss': ''});
    } else {
      _tell(style);
      unawaited(
        fontCss(font).then((css) {
          if (_styleKey == key) _tell({...style, 'fontCss': css});
        }),
      );
    }
    _tell({'type': 'ruler', 'on': settings.ruler});
  }

  void _onSettings() {
    final settings = services.settings;
    if (settings.reader != _dressed) {
      final repaint = settings.reader.highlight != _dressed.highlight;
      _dressed = settings.reader;
      _restyle();
      if (repaint) _point();
    }
    if (settings.sayEquations != _saysEquations) {
      _saysEquations = settings.sayEquations;
      book.value?.sayEquations(_saysEquations);
      _stream = null;
      final at = voiceAt.value;
      if (voice.value.playing && at != null) _playFrom(at);
    }
    final spoken = _voiceSettings();
    if (spoken == _spoken) return;
    _spoken = spoken;
    // A slider that is being dragged settles first.
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 350), () {
      final at = voiceAt.value;
      if (voice.value.playing && at != null) _playFrom(at);
    });
  }

  late bool _saysEquations = services.settings.sayEquations;

  // ---- the page speaks -------------------------------------------------------------------------

  static int _int(Object? v) => v is num && v.isFinite ? v.toInt() : 0;
  static List<int> _ints(Object? v) => [
    if (v is List)
      for (final n in v) _int(n),
  ];
  static List<String> _strings(Object? v) => [
    if (v is List)
      for (final s in v) '$s',
  ];
  static Rect? _box(Object? v) => v is Map
      ? Rect.fromLTRB(
          _int(v['left']).toDouble(),
          _int(v['top']).toDouble(),
          _int(v['right']).toDouble(),
          _int(v['bottom']).toDouble(),
        )
      : null;

  /// What a book brings along can't reach this, but its text is in here:
  /// everything is read as data of unknown shape.
  void onPage(PageMessage m) {
    if (_closed) return;
    final book = this.book.value;
    final chapter = _int(m['chapter']);
    switch (m['type']) {
      case 'hello':
        ready();
      case 'need' || 'retry':
        if (book != null) unawaited(_giveChapter(book, chapter));
      case 'needMath':
        unawaited(_giveMath());
      case 'tokens':
        if (book is EpubBook && m['words'] is List) {
          book.learn(
            chapter,
            ChapterTokens(
              words: _strings(m['words']),
              kinds: _strings(m['kinds']),
              pids: _ints(m['pids']),
              glue: _ints(m['glue']),
              quiet: const [],
            ),
          );
        }
      case 'quiet':
        final ranges = m['ranges'];
        if (book is EpubBook && ranges is List) {
          book.hush(chapter, [
            for (final r in ranges)
              if (r is List && r.length == 2) (_int(r[0]), _int(r[1])),
          ]);
        }
      case 'page':
        if (book != null) _turned(book, chapter, m);
      case 'tap':
        _tapped(chapter, m);
      case 'corner':
        bookmark();
      case 'leaveSkim':
        skim.value = false;
        _sendSkim();
      case 'select':
        if (book != null) _selected(book, chapter, m);
      case 'mark':
        final a = _mark('${m['id']}');
        if (a != null) {
          selection.value = ReaderSelection(
            start: a.wordStart,
            end: a.wordEnd,
            text: a.excerpt,
            box: _box(m['box']),
            mark: a.id,
          );
        }
      case 'jump':
        // A link inside the chapter: what follows is a page event.
        if (book != null) {
          _goTo(book.position(chapter, _int(m['first'])), PlaceMove.jump);
        }
      case 'link':
        _followLink('${m['href']}', m['external'] == true);
      case 'key':
        key('${m['key']}', shift: m['shift'] == true);
      case 'pinch':
        final scale = m['scale'];
        if (scale is num) _pinch(scale.toDouble(), done: m['done'] == true);
      case 'haptic':
        services.haptic();
      case 'bounds':
        if (_int(m['dir']) > 0) {
          finish();
        } else {
          announce('This is the first page.');
        }
    }
  }

  Annotation? _mark(String id) {
    for (final a in markList.value) {
      if (a.id == id) return a;
    }
    return null;
  }

  Future<void> _giveChapter(Book book, int index) async {
    if (index < 0 || index >= book.parts) return;
    PageMessage answer;
    try {
      answer = await book.chapter(index);
    } on ApiException catch (e) {
      answer = {
        'type': 'chapterError',
        'index': index,
        'message': e.unreachable
            ? 'This chapter isn’t on this device yet. Connect to load it.'
            : 'This chapter couldn’t be loaded. ${e.message}',
        'action': 'Try again',
      };
    }
    if (identical(this.book.value, book)) _tell(answer);
  }

  Future<void> _giveMath() async {
    final kit = _math ??= await mathKit();
    _tell({'type': 'mathKit', 'script': kit.script, 'css': kit.css});
  }

  void _turned(Book book, int chapter, PageMessage m) {
    final first = book.position(chapter, _int(m['first']));
    final last = book.position(chapter, math.max(_int(m['first']), _int(m['last'])));
    final reason = m['reason'];
    final byHand = reason == 'turn' || reason == 'scroll' || reason == 'link';
    final at = voiceAt.value;
    final reading = voice.value.on && voice.value.playing && at != null;
    page.value = (
      first: first,
      last: last,
      atStart: m['atStart'] == true && chapter == 0,
      atEnd: m['atEnd'] == true && chapter == book.parts - 1,
    );
    if (byHand) {
      finished.value = false;
      selection.value = null;
    }
    if (byHand || reason == 'go') {
      if (voice.value.on) {
        _setVoice(
          (v) => v.copyWith(away: reading && (at < first || at > last)),
        );
      }
      if (!reading) {
        final target = place.state.position;
        // A place that was gone to stays what it is while it is on the
        // screen; reading on by eye is the first word there.
        if (byHand || target < first || target > last) {
          _goTo(first, switch (reason) {
            'scroll' => PlaceMove.scroll,
            'link' => PlaceMove.jump,
            _ => PlaceMove.turn,
          });
        }
        if (reason == 'turn') announce('Page ${book.pageAt(first)}');
      }
      _read();
    } else if (reason == 'voice' && voice.value.away) {
      _setVoice((v) => v.copyWith(away: false));
    }
    _ribbon();
  }

  void _tapped(int chapter, PageMessage m) {
    final book = this.book.value;
    if (book == null) return;
    if (selection.value != null) {
      selection.value = null;
      return;
    }
    final word = m['word'] is num ? _int(m['word']) : -1;
    final mouse = m['mouse'] == true;
    // One tap always calls the controls: contents, search and the text size
    // stay in reach while the voice reads. Two on a word send it there.
    if (voice.value.on && word >= 0 && (mouse || m['double'] == true)) {
      listen(book.position(chapter, word));
      return;
    }
    // A mouse has no swipe: the sides of the page turn it, as they do for a
    // finger.
    final x = _int(m['x']);
    if (mouse &&
        word < 0 &&
        (x < _pageWidth * 0.22 || x > _pageWidth * 0.78)) {
      turn((x < _pageWidth / 2) == book.rtl ? 1 : -1);
      return;
    }
    toggleBars();
  }

  void _selected(Book book, int chapter, PageMessage m) {
    if (m['none'] == true || m['done'] != true) {
      if (selection.value?.mark == null) selection.value = null;
      return;
    }
    selection.value = ReaderSelection(
      start: book.position(chapter, _int(m['start'])),
      end: book.position(chapter, _int(m['end'])),
      text: '${m['text'] ?? ''}',
      box: _box(m['box']),
    );
  }

  void _followLink(String href, bool external) {
    final book = this.book.value;
    final inside = book is EpubBook ? book.resolve(href) : null;
    if (inside != null) {
      _tell({
        'type': 'go',
        'chapter': inside.part,
        if (inside.anchor != null) 'anchor': inside.anchor else 'word': 0,
      });
      if (!voice.value.playing) {
        _goTo(packPosition(inside.part, 0), PlaceMove.jump);
      }
      return;
    }
    final uri = Uri.tryParse(href);
    if (external &&
        uri != null &&
        const {'http', 'https', 'mailto', 'tel'}.contains(uri.scheme)) {
      onLink?.call(uri);
    }
  }

  void _pinch(double scale, {required bool done}) {
    final settings = services.settings;
    final next = (settings.reader.size * scale).round().clamp(14, 40);
    pinching.value = done ? null : next;
    if (done) settings.setReader({'size': next});
  }

  // ---- moving ------------------------------------------------------------------------------------

  /// The one way the place changes: kept on this phone, sent soon.
  void _goTo(int at, PlaceMove how) {
    place.move(at, how);
    position.value = place.state.position;
    back.value = place.state.back;
  }

  void turn(int dir) {
    if (finished.value) {
      if (dir < 0) finished.value = false;
      return;
    }
    final shown = original.value;
    if (shown != null) {
      showOriginal(shown + dir);
    } else {
      _tell({'type': 'turn', 'dir': dir});
    }
  }

  /// Go to a position. Far away is a jump: the way back stays.
  void go(int to, {WordRange? flash, bool returning = false}) {
    final book = this.book.value;
    if (book == null) return;
    final at = book.locate(to);
    final from = book.position(at.part, 0);
    finished.value = false;
    selection.value = null;
    original.value = null;
    _tell({
      'type': 'go',
      'chapter': at.part,
      'word': at.word,
      if (flash != null) 'flash': [flash.start - from, flash.end - from],
    });
    announce('Page ${book.pageAt(to)}');
    // While the voice reads, the place is the voice's: this is only a look
    // elsewhere.
    if (voice.value.playing) return;
    final here = to >= page.value.first && to <= page.value.last;
    final near = book.apart(to, place.state.position) < 300;
    if (returning) place.dropBack();
    _goTo(to, here || near || returning ? PlaceMove.turn : PlaceMove.jump);
  }

  /// False when the document has no such page.
  bool goToPage(String label) {
    final to = book.value?.pages.positionOf(label);
    if (to == null) return false;
    go(to);
    return true;
  }

  void firstPage() => go(book.value?.position(0, 0) ?? 0);

  // Not by counting words: a cover has none.
  void lastPage() {
    final b = book.value;
    if (b == null) return;
    go(
      b.isEpub
          ? packPosition(b.parts - 1, math.max(0, b.timeline.lengths.last - 1))
          : b.lastPosition,
    );
  }

  void goBack() {
    final to = back.value;
    if (to != null) go(to, returning: true);
  }

  void dropBack() {
    place.dropBack();
    back.value = null;
  }

  PlaceFacts? _facts(int at) {
    final book = this.book.value;
    if (book == null) return null;
    final now = page.value;
    final done =
        at >= book.lastPosition ||
        (now.last >= book.lastPosition && at >= now.first && at <= now.last);
    final progress = done ? 1.0 : book.timeline.fractionOf(at);
    final here = book.locate(at);
    WidgetBridge.instance.setReading(
      id: id,
      title: book.title,
      progress: progress,
    );
    return (
      progress: progress,
      lastWordIndex: book.isEpub ? here.word : at,
      lastPage: book.isEpub ? here.part : int.tryParse(book.pageAt(at)),
      chapter: book.hasChapters ? book.chapterTitle(at) : '',
    );
  }

  /// The place may be somewhere else now: another device read on.
  void _adopt() {
    if (_closed) return;
    back.value = place.state.back;
    if (!place.state.go) return;
    place.shown();
    final book = this.book.value;
    if (book == null) return;
    final to = book.within(place.state.position);
    position.value = to;
    finished.value = false;
    if (voice.value.on) stopVoice();
    final at = book.locate(to);
    _tell({
      'type': 'go',
      'chapter': at.part,
      'word': at.word,
      'reason': 'open',
    });
    place.keep();
    if (place.state.back != null) {
      announce(
        'Moved to page ${book.pageAt(to)}, where you stopped on another device.',
      );
    }
  }

  /// Something was read: count the seconds since the last sign of it.
  void _read({bool sign = true}) {
    final now = services.clock();
    final since = _active;
    final reading = !_hidden || voice.value.playing;
    if (reading && since != null && book.value != null) {
      final s = now.difference(since).inMilliseconds / 1000;
      place.read(math.min(_idleSeconds, s));
    }
    if (sign || reading) _active = now;
  }

  // ---- around the page ---------------------------------------------------------------------

  /// The controls, on and off. (A screen reader always has them.)
  void toggleBars() {
    if (!_beside) {
      setSkim(!skim.value);
    } else if (!_screenReader) {
      bars.value = !bars.value;
      selection.value = null;
    }
  }

  void setSkim(bool on) {
    skim.value = on;
    selection.value = null;
    _sendSkim();
  }

  void _sendSkim() => _tell({
    'type': 'skim',
    'on': skim.value,
    'top': _skimBars.top,
    'bottom': _skimBars.bottom,
  });

  /// Back: closes what is open, the innermost first. False when nothing is.
  bool escape() {
    if (selection.value != null) {
      dropSelection();
    } else if (finished.value) {
      finished.value = false;
    } else if (original.value != null) {
      original.value = null;
    } else if (skim.value) {
      setSkim(false);
    } else {
      return false;
    }
    return true;
  }

  void say(String text, [VoidCallback? undo]) =>
      toasts.show(text, undo: undo);

  void finish() {
    final book = this.book.value;
    if (book == null) return;
    skim.value = false;
    selection.value = null;
    _sendSkim();
    finished.value = true;
    _goTo(book.lastPosition, PlaceMove.turn);
    announce('You finished “${book.title}”.');
  }

  void leaveEnd() => finished.value = false;

  void readAgain() {
    finished.value = false;
    firstPage();
    dropBack(); // nobody means to go back to the end
  }

  // ---- bookmarks, highlights, notes ----------------------------------------------------------

  void _paintMarks() {
    final book = this.book.value;
    if (book == null) return;
    final items = <PageMessage>[];
    for (final a in markList.value) {
      if (!a.isHighlight) continue;
      final from = book.locate(a.wordStart);
      final to = book.locate(a.wordEnd);
      // One from an older app can run over the end of a part.
      for (var c = from.part; c <= to.part; c++) {
        items.add({
          'id': a.id,
          'chapter': c,
          'start': c == from.part ? from.word : 0,
          'end': c == to.part ? to.word : 1000000000,
          'color': a.color,
          'note': a.note.isNotEmpty && c == to.part,
        });
      }
    }
    _tell({'type': 'marks', 'items': items});
    _ribbon();
  }

  bool get bookmarked =>
      bookmarksIn(markList.value, page.value.first, page.value.last).isNotEmpty;

  void _ribbon() => _tell({'type': 'ribbon', 'on': bookmarked});

  void bookmark() {
    final book = this.book.value;
    if (book == null) return;
    final now = page.value;
    final before = marks.all;
    final r = toggleBookmark(
      before,
      id: services.newId(),
      start: now.first,
      end: now.last,
      excerpt: book.excerpt(now.first, math.min(now.last, now.first + 11)),
      page: book.pageAt(now.first),
      now: _now(),
    );
    marks.change(r.items);
    if (r.added) {
      announce('Bookmark added.');
    } else {
      say('Bookmark removed.', () => _restore(before, r.items));
    }
  }

  /// Puts back what an Undo is about: the same items, newer than their
  /// deletion.
  void _restore(List<Annotation> before, List<Annotation> after) {
    final lost = {for (final a in before) if (!a.isDeleted) a.id: a};
    final gone = {
      for (final a in after)
        if (a.isDeleted && lost.containsKey(a.id)) a.id,
    };
    final at = _now();
    marks.change(
      sortAnnotations([
        for (final a in marks.all)
          if (a.isDeleted && gone.contains(a.id))
            Annotation.tryParse({
              ...lost[a.id]!.toJson(),
              'updatedAt': laterStamp(at, a.updatedAt),
            })!
          else
            a,
      ]),
    );
    announce('Restored.');
  }

  /// Colours the selection, or gives the open highlight another colour.
  void highlight(String color) {
    final s = selection.value;
    if (s == null) return;
    final mark = s.mark;
    if (mark != null) {
      marks.change(editAnnotation(marks.all, mark, color: color, now: _now()));
    } else {
      _addMark(s, color);
    }
    dropSelection();
  }

  String _addMark(ReaderSelection s, String color) {
    final book = this.book.value;
    final r = addHighlight(
      marks.all,
      id: services.newId(),
      wordStart: s.start,
      wordEnd: s.end,
      color: color,
      page: book?.pageAt(s.start),
      now: _now(),
      excerptOf: (a, b) {
        final words = book?.excerpt(a, b) ?? '';
        return words.isEmpty ? s.text : words;
      },
    );
    marks.change(r.items);
    announce('Highlighted.');
    return r.id;
  }

  /// The highlight to write a note on; on a fresh selection it is made first.
  String? noteTarget() {
    final s = selection.value;
    if (s == null) return null;
    final mark = s.mark ?? _addMark(s, 'yellow');
    dropSelection();
    return mark;
  }

  Annotation? markOf(String id) => _mark(id);

  /// Writes down a note that is being typed, before the app goes to the
  /// background or the document closes (NotePanel sets it).
  VoidCallback? draft;

  void saveNote(String id, String note) {
    final a = _mark(id);
    if (a != null && a.note != note.trim()) {
      marks.change(editAnnotation(marks.all, id, note: note, now: _now()));
    }
  }

  void remove(String id) {
    final before = marks.all;
    final a = _mark(id);
    if (a == null) return;
    final after = deleteAnnotation(before, id, now: _now());
    marks.change(after);
    dropSelection();
    say(
      a.isBookmark
          ? 'Bookmark removed.'
          : a.note.isEmpty
          ? 'Highlight removed.'
          : 'Highlight and note removed.',
      () => _restore(before, after),
    );
  }

  void dropSelection() {
    _tell({'type': 'clear'});
    selection.value = null;
  }

  /// The sentence the person is at, for "Explain"; a very short one with
  /// the next.
  String sentenceHere() {
    final s = book.value?.stream(place.state.position);
    if (s == null || s.words.isEmpty) return '';
    final at = math.max(0, place.state.position - s.start);
    var (:first, :last) = sentenceAt(s.ends, at);
    while (last - first < 6 && last + 1 < s.words.length) {
      last = sentenceAt(s.ends, last + 1).last;
    }
    return s.words
        .sublist(first, math.min(last + 1, first + 80))
        .where((w) => w != '[image]' && w != '[equation]')
        .join(' ');
  }

  String notesMarkdown() {
    final b = book.value;
    return b == null
        ? ''
        : annotationsMarkdown(
            title: b.title,
            author: b.author,
            items: markList.value,
            chapterOf: (a) => b.chapterTitle(a.wordStart),
          );
  }

  // ---- search, sources ---------------------------------------------------------------------------

  Future<void> find(String query) async {
    final book = this.book.value;
    final turn = ++_searching;
    final q = query.trim();
    if (book == null || q.isEmpty) {
      search.value = SearchNow(query: query);
      return;
    }
    search.value = SearchNow(query: query, busy: true, hits: search.value.hits);
    try {
      final r = await book.search(q);
      if (turn != _searching || _closed) return;
      search.value = SearchNow(query: query, hits: r.hits, more: r.more);
      final n = r.hits.length;
      announce(
        n == 0
            ? 'Nothing found.'
            : '$n${r.more ? ' or more' : ''} ${n == 1 ? 'result' : 'results'}.',
      );
    } on ApiException catch (e) {
      if (turn != _searching || _closed) return;
      search.value = SearchNow(
        query: query,
        error: e.unreachable
            ? 'Searching a book needs a connection.'
            : e.message,
      );
    }
  }

  void openHit(int i) {
    final s = search.value;
    final hit = s.hits?[i];
    if (hit == null) return;
    search.value = SearchNow(
      query: s.query,
      hits: s.hits,
      more: s.more,
      at: i,
    );
    go(hit.start, flash: (start: hit.start, end: hit.end));
  }

  /// One of Ask's sources: to the passage, or at least to its page.
  Future<bool> cite(Citation c) async {
    final book = this.book.value;
    if (book == null) return false;
    WordRange? hit;
    if (c.excerpt.isNotEmpty) {
      try {
        hit = await book.find(c.excerpt);
      } on ApiException {
        hit = null;
      }
    }
    if (hit != null) {
      go(hit.start, flash: hit);
      return true;
    }
    return !book.isEpub && c.page != null && goToPage('${c.page}');
  }

  // ---- catch me up ------------------------------------------------------------------------------

  /// There is enough before this place for a recap.
  bool get canCatchUp {
    final b = book.value;
    return b != null &&
        b.timeline.offsetOf(place.state.position) >= kRecapWords;
  }

  Future<void> catchUp() async {
    final book = this.book.value;
    if (book == null) return;
    recapOffered.value = false;
    recap.value = const RecapNow(busy: true);
    final at = book.locate(place.state.position);
    try {
      final r = await source.recap(
        id,
        chapter: book.isEpub ? at.part : 0,
        word: book.isEpub ? at.word : place.state.position,
      );
      recap.value = RecapNow(recap: r);
      announce('The recap is ready.');
    } on ApiException catch (e) {
      final latest = [
        for (final a in markList.value)
          if (a.isHighlight && a.wordStart < place.state.position) a,
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      recap.value = RecapNow(
        lastWords: _lastWords(book),
        marks: latest.take(3).toList(),
        note: e.status == 422
            ? 'There is too little before this page for a recap.'
            : e.unreachable
            ? 'A recap needs a connection. Here is the last thing before this page.'
            : 'The recap didn’t work this time. ${e.message}',
      );
    }
  }

  /// The three sentences before the place.
  String _lastWords(Book book) {
    final s = book.stream(place.state.position);
    if (s == null) return '';
    final at = math.max(0, place.state.position - s.start);
    var from = at;
    for (var i = 0; i < 3; i++) {
      from = sentenceBefore(s.ends, math.max(0, from - 1));
    }
    return at > 0 ? s.words.sublist(from, at).join(' ') : '';
  }

  // ---- original pages ----------------------------------------------------------------------------

  /// The number of page pictures, 0 when the document has none.
  int get originals => doc.value.hasPages ? doc.value.pageCount ?? 0 : 0;

  /// The original page the place is on.
  int get pageHere {
    final b = book.value;
    if (b == null || !b.pages.real) return 1;
    return int.tryParse(b.pageAt(place.state.position)) ?? 1;
  }

  /// Looking at the pages never moves the reading place.
  void showOriginal([int? n]) {
    if (originals == 0) return;
    final to = (n ?? pageHere).clamp(1, originals);
    if (to == original.value) return;
    if (original.value == null) {
      pause();
      skim.value = false;
      selection.value = null;
      _sendSkim();
    } else {
      announce('Page $to');
    }
    original.value = to;
  }

  /// Back to the text, where it was left.
  void hideOriginal() => original.value = null;

  /// Read the text of the original page in view.
  void readOriginal() {
    final n = original.value;
    if (n == null) return;
    final to = book.value?.pages.positionOf('$n');
    if (to == null || n == pageHere) {
      hideOriginal();
    } else {
      go(to);
    }
  }

  // ---- the voice ----------------------------------------------------------------------------------

  @override
  String get spokenTitle => doc.value.title;
  @override
  String get spokenAuthor => book.value?.author ?? doc.value.author;
  @override
  bool get isSpeaking => voice.value.playing || voice.value.loading;

  VoiceSettings _voiceSettings() {
    final s = services.settings;
    final lang = book.value?.lang ?? 'en';
    return (
      voice: s.voiceFor(lang),
      lang: lang,
      wpm: s.wpm,
      pitch: s.pitch,
    );
  }

  /// Read aloud: from here, from the selection, from where the voice was if
  /// that is on this page, else from the place, else the first word on it.
  @override
  void listen([int? from]) {
    final book = this.book.value;
    if (book == null) return;
    final now = page.value;
    bool here(int? p) => p != null && p >= now.first && p <= now.last;
    var at = from ?? selection.value?.start;
    if (at == null && here(voiceAt.value)) at = voiceAt.value;
    final shown = original.value;
    if (shown != null) {
      final to = book.pages.positionOf('$shown');
      if (to != null && shown != pageHere) at = to;
      say(
        'Reading aloud works in flowing text. Switched over at page $shown.',
      );
      original.value = null;
      if (at != null) go(at);
    }
    // (the place itself when it is on this page: a chapter can start half
    // way down)
    at ??= here(place.state.position) ? place.state.position : now.first;
    if (finished.value) at = book.position(0, 0);
    _tell({'type': 'clear'});
    selection.value = null;
    finished.value = false;
    _playFrom(at);
  }

  void toggleListen() => isSpeaking ? pause() : listen();

  @override
  void pause() {
    _carry += 1;
    if (!isSpeaking) return;
    unawaited(_player.stop());
    _quiet();
  }

  /// The voice fell silent: what was read goes to the server now.
  void _quiet({String? message}) {
    final was = voice.value.playing;
    _setVoice(
      (v) => v.copyWith(
        playing: false,
        loading: false,
        message: (text: message),
      ),
    );
    if (message != null) announce(message);
    if (!was) return;
    _read(sign: false);
    _point();
    place.leave();
    services.listening.update(this);
  }

  /// Closes the voice: its bar and its mark on the page go.
  @override
  void stopVoice() {
    _carry += 1;
    _sleepTimer?.cancel();
    unawaited(_player.stop());
    if (voice.value.playing) _read(sign: false);
    voice.value = const VoiceNow();
    voiceAt.value = null;
    _tell({'type': 'hush'});
    place.leave();
    services.listening.end(this);
  }

  void _playFrom(int at) {
    final book = this.book.value;
    if (book == null) return;
    _setVoice(
      (v) => v.copyWith(on: true, away: false, message: (text: null)),
    );
    final s = book.stream(at);
    if (s != null) {
      _speakIn(s, at);
      return;
    }
    // A chapter nobody has counted yet.
    final turn = ++_carry;
    unawaited(_player.stop());
    _setVoice((v) => v.copyWith(loading: true));
    voiceAt.value = at;
    unawaited(
      book.loadStream(at).then(
        (s) {
          if (turn == _carry) _speakIn(s, at);
        },
        onError: (Object e) {
          if (turn != _carry) return;
          _quiet(
            message: e is ApiException && e.unreachable
                ? 'This chapter isn’t on this device yet. Connect to hear it.'
                : '$e',
          );
        },
      ),
    );
  }

  void _speakIn(WordStream s, int at) {
    _carry += 1;
    _stream = s;
    final from = at - s.start;
    // Nothing to say in this chapter (a cover, a blank page): the next one.
    if (!s.speaksFrom(from)) {
      unawaited(_goOn(at));
      return;
    }
    _setVoice((v) => v.copyWith(playing: true, loading: false));
    services.listening.begin(this);
    _spoken = _voiceSettings();
    _player.limit = _chapterLimit(at);
    unawaited(_player.play(s, from, _spoken));
    _countAhead(at);
  }

  /// The next chapter's words, before they are needed.
  void _countAhead(int at) {
    final book = this.book.value;
    if (book is! EpubBook) return;
    final next = book.locate(at).part + 1;
    if (next >= book.parts) return;
    unawaited(
      book
          .loadStream(packPosition(next, 0))
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  /// The end of a book's chapter: into the next one that has words.
  Future<void> _goOn(int at) async {
    final book = this.book.value;
    if (book == null) return;
    final part = book.locate(at).part;
    if (!book.isEpub || part + 1 >= book.parts) {
      stopVoice();
      finish();
      return;
    }
    if (voice.value.sleep?.kind == SleepKind.chapter) {
      _asleep(packPosition(part + 1, 0));
      return;
    }
    final turn = ++_carry;
    for (var next = part + 1; next < book.parts; next++) {
      final to = packPosition(next, 0);
      final WordStream s;
      try {
        s = await book.loadStream(to);
      } on ApiException catch (e) {
        if (turn != _carry) return;
        voiceAt.value = to;
        _quiet(
          message: e.unreachable
              ? 'The next chapter isn’t on this device yet. Connect to go on.'
              : e.message,
        );
        return;
      }
      if (turn != _carry) return;
      if (s.speaksFrom(0)) {
        _speakIn(s, to);
        return;
      }
    }
    stopVoice();
    finish();
  }

  void _spoke(int i) {
    final s = _stream;
    if (s == null || !voice.value.on) return;
    final at = s.start + i;
    _goTo(at, PlaceMove.voice);
    _read();
    voiceAt.value = at;
    if (voice.value.away && at >= page.value.first && at <= page.value.last) {
      _setVoice((v) => v.copyWith(away: false));
    }
    _point();
  }

  /// Shows on the page where the voice is. (Not while nobody sees it: a web
  /// view behind a dark screen would only pile the commands up.)
  void _point() {
    final book = this.book.value;
    final s = _stream;
    final at = voiceAt.value;
    if (book == null || s == null || at == null || !voice.value.on) return;
    final here = book.locate(at);
    final from = book.position(here.part, 0) - s.start;
    final sentence = sentenceAt(s.ends, at - s.start);
    final follow = services.settings.reader.follow && !voice.value.away;
    if (!_hidden) {
      _tell({
        'type': 'speak',
        'chapter': here.part,
        'word': here.word,
        'sentence': [sentence.first - from, sentence.last - from],
        'playing': voice.value.playing,
        'follow': follow,
      });
    }
    if (!follow &&
        !_hidden &&
        voice.value.playing &&
        !voice.value.away &&
        (at < page.value.first || at > page.value.last)) {
      _setVoice((v) => v.copyWith(away: true));
    }
  }

  void _voiceEnded(PlayEnd why) {
    final at = voiceAt.value;
    final book = this.book.value;
    if (at == null || book == null) return;
    if (why == PlayEnd.end) {
      unawaited(_goOn(at));
    } else {
      _asleep(math.min(at + 1, book.lastPosition));
    }
  }

  void _voiceFailed(String message) => _quiet(message: message);

  void backToVoice() {
    final at = voiceAt.value;
    final book = this.book.value;
    if (at == null || book == null) return;
    _setVoice((v) => v.copyWith(away: false));
    final to = book.locate(at);
    _tell({
      'type': 'go',
      'chapter': to.part,
      'word': to.word,
      'reason': 'voice',
    });
    _point();
  }

  @override
  void sentence(int dir) => _step(
    dir,
    (s, i) => dir < 0 ? sentenceBefore(s.ends, i) : sentenceAfter(s.ends, i),
  );

  void paragraph(int dir) => _step(
    dir,
    (s, i) =>
        dir < 0 ? paragraphBefore(s.paraOf, i) : paragraphAfter(s.paraOf, i),
  );

  void _step(int dir, int Function(WordStream s, int i) next) {
    final book = this.book.value;
    final s = _stream;
    final at = voiceAt.value;
    if (book == null || s == null || at == null || !voice.value.on) return;
    final i = at - s.start;
    final to = next(s, i);
    // At either end of a chapter: over into the next one.
    if (to == i || (dir < 0 && i == 0)) {
      final part = book.locate(at).part + dir;
      if (book.isEpub && part >= 0 && part < book.parts) {
        _seek(packPosition(part, 0));
      }
      return;
    }
    _seek(s.start + to);
  }

  /// Moves the voice: it goes on from there, or waits there when paused.
  void _seek(int to) {
    if (isSpeaking) {
      _playFrom(to);
      return;
    }
    _setVoice((v) => v.copyWith(away: false));
    voiceAt.value = to;
    _goTo(to, PlaceMove.voice);
    place.keep();
    _point();
    if (to < page.value.first || to > page.value.last) backToVoice();
  }

  // ---- the sleep timer ------------------------------------------------------------------------------

  void setSleep(Sleep? sleep) {
    _sleepTimer?.cancel();
    _setVoice((v) => v.copyWith(sleep: (to: sleep)));
    final at = voiceAt.value;
    _player.limit = at == null ? null : _chapterLimit(at);
    if (sleep?.kind == SleepKind.time) {
      _sleepTimer = Timer(Duration(minutes: sleep!.minutes), _sleepy);
    }
    announce(switch (sleep?.kind) {
      null => 'Sleep timer off.',
      SleepKind.chapter => 'Reading stops at the end of this chapter.',
      SleepKind.time => 'Reading stops in ${sleep!.minutes} minutes.',
    });
  }

  /// Time is up: to the end of this sentence, then quiet.
  void _sleepy() {
    final s = _stream;
    final at = voiceAt.value;
    if (voice.value.playing && s != null && at != null) {
      _player.limit = sentenceAt(s.ends, at - s.start).last + 1;
    } else {
      _setVoice((v) => v.copyWith(sleep: (to: null)));
    }
  }

  /// Where "end of chapter" is in the words being read, when that is what
  /// the timer says. (A book is read chapter by chapter: _goOn stops there.)
  int? _chapterLimit(int at) {
    final book = this.book.value;
    if (book == null ||
        book.isEpub ||
        voice.value.sleep?.kind != SleepKind.chapter) {
      return null;
    }
    final t = book.timeline;
    final next = t.chapterOf(at) + 1;
    return next < t.starts.length ? t.starts[next] : null;
  }

  void _asleep(int next) {
    _sleepTimer?.cancel();
    _carry += 1;
    voiceAt.value = next;
    _goTo(next, PlaceMove.voice);
    _setVoice((v) => v.copyWith(sleep: (to: null)));
    _quiet();
    say('The sleep timer stopped the voice.');
  }

  // ---- keys --------------------------------------------------------------------------------------------

  /// A key, from the app or from inside the page. True when it was used.
  bool key(String key, {bool shift = false}) {
    final book = this.book.value;
    if (key == 'Escape') return escape();
    if (book == null && original.value == null) return false;
    final rtl = book?.rtl ?? false;
    final settings = services.settings;
    switch (key) {
      case 'ArrowRight' || 'ArrowLeft':
        final dir = (key == 'ArrowRight') != rtl ? 1 : -1;
        shift ? sentence(dir) : turn(dir);
      case 'PageDown' || 'PageUp':
        turn(key == 'PageDown' ? 1 : -1);
      case 'Home' || 'End' when original.value != null:
        showOriginal(key == 'Home' ? 1 : originals);
      case 'Home':
        firstPage();
      case 'End':
        lastPage();
      case 'ArrowUp' || 'ArrowDown' when shift:
        paragraph(key == 'ArrowDown' ? 1 : -1);
      case 'ArrowUp' || 'ArrowDown' when settings.reader.ruler:
        _tell({'type': 'line', 'by': key == 'ArrowDown' ? 1 : -1});
      case 'Enter' when _beside ? !bars.value : !skim.value:
        toggleBars();
      case ' ':
        toggleListen();
      case 'b' || 'B':
        if (original.value == null) bookmark();
      case 'f' || 'F':
        toggleBars();
      case 'r' || 'R':
        settings.setReader({'ruler': !settings.reader.ruler});
      case '/':
        onOpen?.call('search');
      case 't' || 'T':
        onOpen?.call('contents');
      case 'd' || 'D':
        onOpen?.call('display');
      case 's' || 'S':
        onOpen?.call('study');
      case 'c' || 'C':
        onOpen?.call('calm');
      default:
        return false;
    }
    return true;
  }
}

/// Why preparing a document didn't work, said plainly.
String failureWords(DocumentSummary doc) {
  final raw = doc.ingestError ?? '';
  final stage =
      doc.ingestStage ??
      RegExp(r'^failed at (\w+)', caseSensitive: false).firstMatch(raw)?[1] ??
      '';
  bool says(String words) => RegExp(words, caseSensitive: false).hasMatch(raw);
  if (says('no text found|no extractable text')) {
    return 'No readable text was found in this file. If it is a scan, a copy '
        'with a text layer will work better.';
  }
  if (says('password|encrypt')) {
    return 'This file is locked with a password, so it can’t be read.';
  }
  if (says('too large|too big|budget|entries')) {
    return 'This file is larger than the server can process.';
  }
  return switch (stage.toLowerCase()) {
    'parsing' ||
    'extracting' => 'NeuroPal couldn’t read the text in this file.',
    'chunking' =>
      'The file was read, but splitting it into passages didn’t finish.',
    'embedding' =>
      'The text was read, but preparing it for questions didn’t finish.',
    _ => 'Processing didn’t finish.',
  };
}
