// "How are you right now?" One control: the slider, with its three words
// below it. Once answered it folds to one line, until it is changed or the
// next day begins.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../day/day_models.dart';
import '../day/day_store.dart';
import '../shell/places.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import 'check_in_slider.dart';
import 'home_logic.dart';
import 'state_glyph.dart';

/// The three words, each with its shape: one tap checks in.
class StateWords extends StatelessWidget {
  const StateWords({super.key, required this.value, required this.onPick});
  final NervousState? value;
  final ValueChanged<NervousState> onPick;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final state in NervousState.values)
        NpChip(
          label: state.word,
          selected: state == value,
          leading: StateGlyph(
            shape: state.shape,
            color: stateTint(NpStyle.of(context), state),
          ),
          onTap: () => onPick(state),
        ),
    ],
  );
}

class CheckIn extends StatefulWidget {
  const CheckIn({super.key, required this.size, required this.now});

  /// "S": only the words.
  final String size;
  final DateTime now;

  @override
  State<CheckIn> createState() => _CheckInState();
}

class _CheckInState extends State<CheckIn> {
  bool _open = false;

  /// A tap or a drag into Overwhelmed opens the steps at once. Keys and a
  /// screen reader only pass through on the way, so for them the button says
  /// it (WCAG 3.2.2).
  void _commit(NervousState state, double? level, {bool viaSteps = false}) {
    final store = context.read<DayStore>();
    final was = checkinToday(store.checkins, widget.now)?.state;
    store.recordCheckin(state, level ?? state.middle);
    announce('Checked in: ${state.word}.');
    if (viaSteps) return;
    setState(() => _open = false);
    if (state == NervousState.red && was != NervousState.red) openCalm(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final today = checkinToday(store.checkins, widget.now);
    final state = today?.state;
    final calm = state == NervousState.red
        ? Padding(
            padding: const EdgeInsets.only(top: 12),
            child: NpButton(
              label: 'Open the calming steps',
              icon: Icons.spa_rounded,
              calm: true,
              onPressed: () => openCalm(context),
            ),
          )
        : null;

    if (state != null && !_open) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StateGlyph(shape: state.shape, color: stateTint(s, state), size: 16),
              const SizedBox(width: 10),
              Text(
                '${state.word} since ${clockAt(today!.since, signal: s.isSignal)}',
                style: s.bodyText,
              ),
              const SizedBox(width: 8),
              NpButton(
                label: 'Change',
                kind: NpButtonKind.plain,
                semanticLabel: 'Change how you are',
                onPressed: () => setState(() => _open = true),
              ),
            ],
          ),
          ?calm,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('How are you right now?', style: s.sectionTitle),
        ),
        if (widget.size != 'S')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: CheckInSlider(
              state: state,
              level: state == null ? null : store.level,
              label: 'How are you, 0 to 100',
              onCommit: _commit,
            ),
          ),
        const SizedBox(height: 8),
        StateWords(value: state, onPick: (v) => _commit(v, null)),
        ?calm,
      ],
    );
  }
}
