// How a state looks: a shape, a colour and its word, never the colour alone.

import 'package:flutter/material.dart';

import '../day/day_models.dart';
import '../theme/np_style.dart';

/// The colour of a state in this skin (always next to its word and shape).
Color stateTint(NpStyle s, NervousState? state) => switch (state) {
  NervousState.green => s.secondary,
  NervousState.yellow => s.tertiary,
  NervousState.red => s.error,
  null => s.textFaint,
};

/// Okay = circle, a bit off = triangle, overwhelmed = square. Decorative:
/// the text next to it says the state.
class StateGlyph extends StatelessWidget {
  const StateGlyph({super.key, required this.shape, required this.color, this.size = 12});

  final StateShape shape;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: StateGlyphPainter(shape: shape, color: color),
    ),
  );
}

class StateGlyphPainter extends CustomPainter {
  const StateGlyphPainter({required this.shape, required this.color});

  final StateShape shape;
  final Color color;

  /// Draws the glyph in a [size]-wide square centred on [center].
  static void paintAt(Canvas canvas, Offset center, double size, StateShape shape, Color color) {
    final k = size / 12;
    final o = center - Offset(size / 2, size / 2);
    final paint = Paint()..color = color;
    switch (shape) {
      case StateShape.circle:
        canvas.drawCircle(center, 5 * k, paint);
      case StateShape.triangle:
        canvas.drawPath(
          Path()
            ..moveTo(o.dx + 6 * k, o.dy + 1 * k)
            ..lineTo(o.dx + 11.5 * k, o.dy + 11 * k)
            ..lineTo(o.dx + 0.5 * k, o.dy + 11 * k)
            ..close(),
          paint,
        );
      case StateShape.square:
        canvas.drawRect(Rect.fromLTWH(o.dx + k, o.dy + k, 10 * k, 10 * k), paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) =>
      paintAt(canvas, size.center(Offset.zero), size.shortestSide, shape, color);

  @override
  bool shouldRepaint(StateGlyphPainter old) => old.shape != shape || old.color != color;
}
