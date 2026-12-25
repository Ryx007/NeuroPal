// One document, as a cover or as a row. A tap opens it; press and hold, or
// ⋯, shows what else can be done. While several are being chosen, a tap ticks
// it.

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../theme/np_style.dart';
import '../widgets/cover_picture.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_pressable.dart';
import '../widgets/np_tick.dart';
import 'document_facts.dart';

class DocumentItem extends StatelessWidget {
  const DocumentItem({
    super.key,
    required this.doc,
    required this.wpm,
    required this.asCover,
    required this.pinned,
    required this.onOpen,
    required this.onMenu,
    required this.onRetry,
    this.chosen,
  });

  final DocumentSummary doc;
  final int wpm;
  final bool asCover;

  /// The person asked to keep it on this phone.
  final bool pinned;
  final VoidCallback onOpen;
  final VoidCallback onMenu;
  final VoidCallback onRetry;

  /// Several are being chosen, and this is one of them (or not); else null.
  final bool? chosen;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final facts = factsOf(doc, wpm);
    final choosing = chosen != null;
    final author = doc.author;
    final dimmed = doc.isProcessing || doc.isFailed;
    final spoken = [
      doc.title,
      if (author.isNotEmpty) author,
      facts.failed ?? facts.line,
    ].join(', ');

    final cover = Stack(
      children: [
        Opacity(opacity: dimmed ? 0.45 : 1, child: CoverPicture(doc: doc)),
        if (choosing)
          Positioned(top: 6, left: 6, child: _Chosen(on: chosen!)),
      ],
    );
    final title = Text(
      doc.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: s.fonts.body(15, s.text, weight: FontWeight.w600, height: 1.35),
    );
    final by = author.isEmpty
        ? null
        : Text(
            author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: s.second,
          );
    final line = Row(
      children: [
        if (doc.isFinished) ...[
          Icon(Icons.check_rounded, size: 17, color: s.text),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Text(
            facts.failed ?? facts.line,
            maxLines: facts.failed == null ? 1 : 5,
            overflow: TextOverflow.ellipsis,
            style: s.second.copyWith(color: s.text),
          ),
        ),
        if (pinned)
          Icon(Icons.offline_pin_outlined, size: 18, color: s.textMuted),
      ],
    );
    final more = choosing
        ? const SizedBox(width: 12, height: kNpTarget)
        : NpIconButton(
            icon: Icons.more_vert_rounded,
            iconSize: 20,
            color: s.textMuted,
            semanticLabel: 'More: ${doc.title}',
            onPressed: onMenu,
          );

    Widget press(Widget child) => Semantics(
      checked: chosen,
      child: NpPressable(
        onTap: onOpen,
        onLongPress: choosing ? null : onMenu,
        semanticLabel: spoken,
        stretch: true,
        builder: (context, pressed, focused) =>
            Opacity(opacity: pressed ? 0.8 : 1, child: child),
      ),
    );

    final retry = NpButton(
      label: 'Try again',
      icon: Icons.refresh_rounded,
      kind: NpButtonKind.ghost,
      semanticLabel: 'Try again: ${doc.title}',
      onPressed: onRetry,
    );

    if (asCover) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          press(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cover,
                const SizedBox(height: 8),
                if (doc.readingProgress > 0 && !doc.isFinished)
                  NpProgress(value: doc.readingProgress)
                else
                  const SizedBox(height: 4),
                const SizedBox(height: 8),
                title,
                ?by,
              ],
            ),
          ),
          Row(children: [Expanded(child: ExcludeSemantics(child: line)), more]),
          if (doc.isFailed && !choosing) retry,
        ],
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: chosen ?? false ? s.selected : null,
        border: Border(bottom: BorderSide(color: s.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: press(
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    SizedBox(width: 46, child: cover),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, ?by, line],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (doc.isFailed && !choosing)
            NpIconButton(
              icon: Icons.refresh_rounded,
              semanticLabel: 'Try again: ${doc.title}',
              onPressed: onRetry,
            ),
          more,
        ],
      ),
    );
  }
}

/// A tick in the corner of the cover: a shape, not only a colour.
class _Chosen extends StatelessWidget {
  const _Chosen({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? s.accentFill : s.surface,
        border: Border.all(color: on ? s.accentFill : s.control, width: 2),
      ),
      child: on
          ? Icon(Icons.check_rounded, size: 18, color: s.accentInk)
          : null,
    );
  }
}
