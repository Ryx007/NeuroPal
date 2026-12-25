// The stand-in page with something to look at, for tool/screenshots_test.dart:
// the document's words in the page's colours, the card of skim mode, the
// word being read, selected words.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:neuropal/reader/reader_session.dart';
import 'package:neuropal/theme/css_color.dart';

import 'reading.dart';

class PaintedPage extends StatefulWidget {
  const PaintedPage({super.key, required this.session});
  final ReaderSession session;

  @override
  State<PaintedPage> createState() => PaintedPageState();
}

class PaintedPageState extends State<PaintedPage> implements ReaderPage {
  late final FakePage page = FakePage(widget.session, screen: 120);
  Map _style = const {};
  Map _skim = const {'on': false};
  Map? _speak;
  bool selected = false;

  @override
  void initState() {
    super.initState();
    scheduleMicrotask(() => widget.session.attach(this));
  }

  @override
  void dispose() {
    widget.session.detach(this);
    super.dispose();
  }

  @override
  void send(PageMessage command) {
    page.send(command);
    scheduleMicrotask(() {
      if (!mounted) return;
      setState(() {
        switch (command['type']) {
          case 'style':
            _style = command;
          case 'skim':
            _skim = command;
          case 'speak':
            _speak = command;
          case 'hush':
            _speak = null;
          case 'clear':
            selected = false;
        }
      });
    });
  }

  /// Selects some words in the third line.
  void select() {
    setState(() => selected = true);
    final top = _insets.$1 + 74.0;
    page.select(
      14,
      19,
      'the intensity fluctuations of two beams',
      box: Rect.fromLTRB(24, top, 330, top + 34),
    );
  }

  (int, int) get _insets {
    final i = _style['insets'] as Map? ?? const {'top': 30, 'bottom': 60};
    return (i['top'] as int, i['bottom'] as int);
  }

  @override
  Widget build(BuildContext context) {
    final look = _style['look'] as Map?;
    if (look == null) return const SizedBox.expand();
    final colours = look['colours'] as Map;
    Color of(String name) => parseCssColor('${colours[name]}');
    final settings = _style['settings'] as Map;
    final (top, bottom) = _insets;
    final skim = _skim['on'] == true;
    final up = skim ? (_skim['top'] as int).toDouble() : 0.0;
    final down = skim ? (_skim['bottom'] as int).toDouble() : 0.0;
    return ColoredBox(
      color: skim ? of('desk') : of('background'),
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = skim
              ? (box.maxHeight - up - down) / box.maxHeight
              : 1.0;
          return Padding(
            padding: EdgeInsets.only(top: up, bottom: down),
            child: FittedBox(
              child: Container(
                width: box.maxWidth,
                height: box.maxHeight,
                clipBehavior: Clip.antiAlias,
                padding: EdgeInsets.fromLTRB(
                  24,
                  top.toDouble(),
                  24,
                  bottom.toDouble(),
                ),
                decoration: BoxDecoration(
                  color: of('background'),
                  borderRadius: BorderRadius.circular(skim ? 14 / scale : 0),
                ),
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    maxHeight: double.infinity,
                    child: _words(
                      of('text'),
                      of('accent'),
                      of('accentInk'),
                      (settings['size'] as num).toDouble(),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _words(Color ink, Color accent, Color accentInk, double size) {
    final book = widget.session.book.value;
    if (book == null) return const SizedBox.shrink();
    final from = book.position(page.chapter, page.first);
    final words = book.excerpt(from, from + 170).split(' ');
    final at = _speak == null ? -1 : (_speak!['word'] as int) - page.first;
    final (first, last) = _speak == null
        ? (-1, -2)
        : (
            (_speak!['sentence'] as List)[0] - page.first,
            (_speak!['sentence'] as List)[1] - page.first,
          );
    return Text.rich(
      textScaler: TextScaler.noScaling,
      TextSpan(
        style: TextStyle(
          fontFamily: 'Atkinson Hyperlegible',
          fontSize: size,
          height: 1.6,
          color: ink,
        ),
        children: [
          for (final (i, w) in words.indexed)
            TextSpan(
              text: '$w ',
              style: i == at
                  ? TextStyle(backgroundColor: accent, color: accentInk)
                  : i >= first && i <= last
                  ? TextStyle(backgroundColor: accent.withValues(alpha: 0.18))
                  : selected && i >= 14 && i <= 19
                  ? TextStyle(backgroundColor: accent.withValues(alpha: 0.4))
                  : null,
            ),
        ],
      ),
    );
  }
}
