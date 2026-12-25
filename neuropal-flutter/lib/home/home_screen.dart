// Home: the day at a glance, in the order and the sizes the person chose.
// Overwhelmed, the page goes quiet: the way to the calming steps, what comes
// next, and the rest only when it is asked for.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../day/day_models.dart';
import '../day/day_rules.dart' show dateWords;
import '../day/day_store.dart';
import '../library/library_controller.dart';
import '../shell/app_shell.dart' show kRailFrom, kSidebarFrom;
import '../shell/page.dart';
import '../theme/appearance_controller.dart';
import '../theme/home_layout.dart';
import '../theme/np_style.dart';
import '../widgets/every_minute.dart';
import '../widgets/np_buttons.dart';
import 'check_in.dart';
import 'field_strip.dart';
import 'home_logic.dart';
import 'home_sections.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _all = false;
  late final AppLifecycleListener _life;

  /// What was read on another device: asked for at the start and when the app
  /// comes back, so that "Continue reading" is about the right document.
  void _lookAtLibrary() {
    if (mounted) unawaited(context.read<LibraryController>().refresh(quiet: true));
  }

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _lookAtLibrary);
    WidgetsBinding.instance.addPostFrameCallback((_) => _lookAtLibrary());
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EveryMinute(builder: _page);

  Widget _page(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final appearance = context.watch<AppearanceController>().appearance;
    final resume = resumeDocument(context.watch<LibraryController>().documents);
    final name = context.select<AuthController, String?>((a) => a.user?.name);
    final now = store.now();
    final state = checkinToday(store.checkins, now)?.state;
    final quiet = state == NervousState.red && !_all;

    Widget? section(HomeTile t) => switch (t.id) {
      'state' => CheckIn(size: t.size, now: now),
      'anchor' => NextAnchor(size: t.size, now: now, quiet: quiet),
      'reading' when resume != null => ReadingOn(size: t.size, doc: resume),
      'mvd' => MinimumDay(size: t.size),
      'focus' => const SitLine(),
      'pal' => PalLine(size: t.size, state: state),
      // One from a newer app.
      _ => null,
    };
    final sections = [
      for (final t in effectiveTiles(
        homeForSkin(appearance.home, appearance.skin),
        now,
      ))
        if (!quiet || t.id == 'state' || t.id == 'anchor')
          if (section(t) case final w?)
            (size: t.size, widget: KeyedSubtree(key: ValueKey(t.id), child: w)),
    ];
    Widget column(Iterable<Widget> list) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, w) in list.indexed) ...[
          if (i > 0) const SizedBox(height: 32),
          w,
        ],
      ],
    );

    final width = MediaQuery.sizeOf(context).width;
    final Widget body;
    if (width < kRailFrom || quiet) {
      body = column(sections.map((x) => x.widget));
    } else {
      // The large ones at the left; without any, one here and one there.
      final large = sections.any((x) => x.size == 'L');
      Iterable<Widget> side(bool left) => sections.indexed
          .where((x) => (large ? x.$2.size == 'L' : x.$1.isEven) == left)
          .map((x) => x.$2.widget);
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 11, child: column(side(true))),
          SizedBox(width: width < kSidebarFrom ? 40 : 64),
          Expanded(flex: 9, child: column(side(false))),
        ],
      );
    }
    return NpPage(
      title: greeting(now, name),
      header: FieldStrip(field: appearance.signal.field),
      width: width < kSidebarFrom ? 960 : 1200,
      onRefresh: context.read<LibraryController>().refresh,
      under: Text(
        dateWords(now),
        style: s.bodyText.copyWith(color: s.textMuted),
      ),
      children: [
        SizedBox(height: NpPage.isShort(context) ? 16 : 28),
        body,
        if (quiet)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Align(
              alignment: Alignment.centerLeft,
              child: NpButton(
                label: 'Show the rest of the page',
                kind: NpButtonKind.plain,
                onPressed: () => setState(() => _all = true),
              ),
            ),
          ),
      ],
    );
  }
}
