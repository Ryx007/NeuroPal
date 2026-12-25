// "Brain dump": a line in, out of the head. It can go on to today's minimum
// day (one longer than a task's title gives the day a copy cut at a word and
// stays here whole, so nothing is lost), or stay. The lines are part of the
// day: with day sync on they reach the other devices through the server,
// never an AI.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../day/day_models.dart';
import '../day/day_store.dart';
import '../home/home_logic.dart' show shorten;
import '../library/document_facts.dart' show counted;
import '../shell/toasts.dart';
import '../theme/np_style.dart';
import '../theme/pal.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_tick.dart';

/// The newest lines shown at once (the rest stay saved).
const int _shown = 100;

class PalDumpPanel extends StatelessWidget {
  const PalDumpPanel({super.key, required this.pal});
  final PalSettings pal;

  void _toDay(BuildContext context, DumpItem d) {
    final store = context.read<DayStore>();
    final title = shortTitle(d.text, kTitleMax);
    final whole = title == cleanText(d.text, kDumpTextMax);
    final there = store.tasks.any((t) => t.title == title);
    if (!there && !store.addTask(title)) return;
    if (whole) store.removeDump(d.id);
    context.read<Toasts>().show(
      [
        there
            ? 'It was on your minimum day already.'
            : 'On your minimum day.',
        if (!whole) 'The whole line stays here, too.',
      ].join(' '),
    );
  }

  void _remove(BuildContext context, DumpItem d) {
    final store = context.read<DayStore>();
    if (store.removeDump(d.id) == null) return;
    context.read<Toasts>().show(
      'Deleted.',
      undo: () => store.addDump(d.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final items = store.dump;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NpQuickField(
          label: 'A thought, a worry, a to-do',
          action: 'Keep it',
          icon: Icons.add_rounded,
          max: kDumpTextMax,
          lines: 4,
          onSubmit: store.addDump,
        ),
        const SizedBox(height: 16),
        if (items.isEmpty)
          Text(
            palSay(pal, 'dumpEmpty'),
            style: s.bodyText.copyWith(color: s.textMuted),
          ),
        for (final d in items.take(_shown))
          Container(
            key: ValueKey(d.id),
            padding: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: s.line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(d.text, style: s.bodyText),
                Row(
                  children: [
                    Flexible(
                      child: Transform.translate(
                        offset: const Offset(-8, 0),
                        child: NpButton(
                          label: 'Minimum day',
                          kind: NpButtonKind.plain,
                          semanticLabel:
                              'Minimum day: put “${shorten(d.text, 60)}” on it',
                          onPressed: () => _toDay(context, d),
                        ),
                      ),
                    ),
                    NpIconButton(
                      icon: Icons.delete_outline_rounded,
                      semanticLabel: 'Delete “${shorten(d.text, 60)}”',
                      onPressed: () => _remove(context, d),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (items.length > _shown)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'And ${counted(items.length - _shown, 'older line')}.',
              style: s.second,
            ),
          ),
      ],
    );
  }
}
