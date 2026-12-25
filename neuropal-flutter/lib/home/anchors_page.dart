// Every anchor of the day, by time: tick it off, or change it.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../day/day_rules.dart';
import '../day/day_store.dart';
import '../shell/page.dart';
import '../theme/np_style.dart';
import '../widgets/every_minute.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_tick.dart';
import 'anchor_editor.dart';
import 'home_logic.dart';

class AnchorsPage extends StatelessWidget {
  const AnchorsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final anchors = store.anchors;
    return EveryMinute(
      builder: (context) => NpPage(
        title: 'Anchors',
        children: [
          Text(
            'Times that hold the day together: meds, lunch, a walk.',
            style: s.bodyText.copyWith(color: s.textMuted),
          ),
          const SizedBox(height: 16),
          for (final a in anchors)
            NpTickRow(
              key: ValueKey(a.id),
              title: a.title,
              subtitle: store.isAnchorDone(a)
                  ? anchorClock(a, signal: s.isSignal)
                  : '${anchorClock(a, signal: s.isSignal)}, '
                        '${whenAnchor(minutesUntil(a, store.now()))}',
              ticked: store.isAnchorDone(a),
              onTap: () => store.setAnchorDone(a.id, !store.isAnchorDone(a)),
              trailing: NpIconButton(
                icon: Icons.edit_outlined,
                semanticLabel: 'Edit ${a.title}',
                onPressed: () => showAnchorEditor(context, a),
              ),
            ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: NpButton(
              label: 'Add an anchor',
              icon: Icons.add_rounded,
              kind: anchors.isEmpty ? NpButtonKind.primary : NpButtonKind.ghost,
              onPressed: () => showAnchorEditor(context),
            ),
          ),
        ],
      ),
    );
  }
}
