// The document's own pages, as pictures: one at a time, swiped or turned like
// the text, with pinch, double tap and buttons to look closer. Only the page
// in view and its neighbours exist: each picture costs the server a
// rendering. Looking at them never moves the reading place.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/backend.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import 'reader_bars.dart';
import 'reader_session.dart';

class OriginalPages extends StatefulWidget {
  const OriginalPages({super.key, required this.session});
  final ReaderSession session;

  @override
  State<OriginalPages> createState() => _OriginalPagesState();
}

class _OriginalPagesState extends State<OriginalPages> {
  late final PageController _pages = PageController(
    initialPage: (r.original.value ?? 1) - 1,
  );
  final TransformationController _look = TransformationController();
  Offset _tapped = Offset.zero;
  int _fingers = 0;

  static const double _most = 5;

  ReaderSession get r => widget.session;
  double get _zoom => _look.value.getMaxScaleOnAxis();

  @override
  void initState() {
    super.initState();
    r.original.addListener(_follow);
  }

  @override
  void dispose() {
    r.original.removeListener(_follow);
    _pages.dispose();
    _look.dispose();
    super.dispose();
  }

  void _follow() {
    final n = r.original.value;
    if (n == null || !_pages.hasClients || _pages.page?.round() == n - 1) {
      return;
    }
    _look.value = Matrix4.identity();
    if (NpStyle.of(context).still) {
      _pages.jumpToPage(n - 1);
    } else {
      unawaited(
        _pages.animateToPage(
          n - 1,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  /// What is at [about] stays there.
  void _zoomTo(double zoom, [Offset? about]) {
    final to = zoom.clamp(1.0, _most);
    final box = context.size ?? Size.zero;
    final at = about ?? box.center(Offset.zero);
    final under = _look.toScene(at);
    _look.value = to == 1
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(at.dx, at.dy, 0, 1)
            ..scaleByDouble(to, to, to, 1)
            ..translateByDouble(-under.dx, -under.dy, 0, 1));
  }

  void _touch(int change) {
    final was = _fingers > 1;
    _fingers = (_fingers + change).clamp(0, 10);
    if (was != _fingers > 1) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final n = r.originals;
    return ColoredBox(
      color: s.surfaceLow,
      child: Column(
        children: [
          Expanded(
            child: Listener(
              onPointerDown: (_) => _touch(1),
              onPointerUp: (_) => _touch(-1),
              onPointerCancel: (_) => _touch(-1),
              child: GestureDetector(
                excludeFromSemantics: true,
                onDoubleTapDown: (d) => _tapped = d.localPosition,
                onDoubleTap: () => _zoomTo(_zoom > 1.05 ? 1 : 2.5, _tapped),
                child: ValueListenableBuilder(
                  valueListenable: _look,
                  builder: (context, _, _) {
                    // Zoomed in, a finger moves the picture, not the pages.
                    final close = _zoom > 1.05;
                    return PageView.builder(
                      controller: _pages,
                      allowImplicitScrolling: true,
                      physics: close || _fingers > 1
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      itemCount: n,
                      onPageChanged: (i) {
                        _look.value = Matrix4.identity();
                        r.showOriginal(i + 1);
                      },
                      itemBuilder: (context, i) {
                        final here = i + 1 == r.original.value;
                        final picture = _Picture(
                          key: ValueKey(i),
                          session: r,
                          page: i + 1,
                          first: here,
                        );
                        return here
                            ? InteractiveViewer(
                                transformationController: _look,
                                maxScale: _most,
                                minScale: 1,
                                panEnabled: close,
                                child: picture,
                              )
                            : ExcludeSemantics(child: picture);
                      },
                    );
                  },
                ),
              ),
            ),
          ),
          _bar(context, n),
        ],
      ),
    );
  }

  Widget _bar(BuildContext context, int n) {
    final s = NpStyle.of(context);
    return Container(
      decoration: BoxDecoration(
        color: s.panelSolid,
        border: Border(top: BorderSide(color: s.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Watch(
            of: [r.original, _look, r.book],
            builder: (context) {
              final at = r.original.value ?? 1;
              return Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  NpIconButton(
                    icon: Icons.arrow_back_rounded,
                    semanticLabel: 'Previous page',
                    onPressed: at > 1 ? () => r.turn(-1) : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text('Page $at of $n', style: s.second),
                  ),
                  NpIconButton(
                    icon: Icons.arrow_forward_rounded,
                    semanticLabel: 'Next page',
                    onPressed: at < n ? () => r.turn(1) : null,
                  ),
                  NpIconButton(
                    icon: Icons.zoom_out_rounded,
                    semanticLabel: 'Smaller',
                    onPressed: _zoom > 1.05 ? () => _zoomTo(_zoom / 1.5) : null,
                  ),
                  NpIconButton(
                    icon: Icons.zoom_in_rounded,
                    semanticLabel: 'Larger',
                    onPressed: _zoom < _most - 0.05
                        ? () => _zoomTo(_zoom * 1.5)
                        : null,
                  ),
                  if (r.book.value != null) ...[
                    if (at != r.pageHere)
                      NpButton(
                        label: 'Read from page $at',
                        kind: NpButtonKind.plain,
                        onPressed: r.readOriginal,
                      ),
                    NpButton(
                      label: 'Flowing text',
                      icon: Icons.notes_rounded,
                      kind: NpButtonKind.ghost,
                      onPressed: r.hideOriginal,
                    ),
                    ListenButton(session: r, size: 48),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Picture extends StatefulWidget {
  const _Picture({
    super.key,
    required this.session,
    required this.page,
    required this.first,
  });

  final ReaderSession session;
  final int page;

  /// The page in view goes first, its neighbours a moment later.
  final bool first;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  Uint8List? _bytes;
  String? _problem;
  Timer? _later;
  int _tries = 0;

  @override
  void initState() {
    super.initState();
    _later = Timer(
      Duration(milliseconds: widget.first ? 0 : 400),
      () => unawaited(_load()),
    );
  }

  @override
  void dispose() {
    _later?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.session.source.pageImage(
        widget.session.id,
        widget.page,
      );
      if (mounted) setState(() => _bytes = bytes);
    } on ApiException catch (e) {
      if (!mounted) return;
      _tries += 1;
      // Busy drawing other pages: again in a moment.
      if (e.status == 503 && _tries <= 3) {
        _later = Timer(
          Duration(milliseconds: 1200 * _tries),
          () => unawaited(_load()),
        );
      } else {
        setState(
          () => _problem = e.unreachable
              ? 'This page needs a connection.'
              : 'This page couldn’t be loaded.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    final bytes = _bytes;
    if (problem != null) {
      return NpMessage(
        text: problem,
        actions: [
          NpButton(
            label: 'Try again',
            icon: Icons.refresh_rounded,
            kind: NpButtonKind.ghost,
            onPressed: () {
              setState(() => _problem = null);
              _tries = 0;
              unawaited(_load());
            },
          ),
        ],
      );
    }
    if (bytes == null) return const SizedBox.expand();
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Image.memory(
        bytes,
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'Page ${widget.page} of ${widget.session.originals}',
      ),
    );
  }
}
