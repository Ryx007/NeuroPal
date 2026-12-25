// The long-lived objects the app is made of, created once at start-up
// (lib/main.dart) and handed to the widget tree with provider.
//
// Tests build their own AppServices with fakes (an in-memory HTTP client,
// a fake speech engine, in-memory sessions), which is why nothing here
// reaches for globals.

import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'auth/auth_controller.dart';
import 'data/backend.dart';
import 'data/demo_source.dart';
import 'data/document_source.dart';
import 'data/file_vault.dart';
import 'data/server_address.dart';
import 'data/session_store.dart';
import 'data/settings_controller.dart';
import 'data/shelf.dart';
import 'day/day_store.dart';
import 'day/day_sync.dart';
import 'library/covers.dart';
import 'pal/pal_api.dart';
import 'pal/pal_controller.dart';
import 'platform/widget_bridge.dart';
import 'reader/listening.dart';
import 'reader/speech_engine.dart';
import 'reader/wpm.dart';
import 'theme/appearance_controller.dart';
import 'theme/look_sync.dart';

class AppServices {
  /// [sessions] and [files] default to memory (tests, screenshots); the app
  /// passes the secure store and the phone's folder in main(). [clock] and
  /// [dayTimer] let tests set the day's time and drive sync's timers;
  /// [palTimer] drives Pal's Sit with me watcher.
  AppServices({
    required this.prefs,
    required this.engine,
    this.listening = const Listening(),
    http.Client? httpClient,
    AssetBundle? bundle,
    String server = kDefaultServer,
    SessionStore? sessions,
    FileVault? files,
    DateTime Function()? clock,
    DayTimerFactory? dayTimer,
    PalTimerFactory? palTimer,
  }) : sessions = sessions ?? SessionStore.memory(),
       files = files ?? MemoryVault(),
       clock = clock ?? DateTime.now,
       settings = SettingsController(prefs),
       voicePace = VoicePace(prefs) {
    backend = Backend(
      prefs: prefs,
      client: httpClient,
      defaultServer: server,
      sessions: this.sessions,
    );
    auth = AuthController(backend: backend, sessions: this.sessions);
    _demo = DemoDocumentSource(bundle: bundle);
    appearance = AppearanceController(prefs: prefs);
    lookSync = LookSync(look: appearance, backend: backend, auth: auth);
    // iOS Home/Lock Screen widgets wear the same look (no-op elsewhere).
    WidgetBridge.instance.attach(appearance);
    // Today (check-ins, anchors, the minimum day), kept on the phone and
    // synced with the account (started and stopped by lib/app.dart).
    day = DayStore(prefs: prefs, clock: clock);
    daySync = DaySync(
      store: day,
      backend: backend,
      auth: auth,
      prefs: prefs,
      timer: dayTimer,
    );
    // Pal, the assistant: the bubble's state, the brain dump, Talk's chat
    // and Sit with me (lib/pal/).
    pal = PalController(
      prefs: prefs,
      day: day,
      api: PalApi(backend),
      look: () => appearance.appearance.pal,
      timer: palTimer,
    );
  }

  final SharedPreferences prefs;
  final SpeechEngine engine;

  /// The lock screen's and the headset's controls while the voice reads.
  final Listening listening;
  final SessionStore sessions;

  /// Where saved documents, places and highlights lie on this phone.
  final FileVault files;
  final DateTime Function() clock;
  final SettingsController settings;

  /// How fast each voice of this phone really speaks.
  final VoicePace voicePace;
  late final Backend backend;
  late final AuthController auth;
  late final DemoDocumentSource _demo;
  late final AppearanceController appearance;
  late final LookSync lookSync;
  late final DayStore day;
  late final DaySync daySync;
  late final PalController pal;

  late final Covers covers = Covers(this);

  ApiDocumentSource? _api;
  int _apiSession = -1;

  /// The library of the server in use, for the session in use. Another
  /// server or another person means another object: whoever holds one (an
  /// open document, an upload) goes on with where it began.
  ApiDocumentSource get api {
    if (_apiSession != auth.session) {
      _apiSession = auth.session;
      _api = ApiDocumentSource(backend, auth.server);
    }
    return _api!;
  }

  /// The document source the person chose (the demo only when asked for).
  DocumentSource get source => settings.demoMode ? _demo : api;

  /// A small tap in the hand: a word was selected, a bookmark is there.
  void haptic() => unawaited(HapticFeedback.selectionClick());

  static final Random _random = Random.secure();

  /// A UUID (v4), for what is made on this phone and sent later.
  String newId() {
    final b = List.generate(16, (_) => _random.nextInt(256));
    b[6] = b[6] & 0x0f | 0x40;
    b[8] = b[8] & 0x3f | 0x80;
    final hex = [for (final v in b) v.toRadixString(16).padLeft(2, '0')].join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Why something that needs the server can't be used; null = it can.
  /// [what] names it: "Ask", "Study".
  String? whyNot(String what) {
    if (settings.demoMode) {
      return '$what works with your own documents. Turn off the demo library '
          'in Settings to use it.';
    }
    if (auth.needsSignIn) return '$what needs you to sign in again.';
    return backend.state == BackendState.offline
        ? '$what needs a connection. ${backend.offlineMessage()}'
        : null;
  }

  /// What this phone keeps of that library; null while nobody knows whose
  /// it is.
  Shelf? get shelf {
    final account = settings.demoMode ? 'demo' : auth.user?.id;
    return account == null || account.isEmpty ? null : Shelf(files, account);
  }
}
