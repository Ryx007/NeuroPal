// Signal's field (Chladni figures, two-slit fringes) or its grid, in a strip
// of its own at the top of Home, never behind words. A still picture: it
// moves for nobody and costs no battery. Classic has none.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

import '../shell/page.dart';
import '../theme/np_style.dart';

class FieldStrip extends StatelessWidget {
  const FieldStrip({super.key, required this.field});

  /// "Chladni" | "Interference" | "Grid" | "None".
  final String field;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    if (!s.isSignal || field == 'None') return const SizedBox.shrink();
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(s.radiusMedium),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(
                double.infinity,
                NpPage.isShort(context) ? 40 : 88,
              ),
              painter: FieldPainter.of(s, field),
            ),
          ),
        ),
      ),
    );
  }
}

class FieldPainter extends CustomPainter {
  const FieldPainter({
    required this.field,
    required this.line,
    required this.ground,
    required this.grid,
    required this.strength,
    this.grain = 1.5,
  });

  FieldPainter.of(NpStyle s, String field, {double grain = 1.5})
    : this(
        field: field,
        line: s.accentFill,
        ground: s.surfaceLowest,
        grid: field == 'Grid'
            ? s.grid.withValues(alpha: (s.grid.a * 2.6).clamp(0, 1))
            : s.grid,
        strength: s.dark ? 0.62 : 0.42,
        grain: grain,
      );

  final String field;
  final Color line;
  final Color ground;
  final Color grid;
  final double strength;

  /// How coarse the sand is.
  final double grain;

  static const int _shades = 8;

  /// How much sand lies at a place: most where the plate stands still.
  static double _chladni(double x, double y, double sand) {
    double plate(double n, double q) =>
        math.cos(n * math.pi * x) * math.cos(q * math.pi * y) -
        math.cos(q * math.pi * x) * math.cos(n * math.pi * y);
    final z = plate(1, 3) / 0.075;
    final still = math.exp(-z * z);
    return still * 0.2 + (sand < still * 0.95 ? 0.8 : 0);
  }

  /// The light behind two slits.
  static double _fringes(double x, double y) {
    final a = math.sqrt(math.pow(x + 0.14, 2) + math.pow(y + 0.62, 2));
    final b = math.sqrt(math.pow(x - 0.14, 2) + math.pow(y + 0.62, 2));
    final light = math.pow(math.cos(24 * (a - b)), 2);
    final fade = math.exp(-math.sqrt(x * x + math.pow(y + 0.62, 2)));
    return light * fade * 0.95 + (0.5 + 0.5 * math.sin(42 * a)) * fade * 0.14;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    if (field != 'Grid' && size.shortestSide > 0) {
      final random = math.Random(7);
      final shades = List.generate(_shades, (_) => <double>[]);
      for (var y = grain / 2; y < size.height; y += grain) {
        for (var x = grain / 2; x < size.width; x += grain) {
          final px = (x - size.width / 2) / size.shortestSide;
          final py = (size.height / 2 - y) / size.shortestSide;
          final v = field == 'Chladni'
              ? _chladni(px * 0.9 + 0.5, py * 0.9 + 0.5, random.nextDouble())
              : _fringes(px, py);
          final shade = (v * _shades).floor().clamp(0, _shades - 1);
          if (shade > 0) shades[shade].addAll([x, y]);
        }
      }
      for (var i = 1; i < _shades; i++) {
        canvas.drawRawPoints(
          PointMode.points,
          Float32List.fromList(shades[i]),
          Paint()
            ..strokeWidth = grain
            ..color = line.withValues(alpha: strength * i / (_shades - 1)),
        );
      }
    }
    final lines = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var x = 0.5; x < size.width; x += 23) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), lines);
    }
    for (var y = 0.5; y < size.height; y += 23) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), lines);
    }
  }

  @override
  bool shouldRepaint(FieldPainter old) =>
      old.field != field ||
      old.line != line ||
      old.ground != ground ||
      old.grid != grid ||
      old.strength != strength ||
      old.grain != grain;
}
