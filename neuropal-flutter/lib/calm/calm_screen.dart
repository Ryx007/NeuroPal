// The calming steps (DBT's TIPP): the body first, one step at a time in large
// type. They need no connection and no sign-in, scroll at any text size, and
// `calm` is the only colour. Talk to someone is always at the top.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../platform/phone.dart';
import '../shell/page.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import 'help_lines.dart';

const _unsafe =
    'Skip this one if you have a heart condition or it doesn’t feel safe. '
    'Breathing always works.';

typedef CalmStep = ({
  String title,
  String time,
  String body,
  String? note,
  bool breathe,
});

const List<CalmStep> kCalmSteps = [
  (
    title: 'Temperature',
    time: 'About 1 minute',
    body:
        'Splash cold water on your face, or hold something cold to your eyes '
        'and cheeks. The cold slows your heart rate down.',
    note: _unsafe,
    breathe: false,
  ),
  (
    title: 'Intense movement',
    time: 'About 2 minutes',
    body:
        'Move hard for a short burst: jumping jacks, running on the spot, fast '
        'stairs. It uses up the extra energy in your body.',
    note: _unsafe,
    breathe: false,
  ),
  (
    title: 'Paced breathing',
    time: 'About 4 minutes',
    body:
        'Breathe in for 4, hold for 2, breathe out for 6. A longer out-breath '
        'tells your body it is safe.',
    note: null,
    breathe: true,
  ),
  (
    title: 'Paired relaxation',
    time: 'About 3 minutes',
    body:
        'Tense one group of muscles as hard as you can for 5 seconds, then let '
        'go completely. Notice the tension leaving.',
    note: null,
    breathe: false,
  ),
];

class CalmScreen extends StatefulWidget {
  const CalmScreen({super.key});

  @override
  State<CalmScreen> createState() => _CalmScreenState();
}

class _CalmScreenState extends State<CalmScreen> {
  final _scroll = ScrollController();
  int _step = 0;
  bool _people = false;

  @override
  void initState() {
    super.initState();
    // The steps take minutes without a touch, or with wet hands.
    unawaited(const Phone().keepAwake(true));
  }

  @override
  void dispose() {
    unawaited(const Phone().keepAwake(false));
    _scroll.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  void _show({int? step, bool people = false}) {
    setState(() {
      _step = step ?? _step;
      _people = people;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (step == null) return;
    // The focus stays on the button; the new step is read out.
    final s = kCalmSteps[step];
    announce(
      'Step ${step + 1} of ${kCalmSteps.length}. ${s.title}. ${s.body}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final short = NpPage.isShort(context);
    final pad = MediaQuery.paddingOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final edge = width < 700 ? 20.0 : 32.0;
    final sides = EdgeInsets.symmetric(
      horizontal: math.max(
        math.max(edge, (width - 600) / 2),
        math.max(pad.left, pad.right),
      ),
    );
    final step = kCalmSteps[_step];
    final last = _step == kCalmSteps.length - 1;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (s.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: s.surface,
        body: Column(
          children: [
            Padding(
              padding: sides.copyWith(top: pad.top + (short ? 4 : 8)),
              child: Row(
                children: [
                  Transform.translate(
                    offset: const Offset(-12, 0),
                    child: NpIconButton(
                      icon: Icons.close_rounded,
                      semanticLabel: 'Close the calming steps',
                      onPressed: _close,
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: NpButton(
                        label: _people ? 'The steps' : 'Talk to someone',
                        icon: _people ? Icons.spa_rounded : Icons.call_rounded,
                        kind: NpButtonKind.ghost,
                        calm: true,
                        onPressed: () => _show(people: !_people),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  controller: _scroll,
                  padding: sides.copyWith(
                    top: short ? 8 : 24,
                    bottom: _people ? pad.bottom + 24 : (short ? 8 : 24),
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: short || _people
                          ? 0
                          : math.max(0, box.maxHeight - 48),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _people ? _talk(s) : _words(s, step),
                    ),
                  ),
                ),
              ),
            ),
            if (!_people)
              Padding(
                padding: sides.copyWith(
                  top: 8,
                  bottom: pad.bottom + (short ? 4 : 12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Dots(step: _step, short: short),
                    Row(
                      children: [
                        Expanded(
                          child: NpButton(
                            label: 'Back',
                            kind: NpButtonKind.ghost,
                            calm: true,
                            expand: true,
                            semanticLabel: 'Back to the step before',
                            onPressed: _step == 0
                                ? null
                                : () => _show(step: _step - 1),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: NpButton(
                            label: last ? 'I’m OK for now' : 'Next',
                            calm: true,
                            expand: true,
                            onPressed: last
                                ? _close
                                : () => _show(step: _step + 1),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _talk(NpStyle s) => [
    Semantics(
      header: true,
      child: Text('Talk to someone', style: s.pageTitle),
    ),
    const SizedBox(height: 16),
    const HelpLines(),
  ];

  List<Widget> _words(NpStyle s, CalmStep step) => [
    Text(step.time, style: s.second),
    const SizedBox(height: 4),
    Semantics(header: true, child: Text(step.title, style: s.pageTitle)),
    const SizedBox(height: 16),
    Text(step.body, style: s.fonts.body(22, s.text, height: 32 / 22)),
    if (step.breathe) const _Breathing(),
    if (step.note != null)
      Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Text(
          step.note!,
          style: s.bodyText.copyWith(color: s.textMuted),
        ),
      ),
  ];
}

class _Dots extends StatelessWidget {
  const _Dots({required this.step, required this.short});
  final int step;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Semantics(
      container: true,
      label: 'Step ${step + 1} of ${kCalmSteps.length}',
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: short ? 4 : 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < kCalmSteps.length; i++)
              Container(
                width: i == step ? 28 : 10,
                height: 10,
                margin: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  color: i <= step ? s.calm : null,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: s.calm, width: 1.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// In for 4, hold for 2, out for 6; only when asked. The circle grows and
/// shrinks with the breath; where nothing may move, the words and the count
/// do it alone.
class _Breathing extends StatefulWidget {
  const _Breathing();

  @override
  State<_Breathing> createState() => _BreathingState();
}

class _BreathingState extends State<_Breathing> {
  static const _phases = [
    (word: 'Breathe in', seconds: 4, size: 1.0),
    (word: 'Hold', seconds: 2, size: 1.0),
    (word: 'Breathe out', seconds: 6, size: 0.55),
  ];
  Timer? _timer;
  int _second = 0;

  /// Where the breath is at second [_second], and its count.
  (({String word, int seconds, double size}), int) get _now {
    var t = _second % 12;
    for (final p in _phases) {
      if (t < p.seconds) return (p, t + 1);
      t -= p.seconds;
    }
    return (_phases.first, 1);
  }

  void _toggle() => setState(() {
    if (_timer != null) {
      _timer!.cancel();
      _timer = null;
      return;
    }
    _second = 0;
    announce(_now.$1.word);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _second += 1);
      final (phase, count) = _now;
      if (count == 1) announce(phase.word);
    });
  });

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final (phase, count) = _now;
    final running = _timer != null;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (running)
            ExcludeSemantics(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 180,
                    minWidth: 180,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (!s.still)
                        Positioned.fill(
                          child: AnimatedScale(
                            scale: phase.size,
                            duration: Duration(seconds: phase.seconds),
                            curve: Curves.easeInOut,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: s.calm.withValues(alpha: 0.14),
                                border: Border.all(color: s.calm, width: 2),
                              ),
                            ),
                          ),
                        ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(phase.word, style: s.sectionTitle),
                          Text(
                            '$count',
                            style: s.fonts.title(34, 42, s.calm),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 16),
          NpButton(
            label: running ? 'Stop' : 'Breathe with me',
            icon: running ? Icons.stop_rounded : Icons.play_arrow_rounded,
            kind: NpButtonKind.ghost,
            calm: true,
            onPressed: _toggle,
          ),
        ],
      ),
    );
  }
}
