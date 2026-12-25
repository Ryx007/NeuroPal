// The window: the place one is in, and around it the way to the others. A bar
// below on a phone, a rail with words from 700, a sidebar from 1100. Calm is
// always its last item. Under a page: the voice of an open document, and a
// line while the server can't be reached.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/settings_controller.dart';
import '../home/home_screen.dart';
import '../library/library_screen.dart';
import '../pal/pal_avatar.dart';
import '../pal/pal_controller.dart';
import '../pal/pal_logic.dart';
import '../pal/pal_screen.dart';
import '../settings/settings_screen.dart';
import '../theme/appearance_controller.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/hush.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_pressable.dart';
import 'now_playing_bar.dart';
import 'places.dart';
import 'toasts.dart';

const double kRailFrom = 700;
const double kSidebarFrom = 1100;

/// Below this height bars are slim and titles small: a phone lying down.
const double kShortWindow = 480;

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// A place is built when it is first seen, and kept.
  final Set<Place> _seen = {};

  /// Places with a page open above their first.
  final Set<Place> _deep = {};

  Widget _pages(
    Shell shell,
    Place place,
  ) => NotificationListener<NavigationNotification>(
    onNotification: (n) {
      if (n.canHandlePop != _deep.contains(place)) {
        setState(() => n.canHandlePop ? _deep.add(place) : _deep.remove(place));
      }
      return true; // the shell answers Back
    },
    // A page hides everything drawn before it from a screen reader, up to the
    // next container: without this one that is the rail beside it, too.
    child: Semantics(
      container: true,
      child: Navigator(
        key: shell.pages[place],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => switch (place) {
            Place.home => const HomeScreen(),
            Place.library => const LibraryScreen(),
            Place.pal => const PalScreen(),
            Place.settings => const SettingsScreen(),
          },
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final shell = context.watch<Shell>();
    final place = shell.place;
    _seen.add(place);
    final media = MediaQuery.of(context);
    final rail = media.size.width >= kRailFrom;
    final typing = media.viewInsets.bottom > 0;

    return PopScope(
      canPop: place == Place.home && !_deep.contains(place),
      onPopInvokedWithResult: (left, _) {
        if (!left) unawaited(shell.back());
      },
      child: Hush(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value:
              (s.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                  .copyWith(statusBarColor: Colors.transparent),
          child: Scaffold(
            backgroundColor: s.surface,
            body: Row(
              children: [
                if (rail) _Ways(shell: shell, beside: true),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeLeft: rail,
                    child: Column(
                      children: [
                        Expanded(
                          child: MediaQuery.removePadding(
                            context: context,
                            removeLeft: rail,
                            removeBottom: !typing,
                            child: Stack(
                              children: [
                                IndexedStack(
                                  index: place.index,
                                  sizing: StackFit.expand,
                                  children: [
                                    for (final p in Place.values)
                                      if (_seen.contains(p))
                                        TickerMode(
                                          enabled: p == place,
                                          child: ExcludeFocus(
                                            excluding: p != place,
                                            child: Hush(
                                              covered: p != place,
                                              child: _pages(shell, p),
                                            ),
                                          ),
                                        )
                                      else
                                        const SizedBox.shrink(),
                                  ],
                                ),
                                const _ToastSlot(),
                              ],
                            ),
                          ),
                        ),
                        const _OfflineLine(),
                        const NowPlayingBar(),
                        if (!rail && !typing)
                          _Ways(shell: shell, beside: false),
                        if (rail && !typing)
                          SizedBox(height: media.padding.bottom),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToastSlot extends StatelessWidget {
  const _ToastSlot();

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: ToastView(toasts: context.read<Toasts>()),
    ),
  );
}

/// Said once, and quietly there while it lasts: the app goes on working.
class _OfflineLine extends StatefulWidget {
  const _OfflineLine();

  @override
  State<_OfflineLine> createState() => _OfflineLineState();
}

class _OfflineLineState extends State<_OfflineLine> {
  Timer? _patience;
  bool _shown = false;

  @override
  void dispose() {
    _patience?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final backend = context.watch<Backend>();
    final demo = context.select<SettingsController, bool>((s) => s.demoMode);
    if (demo || backend.isOnline) {
      _patience?.cancel();
      _patience = null;
      _shown = false;
    } else if (backend.state == BackendState.offline) {
      _patience ??= Timer(const Duration(milliseconds: 2500), () {
        setState(() => _shown = true);
        announce(
          'Can’t reach your server. What you do here is kept on this phone.',
        );
      });
    }
    if (!_shown) return const SizedBox.shrink();
    final s = NpStyle.of(context);
    final checking = backend.state == BackendState.checking;
    return Container(
      padding: const EdgeInsets.only(left: 20, right: 8),
      decoration: BoxDecoration(
        color: s.surfaceContainer,
        border: Border(top: BorderSide(color: s.line)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 18, color: s.textMuted),
          const SizedBox(width: 10),
          Expanded(child: Text('Can’t reach your server', style: s.second)),
          NpButton(
            label: checking ? 'Trying…' : 'Try again',
            kind: NpButtonKind.plain,
            onPressed: checking ? null : backend.retry,
          ),
        ],
      ),
    );
  }
}

/// Home, Library, Pal, Settings, and Calm.
class _Ways extends StatelessWidget {
  const _Ways({required this.shell, required this.beside});
  final Shell shell;

  /// At the left side of the window, not below.
  final bool beside;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final short = size.height < kShortWindow;
    final wide = beside && size.width >= kSidebarFrom;
    final pal = context.watch<PalController>();
    final look = context.watch<AppearanceController>().appearance.pal;

    _Way way(
      Place place,
      String word,
      Widget Function(Color ink) picture, [
      String? spoken,
    ]) => _Way(
      word: word,
      spoken: spoken ?? word,
      picture: picture,
      on: shell.place == place,
      wide: wide,
      beside: beside,
      short: short,
      onTap: () => shell.go(place),
    );
    Widget Function(Color) icon(IconData i) =>
        (ink) => Icon(i, size: 24, color: ink);

    return ValueListenableBuilder(
      valueListenable: pal.clock,
      builder: (context, _, _) {
        final sit = pal.sit;
        // While Pal sits with the person, his item says how long.
        final left = sit == null || sit.ended
            ? null
            : minutesLeft(sit.endsAt, pal.nowMs());
        final ways = [
          way(Place.home, 'Home', icon(Icons.home_rounded)),
          way(Place.library, 'Library', icon(Icons.menu_book_rounded)),
          way(
            Place.pal,
            left == null ? look.name : '$left min',
            (_) => PalAvatar(pal: look, size: 30),
            left == null
                ? look.name
                : '${look.name}, sitting with you, $left minutes left',
          ),
          way(Place.settings, 'Settings', icon(Icons.tune_rounded)),
        ];
        final calm = _Way(
          word: 'Calm',
          spoken: 'Calm: open the calming steps',
          picture: (_) => Icon(Icons.spa_rounded, size: 24, color: s.calm),
          ink: s.calm,
          wide: wide,
          beside: beside,
          short: short,
          onTap: () => openCalm(context),
        );
        final ground = BoxDecoration(
          color: beside ? s.surface : s.surfaceLow,
          border: beside
              ? Border(right: BorderSide(color: s.line))
              : Border(top: BorderSide(color: s.line)),
        );
        if (!beside) {
          return Container(
            decoration: ground,
            padding: EdgeInsets.fromLTRB(
              pad.left + 4,
              0,
              pad.right + 4,
              pad.bottom,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final w in [...ways, calm]) Expanded(child: w),
              ],
            ),
          );
        }
        final gap = short ? 0.0 : 4.0;
        return Container(
          width: (wide ? 224 : 80) + pad.left,
          decoration: ground,
          padding: EdgeInsets.fromLTRB(
            pad.left + (wide ? 12 : 0),
            pad.top + (short ? 2 : 16),
            wide ? 12 : 0,
            pad.bottom + (short ? 2 : 16),
          ),
          // At a large text size on a phone lying down they scroll; Calm
          // stays where it is.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
                          child: Text('NeuroPal', style: s.sectionTitle),
                        ),
                      for (final w in ways)
                        Padding(
                          padding: EdgeInsets.only(bottom: gap),
                          child: w,
                        ),
                    ],
                  ),
                ),
              ),
              calm,
            ],
          ),
        );
      },
    );
  }
}

class _Way extends StatelessWidget {
  const _Way({
    required this.word,
    required this.spoken,
    required this.picture,
    required this.wide,
    required this.beside,
    required this.short,
    required this.onTap,
    this.on = false,
    this.ink,
  });

  final String word;
  final String spoken;
  final Widget Function(Color ink) picture;
  final bool on;
  final bool wide;
  final bool beside;
  final bool short;
  final Color? ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    // The word stands beside the picture in the sidebar, and in the bar of a
    // phone lying down.
    final line = wide || (!beside && short);
    final radius = s.radiusChip.clamp(0.0, 24.0);
    final color = ink ?? (on ? s.selectedInk : s.text);
    final pill = BoxDecoration(
      color: on ? s.selected : null,
      borderRadius: BorderRadius.circular(line ? radius : radius.clamp(0, 16)),
    );
    final image = Container(
      constraints: BoxConstraints(minWidth: line ? 28 : 56, minHeight: 32),
      alignment: Alignment.center,
      decoration: line ? null : pill,
      child: picture(ink ?? (on ? s.selectedInk : s.textMuted)),
    );
    final text = Text(
      word,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      // The words grow with the text size as far as five of them fit side
      // by side.
      textScaler: MediaQuery.textScalerOf(context)
          .clamp(maxScaleFactor: beside ? 1.4 : 1.2),
      style: s.fonts.body(
        wide ? 16 : 13,
        color,
        weight: on ? FontWeight.w700 : FontWeight.w600,
        height: 1.3,
      ),
    );
    return NpPressable(
      onTap: onTap,
      selected: ink == null ? on : null,
      semanticLabel: spoken,
      stretch: true,
      focusRadius: radius,
      builder: (context, pressed, focused) => Container(
        padding: wide
            ? const EdgeInsets.symmetric(horizontal: 14, vertical: 8)
            : EdgeInsets.symmetric(vertical: short ? 2 : 6),
        decoration: line ? pill : null,
        child: line
            ? Row(
                mainAxisAlignment: wide
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  image,
                  SizedBox(width: wide ? 12 : 6),
                  Flexible(child: text),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(child: SizedBox(width: 56, height: 32, child: image)),
                  const SizedBox(height: 2),
                  text,
                ],
              ),
      ),
    );
  }
}
