// Contents: chapters, bookmarks, notes. Choosing one goes there.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../platform/phone.dart';
import '../../theme/css_color.dart';
import '../../theme/np_style.dart';
import '../../widgets/np_buttons.dart';
import '../../widgets/np_controls.dart';
import '../books.dart';
import '../core/reader_core.dart';
import '../reader_session.dart';

class ContentsPanel extends StatefulWidget {
  const ContentsPanel({super.key, required this.session, required this.onGo});

  final ReaderSession session;

  /// Somewhere was chosen: a sheet closes, a side panel stays.
  final VoidCallback onGo;

  @override
  State<ContentsPanel> createState() => _ContentsPanelState();
}

class _ContentsPanelState extends State<ContentsPanel> {
  /// Open again where it was.
  static int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final r = widget.session;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: NpTabs(
            tabs: const ['Chapters', 'Bookmarks', 'Notes'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
        ),
        Expanded(
          child: Watch(
            of: [r.book, r.markList],
            builder: (context) {
              final book = r.book.value;
              if (book == null) return const SizedBox.shrink();
              return switch (_tab) {
                0 => _Chapters(session: r, book: book, onGo: widget.onGo),
                1 => _Bookmarks(session: r, book: book, onGo: widget.onGo),
                _ => _Notes(session: r, book: book, onGo: widget.onGo),
              };
            },
          ),
        ),
      ],
    );
  }
}

class _Chapters extends StatefulWidget {
  const _Chapters({
    required this.session,
    required this.book,
    required this.onGo,
  });
  final ReaderSession session;
  final Book book;
  final VoidCallback onGo;

  @override
  State<_Chapters> createState() => _ChaptersState();
}

class _ChaptersState extends State<_Chapters> {
  late final int _current = _currentRow();
  ScrollController? _scroll;

  int _currentRow() {
    final at = widget.session.position.value;
    var row = -1;
    final rows = widget.book.contents;
    for (var i = 0; i < rows.length; i++) {
      final p = rows[i].position;
      if (p != null && p <= at) row = i;
    }
    return row;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Opens a little above the chapter one is in.
    final row = math.max(57.0, MediaQuery.textScalerOf(context).scale(24) + 20);
    _scroll ??= ScrollController(
      initialScrollOffset: math.max(0, _current - 3) * row,
    );
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final rows = widget.book.contents;
    if (!widget.book.hasChapters) {
      return const NpMessage(text: 'This document has no chapters.');
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        final to = row.position;
        final here = i == _current;
        // Read to its end: the place is in a later one.
        final read = i < _current;
        return NpRow(
          title: row.title,
          padding: EdgeInsets.fromLTRB(12 + row.depth * 18.0, 10, 12, 10),
          selected: here ? true : null,
          semanticLabel:
              '${row.title}'
              '${row.page.isEmpty ? '' : ', page ${row.page}'}'
              '${here
                  ? ', you are here'
                  : read
                  ? ', read'
                  : ''}',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (read) Icon(Icons.check_rounded, size: 18, color: s.textMuted),
              const SizedBox(width: 8),
              Text(
                row.page,
                style: s.second.copyWith(color: here ? s.selectedInk : null),
              ),
            ],
          ),
          onTap: to == null
              ? null
              : () {
                  widget.session.go(to);
                  widget.onGo();
                },
        );
      },
    );
  }
}

class _Bookmarks extends StatelessWidget {
  const _Bookmarks({
    required this.session,
    required this.book,
    required this.onGo,
  });
  final ReaderSession session;
  final Book book;
  final VoidCallback onGo;

  @override
  Widget build(BuildContext context) {
    final marks = [
      for (final a in session.markList.value)
        if (a.isBookmark) a,
    ];
    if (marks.isEmpty) {
      return const NpMessage(
        text: 'Tap the top right corner of a page to bookmark it.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: marks.length,
      itemBuilder: (context, i) {
        final a = marks[i];
        return Row(
          key: ValueKey(a.id),
          children: [
            Expanded(
              child: NpRow(
                title: 'Page ${book.pageAt(a.wordStart)}',
                subtitle: a.excerpt.isEmpty ? null : a.excerpt,
                onTap: () {
                  session.go(a.wordStart);
                  onGo();
                },
              ),
            ),
            NpIconButton(
              icon: Icons.delete_outline_rounded,
              semanticLabel:
                  'Remove the bookmark on page ${book.pageAt(a.wordStart)}',
              onPressed: () => session.remove(a.id),
            ),
          ],
        );
      },
    );
  }
}

class _Notes extends StatefulWidget {
  const _Notes({required this.session, required this.book, required this.onGo});
  final ReaderSession session;
  final Book book;
  final VoidCallback onGo;

  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  String? _colour;

  Future<void> _export() async {
    final r = widget.session;
    final text = r.notesMarkdown();
    if (await const Phone().share(text, title: 'Notes: ${widget.book.title}')) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    r.say('Your notes are on the clipboard, as Markdown.');
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.session;
    final all = [
      for (final a in r.markList.value)
        if (a.isHighlight) a,
    ];
    if (all.isEmpty) {
      return const NpMessage(
        text: 'Press and hold a word to highlight it or write a note.',
      );
    }
    final used = {for (final a in all) a.color};
    final colour = used.contains(_colour) ? _colour : null;
    final shown = [
      for (final a in all)
        if (colour == null || a.color == colour) a,
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: shown.length + 1,
      itemBuilder: (context, i) {
        if (i > 0) return _note(shown[i - 1]);
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (used.length > 1) ...[
              NpChip(
                label: 'All',
                selected: colour == null,
                onTap: () => setState(() => _colour = null),
              ),
              for (final h in kHighlights)
                if (used.contains(h.name))
                  NpChip(
                    label: h.label,
                    leading: HighlightDot(colour: h),
                    selected: colour == h.name,
                    onTap: () => setState(() => _colour = h.name),
                  ),
            ],
            NpButton(
              label: 'Export',
              icon: Icons.ios_share_rounded,
              kind: NpButtonKind.plain,
              semanticLabel: 'Export the notes as Markdown',
              onPressed: () => unawaited(_export()),
            ),
          ],
        );
      },
    );
  }

  Widget _note(Annotation a) {
    final s = NpStyle.of(context);
    final r = widget.session;
    final colour = kHighlights.firstWhere((h) => h.name == a.color);
    final page = 'Page ${widget.book.pageAt(a.wordStart)}';
    final words = a.excerpt.isEmpty ? 'Highlight' : a.excerpt;
    return Row(
      key: ValueKey(a.id),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: NpRow(
            title: words,
            subtitle: a.note.isEmpty ? page : '${a.note}\n$page',
            leading: HighlightDot(colour: colour),
            semanticLabel:
                '${colour.label}: $words. '
                '${a.note.isEmpty ? '' : 'Note: ${a.note}. '}$page',
            onTap: () {
              r.go(a.wordStart, flash: (start: a.wordStart, end: a.wordEnd));
              widget.onGo();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: NpIconButton(
            icon: Icons.delete_outline_rounded,
            semanticLabel: a.note.isEmpty
                ? 'Remove this highlight'
                : 'Remove this highlight and its note',
            iconSize: 20,
            color: s.textMuted,
            onPressed: () => r.remove(a.id),
          ),
        ),
      ],
    );
  }
}

/// A highlight's colour as a small round sign with its own edge. Its name is
/// always near: the colour alone says nothing.
class HighlightDot extends StatelessWidget {
  const HighlightDot({
    super.key,
    required this.colour,
    this.size = 18,
    this.ticked = false,
  });
  final HighlightColour colour;
  final double size;
  final bool ticked;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: parseCssColor(colour.light),
        border: Border.all(color: parseCssColor(colour.ink), width: 2),
      ),
      child: ticked
          ? Icon(
              Icons.check_rounded,
              size: size * 0.62,
              color: parseCssColor(colour.ink),
            )
          : null,
    ),
  );
}
