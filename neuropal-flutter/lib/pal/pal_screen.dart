// Pal: his face beside what he says, his five tools as words, and the chosen
// one under them. Everything but Talk works without a connection.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../day/day_models.dart';
import '../day/day_store.dart';
import '../home/check_in.dart';
import '../home/home_logic.dart';
import '../settings/settings_screen.dart';
import '../shell/app_shell.dart' show kRailFrom;
import '../shell/page.dart';
import '../shell/places.dart';
import '../theme/appearance_controller.dart';
import '../theme/np_style.dart';
import '../theme/pal.dart';
import '../widgets/announce.dart';
import '../widgets/every_minute.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import 'pal_avatar.dart';
import 'pal_breakdown.dart';
import 'pal_controller.dart';
import 'pal_dump.dart';
import 'pal_logic.dart';
import 'pal_sit.dart';
import 'pal_talk.dart';
import 'suggestion_panel.dart';

class PalScreen extends StatefulWidget {
  const PalScreen({super.key});

  @override
  State<PalScreen> createState() => _PalScreenState();
}

class _PalScreenState extends State<PalScreen> {
  late PalTool _tool = context.read<PalController>().sit == null
      ? PalTool.now
      : PalTool.sit;

  @override
  Widget build(BuildContext context) {
    // Opened for one tool (Home's suggestion, the focus line).
    _tool = context.watch<Shell>().takePalTool() ?? _tool;
    final pal = context.select<AppearanceController, PalSettings>(
      (a) => a.appearance.pal,
    );
    final width = MediaQuery.sizeOf(context).width;
    final edge = width < kRailFrom ? 20.0 : 32.0;
    return Column(
      children: [
        Expanded(
          child: EveryMinute(
            builder: (context) => NpPage(
              // Every tool begins at its top.
              key: ValueKey(_tool),
              title: pal.name,
              lead: NpPage.isShort(context)
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(right: 14),
                      child: PalAvatar(
                        pal: pal,
                        size: 72,
                        mood: moodFor(_state(context)),
                      ),
                    ),
              actions: [
                NpIconButton(
                  icon: Icons.edit_outlined,
                  semanticLabel: 'Change how ${pal.name} looks and talks',
                  onPressed: () => openSettings(context, SettingsTopic.pal),
                ),
              ],
              under: _says(context, pal),
              children: [
                const SizedBox(height: 12),
                NpTabs(
                  tabs: [for (final t in PalTool.values) t.title],
                  index: _tool.index,
                  onChanged: (i) => setState(() => _tool = PalTool.values[i]),
                ),
                const SizedBox(height: 20),
                switch (_tool) {
                  PalTool.now => const _Now(),
                  PalTool.breakdown => PalBreakdownPanel(
                    pal: pal,
                    onSit: () => setState(() => _tool = PalTool.sit),
                  ),
                  PalTool.dump => PalDumpPanel(pal: pal),
                  PalTool.sit => PalSitPanel(pal: pal),
                  PalTool.talk => PalTalkPanel(pal: pal),
                },
              ],
            ),
          ),
        ),
        if (_tool == PalTool.talk)
          LayoutBuilder(
            builder: (context, box) => Padding(
              padding: EdgeInsets.fromLTRB(
                math.max(edge, (box.maxWidth - 720) / 2),
                8,
                math.max(edge, (box.maxWidth - 720) / 2),
                12,
              ),
              child: PalTalkField(pal: pal),
            ),
          ),
      ],
    );
  }

  static NervousState? _state(BuildContext context) {
    final store = context.watch<DayStore>();
    return checkinToday(store.checkins, store.now())?.state;
  }

  /// What he says goes with what is open; overwhelmed, only that he is
  /// here.
  Widget _says(BuildContext context, PalSettings pal) {
    final s = NpStyle.of(context);
    final state = _state(context);
    final sitting = context.select<PalController, bool>((p) => p.sit != null);
    final says =
        state == NervousState.red || _tool == PalTool.now || sitting
        ? helloFor(pal, state)
        : palSay(pal, _tool.name);
    return Semantics(
      liveRegion: true,
      child: Text(says, style: s.bodyText.copyWith(color: s.textMuted)),
    );
  }
}

class _Now extends StatelessWidget {
  const _Now();

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final state = checkinToday(store.checkins, store.now())?.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state == null) ...[
          Text(
            'How are you right now? It helps to pick.',
            style: s.bodyStrong,
          ),
          const SizedBox(height: 12),
          StateWords(
            value: null,
            onPick: (v) {
              store.recordCheckin(v, v.middle);
              announce('Checked in: ${v.word}.');
            },
          ),
          const SizedBox(height: 24),
        ],
        const SuggestionPanel(),
        if (state == NervousState.red)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              'Nothing else is needed from you right now.',
              style: s.bodyText.copyWith(color: s.textMuted),
            ),
          ),
      ],
    );
  }
}
