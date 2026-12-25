// A document's cover, 2:3, as wide as its place: the book's own picture where
// the server has one, else its title on a coloured jacket under an
// interference pattern (docs/DESIGN.md, Covers). Only for eyes: the row or
// card it stands in says the title.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../services.dart';
import '../theme/cover.dart';
import '../theme/css_color.dart';
import '../theme/np_style.dart';

class CoverPicture extends StatelessWidget {
  const CoverPicture({super.key, required this.doc});
  final DocumentSummary doc;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final drawn = _DrawnCover(title: doc.title, author: doc.author);
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: kCoverWidth / kCoverHeight,
        child: Container(
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: s.dark
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0x40000000), width: 0.5),
                ),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6)),
          child: doc.hasCover
              ? _ServerCover(doc: doc, instead: drawn)
              : drawn,
        ),
      ),
    );
  }
}

class _ServerCover extends StatefulWidget {
  const _ServerCover({required this.doc, required this.instead});
  final DocumentSummary doc;
  final Widget instead;

  @override
  State<_ServerCover> createState() => _ServerCoverState();
}

class _ServerCoverState extends State<_ServerCover> {
  late Future<Uint8List?> _picture = _ask();

  Future<Uint8List?> _ask() =>
      context.read<AppServices>().covers.of(widget.doc);

  @override
  void didUpdateWidget(_ServerCover old) {
    super.didUpdateWidget(old);
    if (old.doc.id != widget.doc.id ||
        old.doc.ingestFinishedAt != widget.doc.ingestFinishedAt) {
      _picture = _ask();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _picture,
    builder: (context, answer) {
      final bytes = answer.data;
      return bytes == null
          ? widget.instead
          : Image.memory(
              bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              cacheWidth: 480,
              errorBuilder: (_, _, _) => widget.instead,
            );
    },
  );
}

class _DrawnCover extends StatelessWidget {
  const _DrawnCover({required this.title, required this.author});
  final String title;
  final String author;

  static final Map<String, CoverArt> _known = {};

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    if (_known.length > 200) _known.clear();
    final art = _known[title] ??= coverFor(title);
    final ink = parseCssColor(art.ink);
    return LayoutBuilder(
      builder: (context, box) {
        final k = box.maxWidth / kCoverWidth;
        // Too narrow for words anyone could read.
        final small = box.maxWidth < 90;
        return ColoredBox(
          color: parseCssColor(art.background),
          child: CustomPaint(
            painter: _Pattern(art, ink, whole: small),
            child: small
                ? const SizedBox.expand()
                : Padding(
                    padding: EdgeInsets.fromLTRB(
                      14 * k,
                      (kCoverArtHeight + 12) * k,
                      14 * k,
                      12 * k,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            textScaler: TextScaler.noScaling,
                            style: s.fonts
                                .displaySemi(20 * k, ink)
                                .copyWith(height: 1.2),
                          ),
                        ),
                        if (author.isNotEmpty)
                          Text(
                            author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textScaler: TextScaler.noScaling,
                            style: s.fonts.body(13 * k, ink, height: 1.3),
                          ),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class _Pattern extends CustomPainter {
  const _Pattern(this.art, this.ink, {required this.whole});
  final CoverArt art;
  final Color ink;

  /// Over the whole cover, not only its upper part.
  final bool whole;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / kCoverWidth)
      ..clipRect(
        Rect.fromLTWH(
          0,
          0,
          kCoverWidth,
          whole ? kCoverHeight : kCoverArtHeight,
        ),
      );
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = ink.withValues(alpha: 0.55);
    for (final c in art.circles) {
      canvas.drawCircle(Offset(c.x, c.y), c.radius, pen..strokeWidth = c.width);
    }
    for (final l in art.lines) {
      final path = Path()..moveTo(l.points[0], l.points[1]);
      for (var i = 2; i + 1 < l.points.length; i += 2) {
        path.lineTo(l.points[i], l.points[i + 1]);
      }
      canvas.drawPath(path, pen..strokeWidth = l.width);
    }
  }

  @override
  bool shouldRepaint(_Pattern old) =>
      old.art != art || old.ink != ink || old.whole != whole;
}
