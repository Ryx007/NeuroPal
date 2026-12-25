// The controls around the page: the quiet line under it, the bar of the
// voice, the top bar and the bottom panel of skim mode, and the slider that
// runs through the whole document.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_pressable.dart';
import 'core/reader_core.dart';
import 'reader_session.dart';

/// What can be open beside or over the page.
enum ReaderPanel {
  more('More'),
  contents('Contents'),
  search('Search'),
  display('Display options'),
  ask('Ask about this document'),
  study('Study'),
  recap('Catch me up'),
  about('About this document'),
  goTo('Go to page'),
  note('Note'),
  speed('Speed'),
  sleep('Sleep timer'),
  voice('Voice');

  const ReaderPanel(this.title);
  final String title;
}

typedef OpenPanel = void Function(ReaderPanel panel);

/// `Page 12 of 210, chapter 2: Correlation functions`: the place for ears.
String placeInWords(ReaderSession r, int position) {
  final book = r.book.value;
  if (book == null) return '';
  final chapter = book.hasChapters ? book.chapterTitle(position) : '';
  return '${book.pages.textAt(position)}${chapter.isEmpty ? '' : ', $chapter'}';
}

// ---- under the page ------------------------------------------------------------------

/// The status line, a chip when there is something to go back to, and Listen;
/// or the bar of the voice while it is open.
class ReaderZone extends StatelessWidget {
  const ReaderZone({
    super.key,
    required this.session,
    required this.open,
    required this.ink,
  });

  final ReaderSession session;
  final OpenPanel open;

  /// The page's quiet text colour.
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final low = MediaQuery.sizeOf(context).height < 480;
    return ValueListenableBuilder(
      valueListenable: session.voice,
      builder: (context, voice, _) => voice.on
          ? ListenBar(session: session, open: open)
          : SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 12, low ? 0 : 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        heightFactor: 1,
                        child: _LeftOfListen(session: session, ink: ink),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ListenButton(session: session, size: low ? 48 : 54),
                  ],
                ),
              ),
            ),
    );
  }
}

class _LeftOfListen extends StatelessWidget {
  const _LeftOfListen({required this.session, required this.ink});
  final ReaderSession session;
  final Color ink;

  @override
  Widget build(BuildContext context) => Watch(
    of: [session.back, session.recapOffered],
    builder: (context) {
      final chip = session.back.value != null || session.recapOffered.value;
      return LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            // On a narrow phone the chip takes the line's place.
            if (!chip || box.maxWidth > 380)
              Flexible(child: StatusLine(session: session, ink: ink)),
            if (chip && box.maxWidth > 380) const SizedBox(width: 12),
            if (chip) Flexible(child: BackChip(session: session)),
          ],
        ),
      );
    },
  );
}

/// One quiet line. A tap goes on to the next thing it can say.
class StatusLine extends StatelessWidget {
  const StatusLine({super.key, required this.session, required this.ink});
  final ReaderSession session;
  final Color ink;

  /// The modes this document has: without chapters, "left in chapter" would
  /// mean nothing.
  static String next(ReaderSession r) {
    var mode = nextStatus(r.services.settings.reader.status);
    if (mode == 'chapter' && !(r.book.value?.hasChapters ?? false)) {
      mode = nextStatus(mode);
    }
    return mode;
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final settings = session.services.settings;
    return Watch(
      of: [session.position, session.book, settings],
      builder: (context) {
        final book = session.book.value;
        if (book == null) return const SizedBox(height: 48);
        final at = session.position.value;
        var mode = settings.reader.status;
        if (mode == 'chapter' && !book.hasChapters) mode = 'book';
        final text = statusText(book.pages, at, settings.wpm, mode);
        return NpPressable(
          onTap: () => settings.setReader({'status': next(session)}),
          semanticLabel:
              '${placeInWords(session, at)}'
              '${text.isEmpty || mode == 'page' ? '' : ', $text'}',
          builder: (context, pressed, focused) => Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: s.fonts.body(14, ink),
          ),
        );
      },
    );
  }
}

/// "Back to page 12", or "Catch me up" on opening. Each can be closed.
class BackChip extends StatelessWidget {
  const BackChip({super.key, required this.session, this.closable = true});
  final ReaderSession session;
  final bool closable;

  @override
  Widget build(BuildContext context) => Watch(
    of: [session.back, session.recapOffered, session.book],
    builder: (context) {
      final to = session.back.value;
      final book = session.book.value;
      if (book == null) return const SizedBox.shrink();
      if (to != null) {
        return ReaderChip(
          icon: Icons.undo_rounded,
          label: 'Back to page ${book.pageAt(to)}',
          onTap: session.goBack,
          onClose: closable ? session.dropBack : null,
        );
      }
      if (!session.recapOffered.value) return const SizedBox.shrink();
      return ReaderChip(
        icon: Icons.history_rounded,
        label: 'Catch me up',
        onTap: () => session.onOpen?.call('recap'),
        onClose: closable ? () => session.recapOffered.value = false : null,
      );
    },
  );
}

/// A small way somewhere, on the page's own ground.
class ReaderChip extends StatelessWidget {
  const ReaderChip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.onClose,
  });

  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final radius = s.radiusChip.clamp(0.0, 24.0);
    return Container(
      decoration: BoxDecoration(
        color: s.panelSolid,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: s.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: NpPressable(
              onTap: onTap,
              focusRadius: radius,
              builder: (context, pressed, focused) => Padding(
                padding: EdgeInsets.fromLTRB(12, 6, onClose == null ? 14 : 4, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: s.accentText),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: s.fonts.body(
                          15,
                          s.text,
                          weight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (onClose != null)
            NpIconButton(
              icon: Icons.close_rounded,
              iconSize: 18,
              semanticLabel: 'Close “$label”',
              onPressed: onClose,
            ),
        ],
      ),
    );
  }
}

/// Listen, and Pause while it speaks: round, always in the same corner.
class ListenButton extends StatelessWidget {
  const ListenButton({super.key, required this.session, this.size = 54});
  final ReaderSession session;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return ValueListenableBuilder(
      valueListenable: session.voice,
      builder: (context, voice, _) => NpPressable(
        onTap: session.toggleListen,
        semanticLabel: voice.playing ? 'Pause' : 'Listen',
        tooltip: voice.playing ? 'Pause' : 'Listen',
        focusRadius: size / 2,
        minSize: Size(size, size),
        builder: (context, pressed, focused) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: pressed ? s.accentDeep : s.accentFill,
          ),
          child: voice.loading
              ? Padding(
                  padding: EdgeInsets.all(size * 0.3),
                  child: s.still
                      ? Icon(
                          Icons.hourglass_top_rounded,
                          size: size * 0.4,
                          color: s.accentInk,
                        )
                      : CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: s.accentInk,
                          backgroundColor: Colors.transparent,
                        ),
                )
              : Icon(
                  voice.playing
                      ? Icons.pause_rounded
                      : voice.on
                      ? Icons.play_arrow_rounded
                      : Icons.headphones_rounded,
                  size: size * 0.5,
                  color: s.accentInk,
                ),
        ),
      ),
    );
  }
}

/// The bar of the voice: the text is laid out above it, never under it.
class ListenBar extends StatelessWidget {
  const ListenBar({super.key, required this.session, required this.open});
  final ReaderSession session;
  final OpenPanel open;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final settings = session.services.settings;
    return Container(
      decoration: BoxDecoration(
        color: s.panelSolid,
        border: Border(top: BorderSide(color: s.line)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ValueListenableBuilder(
              valueListenable: session.voice,
              builder: (context, voice, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (voice.message != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      child: Text(voice.message!, style: s.second),
                    ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    // (at a large text size it takes two rows)
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ListenButton(session: session, size: 52),
                        NpIconButton(
                          icon: Icons.fast_rewind_rounded,
                          semanticLabel: 'Back a sentence',
                          onPressed: () => session.sentence(-1),
                        ),
                        NpIconButton(
                          icon: Icons.fast_forward_rounded,
                          semanticLabel: 'Forward a sentence',
                          onPressed: () => session.sentence(1),
                        ),
                        ListenableBuilder(
                          listenable: settings,
                          builder: (context, _) => NpPressable(
                            onTap: () => open(ReaderPanel.speed),
                            semanticLabel:
                                'Speed: ${settings.wpm} words a minute',
                            builder: (context, pressed, focused) => Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${settings.wpm}',
                                  style: s.fonts.body(
                                    16,
                                    s.text,
                                    weight: FontWeight.w600,
                                    height: 1.15,
                                  ),
                                ),
                                // (no room for it at a large text size)
                                if (MediaQuery.textScalerOf(
                                      context,
                                    ).scale(13) <
                                    18)
                                  Text(
                                    'words/min',
                                    style: s.fonts.body(
                                      13,
                                      s.textMuted,
                                      height: 1.15,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        NpIconButton(
                          icon: voice.sleep == null
                              ? Icons.bedtime_outlined
                              : Icons.bedtime_rounded,
                          color: voice.sleep == null ? null : s.accentText,
                          semanticLabel: switch (voice.sleep) {
                            null => 'Sleep timer: off',
                            (kind: SleepKind.chapter, minutes: _) =>
                              'Sleep timer: end of chapter',
                            (kind: SleepKind.time, :final minutes) =>
                              'Sleep timer: $minutes minutes',
                          },
                          onPressed: () => open(ReaderPanel.sleep),
                        ),
                        NpIconButton(
                          icon: Icons.more_vert_rounded,
                          semanticLabel: 'Voice and more',
                          onPressed: () => open(ReaderPanel.voice),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- skim mode ------------------------------------------------------------------------

class ReaderTopBar extends StatelessWidget {
  const ReaderTopBar({
    super.key,
    required this.session,
    required this.open,
    required this.onBack,
  });

  final ReaderSession session;
  final OpenPanel open;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      decoration: BoxDecoration(
        color: s.panelSolid,
        border: Border(bottom: BorderSide(color: s.line)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Watch(
            of: [
              session.doc,
              session.book,
              session.markList,
              session.page,
              session.original,
            ],
            builder: (context) {
              final text =
                  session.book.value != null && session.original.value == null;
              final marked = session.bookmarked;
              return Row(
                children: [
                  NpIconButton(
                    icon: Icons.arrow_back_rounded,
                    semanticLabel: 'Back to the library',
                    onPressed: onBack,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        session.doc.value.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.fonts.body(
                          16,
                          s.text,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (text) ...[
                    NpIconButton(
                      icon: Icons.search_rounded,
                      semanticLabel: 'Search in this document',
                      onPressed: () => open(ReaderPanel.search),
                    ),
                    NpPressable(
                      onTap: () => open(ReaderPanel.display),
                      semanticLabel: 'Display options',
                      tooltip: 'Display options',
                      focusRadius: 24,
                      builder: (context, pressed, focused) => Text(
                        'Aa',
                        textScaler: TextScaler.noScaling,
                        style: s.fonts.displaySemi(19, s.text),
                      ),
                    ),
                    NpIconButton(
                      icon: marked
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      color: marked ? s.accentText : null,
                      semanticLabel: marked
                          ? 'Remove the bookmark'
                          : 'Bookmark this page',
                      onPressed: session.bookmark,
                    ),
                  ],
                  NpIconButton(
                    icon: Icons.more_vert_rounded,
                    semanticLabel: 'More',
                    onPressed: () => open(ReaderPanel.more),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Where in the whole document, the way to anywhere in it, Contents, Listen.
class SkimPanel extends StatelessWidget {
  const SkimPanel({
    super.key,
    required this.session,
    required this.open,
    this.slim = false,
    this.turnButtons = false,
  });

  final ReaderSession session;
  final OpenPanel open;

  /// One row, under a page that isn't shrunk (a wide window, a screen
  /// reader, a phone lying down).
  final bool slim;

  /// Previous and next page as buttons (in the slim form).
  final bool turnButtons;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      decoration: BoxDecoration(
        color: s.panelSolid,
        border: Border(top: BorderSide(color: s.line)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: slim ? 1000 : 640),
            child: Watch(
              of: [session.position, session.book, session.back],
              builder: (context) {
                final book = session.book.value;
                if (book == null) return const SizedBox(height: 56);
                final at = session.position.value;
                final chapter = book.hasChapters ? book.chapterTitle(at) : '';
                final page = '${book.pageAt(at)} of ${book.pages.last}';
                final slider = BookSlider(session: session);
                if (slim) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
                    child: Row(
                      children: [
                        NpIconButton(
                          icon: Icons.toc_rounded,
                          semanticLabel: 'Contents',
                          onPressed: () => open(ReaderPanel.contents),
                        ),
                        if (turnButtons)
                          NpIconButton(
                            icon: Icons.chevron_left_rounded,
                            semanticLabel: book.rtl
                                ? 'Next page'
                                : 'Previous page',
                            onPressed: () => session.turn(book.rtl ? 1 : -1),
                          )
                        else
                          const SizedBox(width: 8),
                        Expanded(child: slider),
                        if (turnButtons)
                          NpIconButton(
                            icon: Icons.chevron_right_rounded,
                            semanticLabel: book.rtl
                                ? 'Previous page'
                                : 'Next page',
                            onPressed: () => session.turn(book.rtl ? -1 : 1),
                          )
                        else
                          const SizedBox(width: 12),
                        ExcludeSemantics(child: Text(page, style: s.second)),
                        if (session.back.value != null) ...[
                          const SizedBox(width: 12),
                          Flexible(child: BackChip(session: session)),
                        ],
                        const SizedBox(width: 12),
                        ListenButton(session: session, size: 48),
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                chapter.isEmpty ? book.title : chapter,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: s.fonts.body(
                                  15,
                                  s.text,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Text(page, style: s.second),
                          ],
                        ),
                      ),
                      slider,
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                NpButton(
                                  label: 'Contents',
                                  icon: Icons.toc_rounded,
                                  kind: NpButtonKind.ghost,
                                  onPressed: () => open(ReaderPanel.contents),
                                ),
                                if (session.back.value != null)
                                  BackChip(session: session, closable: false),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ListenButton(session: session),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A slider over the whole document. While it is dragged a bubble says where
/// it is; letting go is a jump, and a mark stays where the person was
/// reading. A screen reader and the arrow keys move it by a page.
class BookSlider extends StatefulWidget {
  const BookSlider({super.key, required this.session});
  final ReaderSession session;

  @override
  State<BookSlider> createState() => _BookSliderState();
}

class _BookSliderState extends State<BookSlider> {
  double? _dragged;
  bool _focused = false;

  ReaderSession get r => widget.session;

  /// The page after or before this one.
  int _next(int dir) {
    final at = r.position.value;
    final book = r.book.value;
    if (book == null) return at;
    final pages = book.pages;
    if (pages.real) {
      final here = book.timeline.offsetOf(at);
      final i = pages.anchors.lastIndexWhere((a) => a.offset <= here);
      final to = (math.max(0, i) + dir).clamp(0, pages.anchors.length - 1);
      return book.timeline.positionAt(pages.anchors[to].offset);
    }
    final n = (int.parse(pages.labelAt(at)) + dir).clamp(1, pages.count);
    return pages.positionOf('$n') ?? at;
  }

  void _step(int dir) => r.go(_next(dir));

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Watch(
      of: [r.position, r.book, r.back],
      builder: (context) {
        final book = r.book.value;
        if (book == null) return const SizedBox(height: 48);
        final t = book.timeline;
        final shown = _dragged ?? t.fractionOf(r.position.value);
        final target = _dragged == null
            ? r.position.value
            : t.positionAtFraction(_dragged!);
        final back = r.back.value;
        return Semantics(
          slider: true,
          label: 'Place in the document',
          value: placeInWords(r, target),
          increasedValue: placeInWords(r, _next(1)),
          decreasedValue: placeInWords(r, _next(-1)),
          onIncrease: () => _step(1),
          onDecrease: () => _step(-1),
          child: Focus(
            onFocusChange: (on) => setState(() => _focused = on),
            onKeyEvent: (_, e) {
              if (e is KeyUpEvent) return KeyEventResult.ignored;
              final dir = switch (e.logicalKey) {
                LogicalKeyboardKey.arrowRight => 1,
                LogicalKeyboardKey.arrowLeft => -1,
                _ => 0,
              };
              if (dir == 0) return KeyEventResult.ignored;
              _step(dir);
              return KeyEventResult.handled;
            },
            child: LayoutBuilder(
              builder: (context, box) {
                const knob = 11.0;
                final width = math.max(1.0, box.maxWidth - 2 * knob);
                double at(Offset p) =>
                    ((p.dx - knob) / width).clamp(0.0, 1.0);
                void done() {
                  final f = _dragged;
                  setState(() => _dragged = null);
                  if (f != null) r.go(t.positionAtFraction(f));
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onHorizontalDragStart: (d) =>
                      setState(() => _dragged = at(d.localPosition)),
                  onHorizontalDragUpdate: (d) =>
                      setState(() => _dragged = at(d.localPosition)),
                  onHorizontalDragEnd: (_) => done(),
                  onHorizontalDragCancel: () => setState(() => _dragged = null),
                  onTapUp: (d) => r.go(t.positionAtFraction(at(d.localPosition))),
                  child: SizedBox(
                    height: 48,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _SliderPainter(
                              at: shown,
                              back: back == null ? null : t.fractionOf(back),
                              knob: knob,
                              track: s.control,
                              fill: s.accentText,
                              mark: s.text,
                              ring: _focused ? s.text : null,
                            ),
                          ),
                        ),
                        if (_dragged != null)
                          Positioned(
                            bottom: 46,
                            left: 0,
                            right: 0,
                            child: ExcludeSemantics(
                              child: Align(
                                alignment: Alignment(shown * 2 - 1, 1),
                                child: _Bubble(
                                  page: 'Page ${book.pageAt(target)}',
                                  chapter: book.hasChapters
                                      ? book.chapterTitle(target)
                                      : '',
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.page, required this.chapter});
  final String page;
  final String chapter;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: s.text,
        borderRadius: BorderRadius.circular(s.radiusMedium.clamp(4, 14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (chapter.isNotEmpty)
            Text(
              chapter,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.fonts.body(15, s.surface, weight: FontWeight.w600),
            ),
          Text(page, style: s.fonts.body(14, s.surface)),
        ],
      ),
    );
  }
}

class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.at,
    required this.back,
    required this.knob,
    required this.track,
    required this.fill,
    required this.mark,
    required this.ring,
  });

  final double at;
  final double? back;
  final double knob;
  final Color track;
  final Color fill;
  final Color mark;
  final Color? ring;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final from = knob;
    final width = size.width - 2 * knob;
    final x = from + width * at;
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(from, y), Offset(size.width - knob, y), line..color = track);
    canvas.drawLine(Offset(from, y), Offset(x, y), line..color = fill);
    final was = back;
    if (was != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(from + width * was, y), width: 4, height: 20),
          const Radius.circular(2),
        ),
        Paint()..color = mark,
      );
    }
    canvas.drawCircle(Offset(x, y), knob, Paint()..color = fill);
    final r = ring;
    if (r != null) {
      canvas.drawCircle(
        Offset(x, y),
        knob + 4,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = r,
      );
    }
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.at != at || old.back != back || old.fill != fill || old.ring != ring || old.track != track;
}
