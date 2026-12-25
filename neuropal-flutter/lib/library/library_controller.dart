// The library: the list of documents, from the server or as it was the last
// time, how it is shown, and what can be done with a document. The list is
// asked for again only while something is being prepared and somebody looks
// at it, and the next request waits for the last one's answer.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/backend.dart';
import '../data/models.dart';
import '../data/shelf.dart';
import '../reader/keep.dart';
import '../services.dart';
import '../widgets/announce.dart';
import 'document_facts.dart';
import 'upload_controller.dart';

class LibraryController extends ChangeNotifier {
  LibraryController(this.services) {
    _demo = services.settings.demoMode;
    _wasOnline = services.backend.isOnline;
    services.settings.addListener(_onSettings);
    services.backend.addListener(_onBackend);
    uploads = UploadController(
      source: () => services.api,
      isDemo: () => services.settings.demoMode,
      onUploaded: _adopt,
    );
    try {
      final view = jsonDecode(services.prefs.getString(_kView) ?? '{}');
      if (view is Map) {
        _order = LibraryOrder.values.asNameMap()[view['order']] ?? _order;
        _covers = view['covers'] != false;
      }
    } on FormatException {
      // As it comes.
    }
  }

  static const _kView = 'np.library.view';
  static const pollInterval = Duration(seconds: 3);

  final AppServices services;

  /// Files on their way (its own listeners: a percent more repaints a row,
  /// not the whole list).
  late final UploadController uploads;

  List<DocumentSummary> _docs = const [];
  bool _loading = false;
  bool _loadedOnce = false;
  bool _reload = false;
  ApiException? _error;
  Timer? _poll;
  bool _inView = false;
  late bool _demo;
  late bool _wasOnline;
  bool _disposed = false;
  Map<String, SavedDocument> _saved = const {};

  /// Bumped by [clear]: answers to what was asked before it are dropped.
  int _epoch = 0;

  List<DocumentSummary> get documents => _docs;
  bool get loading => _loading;

  /// The first answer is here, whatever it was.
  bool get loadedOnce => _loadedOnce;

  /// Why the list couldn't be had.
  ApiException? get error => _error;
  bool get isDemo => services.settings.demoMode;

  /// Documents whose copy on this phone is complete.
  Map<String, SavedDocument> get saved => _saved;

  DocumentSummary? byId(String id) {
    for (final d in _docs) {
      if (d.id == id) return d;
    }
    return null;
  }

  // ---- how it is shown -----------------------------------------------------------

  LibraryOrder _order = LibraryOrder.read;
  LibraryOrder get order => _order;
  bool _covers = true;

  /// As covers, else as rows.
  bool get covers => _covers;

  void show({LibraryOrder? order, bool? covers}) {
    _order = order ?? _order;
    _covers = covers ?? _covers;
    unawaited(
      services.prefs.setString(
        _kView,
        jsonEncode({'order': _order.name, 'covers': _covers}),
      ),
    );
    _notify();
  }

  /// Somebody looks at the list (or not any more).
  void setInView(bool on) {
    if (on == _inView) return;
    _inView = on;
    if (on) {
      unawaited(refresh(quiet: true));
      unawaited(lookSaved());
    }
    _schedule();
  }

  // ---- the list ---------------------------------------------------------------------

  /// [quiet]: the list on the screen stays, nothing says that it loads.
  Future<void> refresh({bool quiet = false}) async {
    if (_loading) {
      _reload = !quiet || _reload;
      return;
    }
    _loading = true;
    final epoch = _epoch;
    if (!quiet) _notify();
    final source = services.source;
    final shelf = services.shelf;
    // What it was the last time, at once.
    if (_docs.isEmpty && !source.isDemo) {
      final before = await shelf?.library();
      if (epoch != _epoch) return;
      if (before != null && _docs.isEmpty) {
        _docs = before;
        _notify();
      }
    }
    List<DocumentSummary>? docs;
    ApiException? error;
    try {
      docs = await source.listDocuments();
    } on ApiException catch (e) {
      error = e;
    }
    // Signed out meanwhile: this answer is the old session's.
    if (epoch != _epoch) return;
    _loading = false;
    _loadedOnce = true;
    if (source == services.source) {
      _error = error;
      if (docs != null) {
        _docs = docs;
        if (!source.isDemo && services.settings.keepDocuments) {
          unawaited(shelf?.saveLibrary(docs));
        }
      }
    }
    if (_reload || source != services.source) {
      _reload = false;
      unawaited(refresh());
      return;
    }
    _schedule();
    _notify();
  }

  void _schedule() {
    _poll?.cancel();
    _poll = null;
    if (_inView && !isDemo && _error == null && _docs.any((d) => d.isProcessing)) {
      _poll = Timer(pollInterval, () => unawaited(refresh(quiet: true)));
    }
  }

  /// Which documents open without a connection.
  Future<void> lookSaved() async {
    final epoch = _epoch;
    final list = await services.shelf?.documents() ?? const <SavedDocument>[];
    if (epoch != _epoch) return;
    _saved = {
      for (final s in list)
        if (s.complete) s.doc.id: s,
    };
    _notify();
  }

  /// Another session or another server: nothing of this one stays, and a
  /// running upload stops.
  void clear() {
    _epoch++;
    _poll?.cancel();
    _poll = null;
    _docs = const [];
    _saved = const {};
    _error = null;
    _loading = false;
    _loadedOnce = false;
    _reload = false;
    uploads.reset();
    _notify();
  }

  /// A document just uploaded from here is on the list at once.
  void _adopt(DocumentSummary doc) {
    if (isDemo) return;
    _docs = [
      doc,
      for (final d in _docs)
        if (d.id != doc.id) d,
    ];
    _error = null;
    _notify();
    unawaited(refresh(quiet: true));
  }

  void _put(DocumentSummary doc) {
    _docs = [for (final d in _docs) d.id == doc.id ? doc : d];
    _notify();
  }

  // ---- what can be done ----------------------------------------------------------------

  Future<void> rename(DocumentSummary doc, String title) async {
    await services.source.rename(doc.id, title);
    _put(doc.copyWith(title: title));
  }

  /// A document that is gone already counts as deleted.
  Future<void> delete(DocumentSummary doc) async {
    final shelf = services.shelf;
    try {
      await services.source.delete(doc.id);
    } on ApiException catch (e) {
      if (e.status != 404) rethrow;
    }
    _docs = [
      for (final d in _docs)
        if (d.id != doc.id) d,
    ];
    _saved = {..._saved}..remove(doc.id);
    _notify();
    await shelf?.forget(doc.id);
  }

  Future<void> processAgain(DocumentSummary doc) async {
    await services.source.processAgain(doc.id);
    announce('Preparing “${doc.title}” again.');
    await refresh(quiet: true);
  }

  /// Marks it as finished, or as unread when it is.
  Future<void> toggleFinished(DocumentSummary doc) async {
    final finished = !doc.isFinished;
    final now = services.clock().toUtc().toIso8601String();
    await services.source.saveProgress(doc.id, {
      'progress': finished ? 1 : 0,
      if (!finished) 'lastWordIndex': 0,
      if (!finished) 'lastPage': 0,
      'at': now,
    });
    _put(
      doc.copyWith(
        readingProgress: finished ? 1 : 0,
        finished: (at: finished ? now : null),
      ),
    );
  }

  /// Keeps a document on this phone until it is let go. False: no room.
  Future<bool> keep(DocumentSummary doc) async {
    final shelf = services.shelf;
    if (shelf == null) return false;
    await Keeper(source: services.source, shelf: shelf).keepNow(doc);
    await lookSaved();
    return _saved.containsKey(doc.id);
  }

  Future<void> letGo(DocumentSummary doc) async {
    await services.shelf?.drop(doc.id);
    await lookSaved();
  }

  // ---- inside ----------------------------------------------------------------------------

  void _onSettings() {
    if (services.settings.demoMode == _demo) return;
    _demo = services.settings.demoMode;
    _docs = const [];
    _error = null;
    unawaited(refresh());
  }

  void _onBackend() {
    final online = services.backend.isOnline;
    if (online && !_wasOnline && !isDemo && (_error != null || _docs.isEmpty)) {
      unawaited(refresh(quiet: _docs.isNotEmpty));
    }
    _wasOnline = online;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    uploads.dispose();
    services.settings.removeListener(_onSettings);
    services.backend.removeListener(_onBackend);
    super.dispose();
  }
}
