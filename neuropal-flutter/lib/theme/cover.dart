/// Covers for documents that have none (notes, plain text, a book without a
/// picture): the title on a coloured jacket under an interference pattern.
///
/// A port of packages/tokens/src/cover.js, which explains it; the two are
/// compared in test/tokens_parity_test.dart. All of it follows from the
/// title, so a document looks the same on every device.
library;

import 'dart:math' as math;

import 'js_compat.dart';

/// The box everything is drawn in; the pattern takes the upper part.
const double kCoverWidth = 200;
const double kCoverHeight = 300;
const double kCoverArtHeight = 158;

/// Background and ink of each jacket; every pair reads at 7:1 or better.
const List<({String name, String background, String ink})> kCoverJackets = [
  (name: 'Ink blue', background: '#17263F', ink: '#F3E9D2'),
  (name: 'Brick', background: '#752B20', ink: '#FBEBDD'),
  (name: 'Bottle green', background: '#1E3B32', ink: '#EAF3E4'),
  (name: 'Ochre', background: '#E0B04A', ink: '#2A1E07'),
  (name: 'Bone', background: '#EFE7D6', ink: '#3A2A1A'),
  (name: 'Plum', background: '#45243F', ink: '#F8E4EE'),
  (name: 'Slate', background: '#38444E', ink: '#F1F4F5'),
  (name: 'Sky', background: '#BFD5E2', ink: '#13283A'),
];

final RegExp _spaces = RegExp(r'[\s\u00a0\ufeff]+');

/// FNV-1a over the UTF-16 code units of the title, lower case, spaces made
/// single.
int titleHash(String title) {
  final s = title.replaceAll(_spaces, ' ').trim().toLowerCase();
  var h = 0x811c9dc5;
  for (final unit in s.codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

class CoverCircle {
  const CoverCircle(this.x, this.y, this.radius, this.width);
  final double x;
  final double y;
  final double radius;
  final double width;
}

class CoverLine {
  const CoverLine(this.width, this.points);
  final double width;

  /// x, y, x, y, …
  final List<double> points;
}

class CoverArt {
  const CoverArt({
    required this.jacket,
    required this.circles,
    required this.lines,
  });

  final int jacket;
  final List<CoverCircle> circles;
  final List<CoverLine> lines;

  String get background => kCoverJackets[jacket].background;
  String get ink => kCoverJackets[jacket].ink;
}

double _r1(double n) => jsRound(n * 10) / 10;

CoverArt coverFor(String title) {
  final h = titleHash(title);
  final kind = (h >> 3) % 4;
  // Three numbers from 0 to 1.
  final a = ((h >> 5) & 255) / 255;
  final b = ((h >> 13) & 255) / 255;
  final c = ((h >> 21) & 255) / 255;
  final circles = <CoverCircle>[];
  final lines = <CoverLine>[];
  const w = kCoverWidth;
  const height = kCoverArtHeight;
  switch (kind) {
    case 0:
      // two sources, side by side
      final step = 8 + 5 * a;
      final y = height * (0.25 + 0.5 * b);
      final apart = 26 + 60 * c;
      for (final x in [w / 2 - apart / 2, w / 2 + apart / 2]) {
        for (var r = step; r < 190; r += step) {
          circles.add(CoverCircle(_r1(x), _r1(y), _r1(r), 1.4));
        }
      }
    case 1:
      // two slits: bright and dark fringes under the envelope of one slit
      final n = 9 + 2 * (5 * a).floor();
      final gap = w / n;
      for (var i = 0; i < n; i++) {
        final u = ((i + 0.5) / n - 0.5) * (2.2 + 1.6 * b) * math.pi;
        final envelope = u.abs() < 1e-9 ? 1.0 : math.pow(math.sin(u) / u, 2);
        final width = math.max(0.6, gap * 0.78 * math.sqrt(envelope));
        final x = _r1((i + 0.5) * gap);
        lines.add(CoverLine(_r1(width), [x, 0, x, height]));
      }
    case 2:
      // standing waves
      final rows = 7 + (5 * a).floor();
      final nodes = 2 + (4 * b).floor();
      for (var k = 0; k < rows; k++) {
        final y0 = ((k + 0.5) * height) / rows;
        final swing =
            (height / rows) *
            (0.3 + 0.6 * c) *
            math.cos((k / math.max(1, rows - 1)) * math.pi);
        lines.add(
          CoverLine(1.6, [
            for (var i = 0; i <= 40; i++) ...[
              _r1((i * w) / 40),
              _r1(y0 + swing * math.sin((i / 40) * nodes * math.pi)),
            ],
          ]),
        );
      }
    default:
      // two gratings, turned against each other
      final step = 7 + 5 * a;
      final angle = 0.05 + 0.16 * b;
      for (final turn in [angle, -angle]) {
        final dx = math.tan(turn) * height;
        for (var x = -40.0; x < w + 40; x += step) {
          lines.add(
            CoverLine(1.3, [_r1(x - dx / 2), 0, _r1(x + dx / 2), height]),
          );
        }
      }
  }
  return CoverArt(
    jacket: h % kCoverJackets.length,
    circles: circles,
    lines: lines,
  );
}
