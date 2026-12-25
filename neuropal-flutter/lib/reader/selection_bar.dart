// What can be done with selected words, or with a highlight that was tapped:
// four colours, Note, Ask, Copy, Remove, More. It stands above the first
// line of them, else below the last; when they fill the page it is one row at
// the bottom, where the page has no text. It never lies on the words.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../ask/ask_controller.dart';
import '../platform/phone.dart';
import '../study/study_controller.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_pressable.dart';
import '../widgets/np_sheet.dart';
import 'core/reader_core.dart';
import 'panels/contents_panel.dart' show HighlightDot;
import 'reader_bars.dart';
import 'reader_session.dart';

class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.session, required this.open});

  final ReaderSession session;
  final OpenPanel open;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.selection,
    builder: (context, s, _) => s?.box == null
        ? const SizedBox.shrink()
        : _Bar(
            key: ValueKey((s!.start, s.end, s.mark)),
            selection: s,
            session: session,
            open: open,
          ),
  );
}

class _Bar extends StatefulWidget {
  const _Bar({
    super.key,
    required this.selection,
    required this.session,
    required this.open,
  });

  final ReaderSelection selection;
  final ReaderSession session;
  final OpenPanel open;

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  /// Neither above nor below the words is room for it.
  bool _tight = false;

  ReaderSession get r => widget.session;

  void _note() {
    r.onOpen?.call('note');
  }

  void _ask() {
    context.read<AskController>().quote(r.id, widget.selection.text);
    r.dropSelection();
    widget.open(ReaderPanel.ask);
  }

  void _copy() {
    unawaited(Clipboard.setData(ClipboardData(text: widget.selection.text)));
    r
      ..dropSelection()
      ..say('Copied.');
  }

  void _more() {
    final words = widget.selection.text;
    final study = context.read<StudyController>();
    unawaited(
      showNpSheet<void>(
        context,
        title: widget.selection.mark == null ? 'Selected words' : 'Highlight',
        builder: (sheet) => _MoreList(
          words: words,
          onDone: (then) {
            Navigator.of(sheet).pop();
            then();
          },
          onListen: () => r.listen(widget.selection.start),
          onExplain: () {
            r.dropSelection();
            study.explain(r.source, r.shelf, r.id, words);
            widget.open(ReaderPanel.study);
          },
          onSearch: () {
            r.dropSelection();
            unawaited(r.find(words.split(RegExp(r'\s+')).take(12).join(' ')));
            widget.open(ReaderPanel.search);
          },
          onShare: () {
            r.dropSelection();
            unawaited(const Phone().share(words));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final id = widget.selection.mark;
    final mark = id == null ? null : r.markOf(id);
    final colours = [
      for (final h in kHighlights)
        NpPressable(
          onTap: () => r.highlight(h.name),
          semanticLabel: mark == null
              ? 'Highlight in ${h.label.toLowerCase()}'
              : h.label,
          tooltip: h.label,
          selected: mark == null ? null : mark.color == h.name,
          focusRadius: 24,
          builder: (context, pressed, focused) => HighlightDot(
            colour: h,
            size: 30,
            ticked: mark?.color == h.name,
          ),
        ),
    ];
    final tools = [
      (Icons.edit_note_rounded, 'Note', _note),
      (Icons.question_answer_outlined, 'Ask', _ask),
      (Icons.copy_rounded, 'Copy', _copy),
      if (id != null)
        (Icons.delete_outline_rounded, 'Remove', () => r.remove(id)),
      (Icons.more_horiz_rounded, 'More', _more),
    ];
    final ground = BoxDecoration(
      color: s.panelSolid,
      borderRadius: BorderRadius.circular(_tight ? 0 : s.radius.clamp(4, 18)),
      border: Border.all(color: s.line),
      boxShadow: [
        BoxShadow(color: s.shadow.withValues(alpha: 0.28), blurRadius: 14),
      ],
    );
    final label = id == null ? 'Selected words' : 'Highlight';

    if (_tight) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: label,
          child: Container(
            decoration: ground,
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ...colours,
                    for (final (icon, name, act) in tools)
                      NpIconButton(
                        icon: icon,
                        semanticLabel: name,
                        onPressed: act,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return CustomSingleChildLayout(
      delegate: _BesideWords(
        words: widget.selection.box!,
        safe: MediaQuery.paddingOf(context),
        onNoRoom: () => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _tight = true);
        }),
      ),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: label,
        child: Container(
          decoration: ground,
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (mark != null && mark.note.isNotEmpty)
                NpPressable(
                  onTap: _note,
                  semanticLabel: 'Edit the note: ${mark.note}',
                  builder: (context, pressed, focused) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      mark.note,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: s.fonts.body(15, s.text),
                    ),
                  ),
                ),
              Row(mainAxisSize: MainAxisSize.min, children: colours),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (final (icon, name, act) in tools)
                    NpPressable(
                      onTap: act,
                      minSize: const Size(60, kNpTarget),
                      builder: (context, pressed, focused) => Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 21, color: s.text),
                            Text(
                              name,
                              style: s.fonts.body(13, s.text, height: 1.2),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BesideWords extends SingleChildLayoutDelegate {
  const _BesideWords({
    required this.words,
    required this.safe,
    required this.onNoRoom,
  });

  final Rect words;
  final EdgeInsets safe;
  final VoidCallback onNoRoom;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.min(420, constraints.maxWidth - 16),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final over = words.top - child.height - 10;
    // The fingers that hold the handles are below the words.
    final under = words.bottom + 34;
    final double top;
    if (over >= safe.top + 4) {
      top = over;
    } else if (under + child.height <= size.height - safe.bottom - 4) {
      top = under;
    } else {
      onNoRoom();
      return Offset(0, size.height); // out of sight for this one frame
    }
    return Offset(
      (words.center.dx - child.width / 2).clamp(
        8,
        math.max(8, size.width - child.width - 8),
      ),
      top,
    );
  }

  @override
  bool shouldRelayout(_BesideWords old) =>
      old.words != words || old.safe != safe;
}

/// The rest of it, and what other apps on the phone offer for words
/// (a dictionary, a translator).
class _MoreList extends StatefulWidget {
  const _MoreList({
    required this.words,
    required this.onDone,
    required this.onListen,
    required this.onExplain,
    required this.onSearch,
    required this.onShare,
  });

  final String words;

  /// Closes the list, then does it.
  final void Function(VoidCallback then) onDone;
  final VoidCallback onListen;
  final VoidCallback onExplain;
  final VoidCallback onSearch;
  final VoidCallback onShare;

  @override
  State<_MoreList> createState() => _MoreListState();
}

class _MoreListState extends State<_MoreList> {
  final ProcessTextService _others = DefaultProcessTextService();
  late final Future<List<ProcessTextAction>> _actions = _others
      .queryTextActions()
      .onError((_, _) => const []);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _actions,
    builder: (context, found) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        for (final (icon, name, act) in [
          (Icons.headphones_rounded, 'Read from here', widget.onListen),
          (Icons.lightbulb_outline_rounded, 'Explain this', widget.onExplain),
          (Icons.search_rounded, 'Search in this document', widget.onSearch),
          (Icons.share_outlined, 'Share', widget.onShare),
          for (final a in found.data ?? const <ProcessTextAction>[])
            (
              Icons.open_in_new_rounded,
              a.label,
              () => unawaited(
                _others.processTextAction(a.id, widget.words, true),
              ),
            ),
        ])
          NpRow(title: name, icon: icon, onTap: () => widget.onDone(act)),
      ],
    ),
  );
}
