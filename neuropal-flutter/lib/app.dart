// The app root: hands the long-lived controllers to the widget tree
// (provider), builds the theme from the person's appearance, and puts the
// sign-in screen in front of everything while the server needs one. Day
// sync runs while the app is alive (it syncs when the app comes back to the
// front).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'ask/ask_controller.dart';
import 'auth/auth_controller.dart';
import 'auth/sign_in_screen.dart';
import 'calm/calm_screen.dart';
import 'data/backend.dart';
import 'data/settings_controller.dart';
import 'day/day_store.dart';
import 'day/day_sync.dart';
import 'library/library_controller.dart';
import 'pal/pal_controller.dart';
import 'platform/phone.dart';
import 'reader/reader_host.dart';
import 'reader/reader_screen.dart';
import 'reader/reading_page.dart';
import 'services.dart';
import 'shell/app_shell.dart';
import 'shell/places.dart';
import 'shell/toasts.dart';
import 'study/study_controller.dart';
import 'theme/appearance_controller.dart';
import 'theme/np_style.dart';

class NeuroPalApp extends StatefulWidget {
  const NeuroPalApp({
    super.key,
    required this.services,
    this.readingPage = webReadingPage,
  });

  final AppServices services;

  /// Draws the reader's page. (Tests have no web view.)
  final ReadingPageBuilder readingPage;

  @override
  State<NeuroPalApp> createState() => _NeuroPalAppState();
}

class _NeuroPalAppState extends State<NeuroPalApp> {
  late final LibraryController _library = LibraryController(widget.services);
  late final ReaderHost _reader = ReaderHost(widget.services);
  final AskController _ask = AskController();
  final Shell _shell = Shell();
  final Toasts _toasts = Toasts();
  late final StudyController _study = StudyController(
    clock: widget.services.clock,
  );
  late final AppLifecycleListener _lifecycle;
  late int _session;
  late bool _out;

  /// Whether a screen reader is on; null as long as the phone doesn't say.
  bool? _screenReader;

  @override
  void initState() {
    super.initState();
    unawaited(
      const Phone().watchScreenReader((on) {
        if (mounted) setState(() => _screenReader = on);
      }),
    );
    final services = widget.services;
    _session = services.auth.session;
    _out = services.auth.needsSignIn;
    services.auth.addListener(_onAuthChanged);
    services.backend.watch(true);
    final sync = services.daySync;
    // Back to the front (not just the notification shade closing): sync.
    _lifecycle = AppLifecycleListener(
      onShow: () {
        services.backend.watch(true);
        sync.onForeground();
      },
      onHide: () {
        services.backend.watch(false);
        sync.onBackground();
      },
    );
    // After the first frame: starting may notify listeners at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      sync.start();
      services.lookSync.start();
      _reader.start();
    });
  }

  /// A session ended (signed out, the server said 401, another server) or
  /// began. Nothing of the old one stays: no open document, no list, no Ask
  /// threads, no Pal chat (and on sign-out no running sit).
  void _onAuthChanged() {
    final auth = widget.services.auth;
    if (auth.session == _session) return;
    _session = auth.session;
    final ended = !_out;
    _out = auth.needsSignIn;
    _reader.close();
    _shell.reset();
    _toasts.clear();
    _library.clear();
    _ask.clear();
    _study.clear();
    widget.services.covers.clear();
    // (what was said before anybody signed in belongs to this phone)
    if (ended) widget.services.pal.forgetSession(endSit: _out);
  }

  @override
  void dispose() {
    unawaited(const Phone().watchScreenReader(null));
    widget.services.auth.removeListener(_onAuthChanged);
    widget.services.daySync.stop();
    widget.services.lookSync.stop();
    widget.services.backend.watch(false);
    _lifecycle.dispose();
    _library.dispose();
    _reader.dispose();
    _ask.dispose();
    _study.dispose();
    _shell.dispose();
    _toasts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    return MultiProvider(
      providers: [
        Provider<AppServices>.value(value: services),
        ChangeNotifierProvider<Backend>.value(value: services.backend),
        ChangeNotifierProvider<AuthController>.value(value: services.auth),
        ChangeNotifierProvider<SettingsController>.value(value: services.settings),
        ChangeNotifierProvider<AppearanceController>.value(
          value: services.appearance,
        ),
        ChangeNotifierProvider<LibraryController>.value(value: _library),
        ChangeNotifierProvider<ReaderHost>.value(value: _reader),
        Provider<ReadingPageBuilder>.value(value: widget.readingPage),
        ChangeNotifierProvider<AskController>.value(value: _ask),
        ChangeNotifierProvider<StudyController>.value(value: _study),
        ChangeNotifierProvider<Shell>.value(value: _shell),
        ChangeNotifierProvider<Toasts>.value(value: _toasts),
        ChangeNotifierProvider<DayStore>.value(value: services.day),
        ChangeNotifierProvider<DaySync>.value(value: services.daySync),
        ChangeNotifierProvider<PalController>.value(value: services.pal),
      ],
      child: Consumer<AppearanceController>(
        builder: (context, appearance, _) {
          // The OS "remove animations" setting always forces motion Still.
          final reduceMotion =
              MediaQuery.maybeDisableAnimationsOf(context) ?? false;
          final style = appearance.style(reduceMotion: reduceMotion);
          // Until there is a session, Sign-in is the app (only the calming
          // steps open over it). The demo library talks to no server, so it
          // needs none.
          final signIn =
              context.select<AuthController, bool>((a) => a.needsSignIn) &&
              !context.select<SettingsController, bool>((s) => s.demoMode);
          return MaterialApp(
            // Another key is another navigator: signing out leaves no page of
            // the session behind.
            key: ValueKey(signIn),
            title: 'NeuroPal F',
            debugShowCheckedModeBanner: false,
            theme: buildMaterialTheme(style),
            // Another look is there at once: no cross-fade.
            themeAnimationDuration: Duration.zero,
            // Flutter says "accessible navigation" whenever something asks
            // what is on the screen, a password manager too. The app is only
            // laid out differently for a screen reader.
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(accessibleNavigation: _screenReader),
              child: child!,
            ),
            home: signIn ? const SignInScreen() : const AppShell(),
            routes: {
              Routes.reader: (_) => const ReaderScreen(),
              Routes.calm: (_) => const CalmScreen(),
            },
          );
        },
      ),
    );
  }
}
