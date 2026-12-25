// "How are you feeling right now?" as a real slider (a port of the Expo
// app's StateSlider and the web app's CheckInSlider). One 0–100 track in
// three equal regions — Okay / Bit off / Overwhelmed; the region the knob
// rests in becomes the state, and the exact level is kept too.
//
//   touch          drag the knob, or tap anywhere on the track: saves on
//                  release
//   keyboard       arrows ±5, Page Up/Down ±10, Home/End
//   screen reader  swipe up/down ±5
// Keys and screen-reader steps move the knob at once and save a second
// after the last step (or when focus leaves, or when the slider goes away),
// so you can pass through Overwhelmed on the way to 70 without a check-in
// for every step. A screen reader's double tap says where it is and saves
// nothing (otherwise Android taps the track's centre: "Bit off · 50").
//
// Nothing here opens a page by itself (WCAG 3.2.2): Home offers the
// calming steps while the state is Overwhelmed.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../day/day_models.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import 'state_glyph.dart';

// ---- the scale (the Expo app's stateScale.js) -----------------------------------

/// Region edges at 33.5 and 66.5, so the 0–100 number always agrees with
/// the region: 0–33 okay, 34–66 a bit off, 67–100 overwhelmed.
const List<double> kRegionEdges = [0.335, 0.665];
const int kLevelStep = 5;
const Duration kStepSave = Duration(seconds: 1);

double clamp01(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);

/// 0–1 → the 0–100 number people see and hear.
int toValue(double pos) => (clamp01(pos) * 100).round();

int regionOf(double pos) =>
    pos < kRegionEdges[0] ? 0 : (pos < kRegionEdges[1] ? 1 : 2);

NervousState stateForLevel(double pos) =>
    NervousState.values[regionOf(clamp01(pos))];

/// Where the knob rests for a stored check-in: the exact level when it
/// agrees with the state, else the region's middle; null before any.
double? levelFor(NervousState? state, double? level) {
  if (state == null) return null;
  if (level != null && level.isFinite && regionOf(clamp01(level)) == state.index) {
    return clamp01(level);
  }
  return state.middle;
}

/// "Okay, 17" (what a screen reader hears for a position).
String spokenValue(double? pos) {
  if (pos == null) return 'Not checked in yet';
  return '${stateForLevel(pos).word}, ${toValue(pos)}';
}

typedef CheckInCommit =
    void Function(NervousState state, double level, {required bool viaSteps});

const double _knob = 30;
const double _inset = _knob / 2;
const double _track = 48;

class CheckInSlider extends StatefulWidget {
  const CheckInSlider({
    super.key,
    required this.state,
    required this.level,
    required this.onCommit,
    this.label = 'How are you feeling, 0 to 100',
  });

  final NervousState? state;
  final double? level;

  /// A saved check-in. `viaSteps`: made with keys or a screen reader.
  final CheckInCommit onCommit;

  final String label;

  @override
  State<CheckInSlider> createState() => _CheckInSliderState();
}

class _Stepped {
  const _Stepped(this.value, this.from);

  /// 0–100, not saved yet.
  final int value;

  /// The saved level the steps started from: a check-in made elsewhere
  /// meanwhile (a state button) wins over them.
  final double? from;
}

class _CheckInSliderState extends State<CheckInSlider> {
  final FocusNode _focus = FocusNode(debugLabel: 'check-in slider');
  double? _drag;
  _Stepped? _stepped;
  Timer? _stepTimer;
  bool _ring = false;

  double? get _committed => levelFor(widget.state, widget.level);

  int? get _stepValue {
    final p = _stepped;
    return p != null && p.from == _committed ? p.value : null;
  }

  double? get _pos {
    final step = _stepValue;
    return _drag ?? (step != null ? step / 100 : _committed);
  }

  @override
  void dispose() {
    // Steps still waiting are saved, not lost — after this frame, since the
    // store must not tell other widgets to rebuild while the tree is being
    // taken down.
    final pending = _takePending();
    if (pending != null) scheduleMicrotask(pending);
    _stepTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  /// Clears the steps not saved yet and returns the save they amount to
  /// (null when there is nothing to save).
  VoidCallback? _takePending() {
    final p = _stepped;
    if (p == null) return null;
    _stepTimer?.cancel();
    _stepTimer = null;
    _stepped = null;
    final committed = _committed;
    // Something else checked in meanwhile, or stepped away and back.
    if (p.from != committed) return null;
    if (committed != null && toValue(committed) == p.value) return null;
    final commit = widget.onCommit;
    return () => commit(
      stateForLevel(p.value / 100),
      p.value / 100,
      viaSteps: true,
    );
  }

  void _flush() {
    final save = _takePending();
    if (mounted) setState(() {});
    save?.call();
  }

  void _stepTo(int raw) {
    final v = raw.clamp(0, 100);
    final from = _stepped?.from ?? _committed;
    _stepTimer?.cancel();
    _stepTimer = Timer(kStepSave, _flush);
    setState(() => _stepped = _Stepped(v, from));
  }

  int get _current => _stepValue ?? (_committed == null ? 50 : toValue(_committed!));

  void _dropSteps() {
    _stepTimer?.cancel();
    _stepTimer = null;
    _stepped = null;
  }

  double _posAt(double dx, double width) {
    final span = width - _knob;
    return span > 0 ? clamp01((dx - _inset) / span) : 0.5;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    int? next;
    if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowUp) {
      next = _current + kLevelStep;
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown) {
      next = _current - kLevelStep;
    } else if (key == LogicalKeyboardKey.pageUp) {
      next = _current + 10;
    } else if (key == LogicalKeyboardKey.pageDown) {
      next = _current - 10;
    } else if (key == LogicalKeyboardKey.home) {
      next = 0;
    } else if (key == LogicalKeyboardKey.end) {
      next = 100;
    }
    if (next == null) return KeyEventResult.ignored;
    _stepTo(next);
    return KeyEventResult.handled;
  }

  void _announceWhere() =>
      announce('${spokenValue(_pos)}. Swipe up or down to change it.');

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final pos = _pos;
    final current = _current;
    final region = pos == null ? null : regionOf(pos);
    final state = region == null ? null : NervousState.values[region];
    final tint = stateTint(s, state);
    final dragging = _drag != null;

    final slider = LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final textScaler = MediaQuery.textScalerOf(context);
        final bubble = textScaler.scale(14) * 1.3 + 12;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (d) {
            final p = _posAt(d.localPosition.dx, width);
            setState(() {
              _dropSteps(); // a drag replaces any steps not saved yet
              _drag = p;
            });
          },
          onHorizontalDragUpdate: (d) {
            final p = _posAt(d.localPosition.dx, width);
            setState(() => _drag = p);
          },
          onHorizontalDragEnd: (_) {
            final p = _drag;
            setState(() => _drag = null);
            if (p != null) {
              final snapped = toValue(p) / 100;
              widget.onCommit(stateForLevel(snapped), snapped, viaSteps: false);
            }
          },
          onHorizontalDragCancel: () {
            setState(() => _drag = null); // back to what is saved
          },
          onTapUp: (d) {
            _dropSteps();
            final p = toValue(_posAt(d.localPosition.dx, width)) / 100;
            setState(() {});
            widget.onCommit(stateForLevel(p), p, viaSteps: false);
          },
          child: SizedBox(
            height: _track,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _TrackPainter(style: s, pos: pos, ring: _ring),
                  ),
                ),
                // What it stands at, while it moves.
                if (state != null && (dragging || _stepValue != null))
                  Positioned(
                    left: 0,
                    right: 0,
                    top: -bubble,
                    height: bubble,
                    child: CustomSingleChildLayout(
                      delegate: _BubbleLayout(pos ?? 0.5),
                      child: _Bubble(
                        text: '${state.word}, ${toValue(pos!)}',
                        state: state,
                        tint: tint,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );

    final focusable = Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      onFocusChange: (focused) {
        setState(
          () => _ring =
              focused &&
              FocusManager.instance.highlightMode == FocusHighlightMode.traditional,
        );
        if (!focused) _flush();
      },
      child: slider,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          slider: true,
          focusable: true,
          label: widget.label,
          value: spokenValue(pos),
          increasedValue: spokenValue(math.min(100, current + kLevelStep) / 100),
          decreasedValue: spokenValue(math.max(0, current - kLevelStep) / 100),
          hint: 'Saves a second after your last change.',
          onIncrease: () => _stepTo(current + kLevelStep),
          onDecrease: () => _stepTo(current - kLevelStep),
          onTap: _announceWhere,
          child: ExcludeSemantics(child: focusable),
        ),
      ],
    );
  }
}

/// Centres the value bubble over the knob, kept inside the slider.
class _BubbleLayout extends SingleChildLayoutDelegate {
  const _BubbleLayout(this.pos);

  final double pos;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final cx = _inset + pos * math.max(0.0, size.width - _knob);
    final x = (cx - childSize.width / 2)
        .clamp(0.0, math.max(0.0, size.width - childSize.width))
        .toDouble();
    return Offset(x, 0);
  }

  @override
  bool shouldRelayout(_BubbleLayout old) => old.pos != pos;
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.state, required this.tint});

  final String text;
  final NervousState state;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: s.panelSolid,
        borderRadius: BorderRadius.circular(s.radiusMedium.clamp(2, 12)),
        border: Border.all(color: tint, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StateGlyph(shape: state.shape, color: tint),
          const SizedBox(width: 8),
          Text(
            text,
            maxLines: 1,
            style: s.fonts.body(14, s.text, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Three stretches, the one the knob is on bright, and the knob with the
/// state's shape in it.
class _TrackPainter extends CustomPainter {
  _TrackPainter({required this.style, required this.pos, required this.ring});

  final NpStyle style;
  final double? pos;
  final bool ring;

  @override
  void paint(Canvas canvas, Size size) {
    final s = style;
    final span = math.max(0.0, size.width - _knob);
    final y = size.height / 2;
    final active = pos == null ? -1 : regionOf(pos!);
    const edges = [0.0, 0.335, 0.665, 1.0];

    if (ring) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).inflate(4),
          const Radius.circular(12),
        ),
        Paint()
          ..color = s.accentText
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
    for (var i = 0; i < 3; i++) {
      final x0 = _inset + edges[i] * span + (i > 0 ? 2 : 0);
      final x1 = _inset + edges[i + 1] * span - (i < 2 ? 2 : 0);
      if (x1 <= x0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x0, y - 3, x1, y + 3),
          Radius.circular(s.isSignal ? 1 : 3),
        ),
        Paint()
          ..color = stateTint(
            s,
            NervousState.values[i],
          ).withValues(alpha: active == i ? 1 : 0.6),
      );
    }

    // Resting in the middle with a dot before any check-in.
    final state = pos == null ? null : NervousState.values[active];
    final tint = state == null ? s.control : stateTint(s, state);
    final center = Offset(_inset + (pos ?? 0.5) * span, y);
    canvas
      ..drawCircle(center, _knob / 2, Paint()..color = s.panelSolid)
      ..drawCircle(
        center,
        _knob / 2 - 1.25,
        Paint()
          ..color = tint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    if (state == null) {
      canvas.drawCircle(center, 3, Paint()..color = s.textMuted);
    } else {
      StateGlyphPainter.paintAt(canvas, center, 12, state.shape, tint);
    }
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.pos != pos || old.style != style || old.ring != ring;
}
