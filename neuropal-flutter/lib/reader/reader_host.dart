// The document that is open, whatever screen shows: the reader draws it, and
// while its voice reads, the line at the bottom of the other screens can
// pause it and lead back.

import 'package:flutter/widgets.dart';

import '../data/models.dart';
import '../services.dart';
import 'outbox.dart';
import 'reader_session.dart';

class ReaderHost extends ChangeNotifier {
  ReaderHost(this.services) {
    _outbox = Outbox(services, isOpen: (id) => _session?.id == id);
    _lifecycle = AppLifecycleListener(
      onHide: () => _session?.hidden(),
      onShow: () => _session?.returned(),
    );
  }

  final AppServices services;
  late final Outbox _outbox;
  late final AppLifecycleListener _lifecycle;
  ReaderSession? _session;

  ReaderSession? get session => _session;

  /// The voice's bar is open: it goes on without the reader's screen.
  bool get listening => _session?.voice.value.on ?? false;

  /// Something the reader's screen should show when it opens.
  String? _asked;
  String? takeAsked() {
    final asked = _asked;
    _asked = null;
    return asked;
  }

  void start() => _outbox.start();

  /// Opens a document, or goes on with it when it is the one that is open.
  void open(DocumentSummary doc, {bool ask = false, bool listen = false}) {
    final now = _session;
    if (now != null && now.id == doc.id && now.phase.value == ReadingPhase.open) {
      if (ask) _asked = 'ask';
      if (listen && !now.isSpeaking) now.listen();
      return;
    }
    close();
    final next = _session = ReaderSession(
      services,
      doc,
      askFirst: ask,
      listenFirst: listen,
    );
    next.voice.addListener(notifyListeners);
    next.start();
    notifyListeners();
  }

  void close() {
    final now = _session;
    if (now == null) return;
    _session = null;
    now.voice.removeListener(notifyListeners);
    now.close();
    notifyListeners();
  }

  @override
  void dispose() {
    _outbox.stop();
    _lifecycle.dispose();
    _session?.close();
    _session = null;
    super.dispose();
  }
}
