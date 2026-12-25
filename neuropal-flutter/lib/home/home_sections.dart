// What Home is made of, in the order and the sizes the person chose: "S" is
// one line, "M" the usual, "L" everything. The next anchor, or Pal's
// suggestion when none is left, is the one raised panel.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../data/settings_controller.dart';
import '../day/day_models.dart';
import '../day/day_rules.dart';
import '../day/day_store.dart';
import '../library/document_facts.dart';
import '../pal/pal_avatar.dart';
import '../pal/pal_controller.dart';
import '../pal/pal_logic.dart';
import '../pal/suggestion_panel.dart';
import '../shell/page.dart';
import '../shell/places.dart';
import '../shell/toasts.dart';
import '../theme/appearance_controller.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/cover_picture.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_panel.dart';
import '../widgets/np_pressable.dart';
import '../widgets/np_tick.dart';
import 'anchor_editor.dart';
import 'anchors_page.dart';
import 'home_logic.dart';

void openAnchors(BuildContext context) => context.read<Shell>().open(
  Place.home,
  (_) => const AnchorsPage(),
);

// ---- the next anchor ------------------------------------------------------------------

class NextAnchor extends StatelessWidget {
  const NextAnchor({
    super.key,
    required this.size,
    required this.now,
    required this.quiet,
  });

  final String size;
  final DateTime now;

  /// The person is overwhelmed: one line is enough.
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final (:next, :missed) = anchorsNow([
      for (final a in store.anchors)
        if (!store.isAnchorDone(a)) a,
    ], now);

    String when(DayAnchor a) =>
        '${anchorClock(a, signal: s.isSignal)}, ${whenAnchor(minutesUntil(a, now))}';
    void done(DayAnchor a) {
      store.setAnchorDone(a.id, true);
      announce('${a.title}: done for today.');
    }

    if (size == 'S' || quiet) {
      return next == null
          ? NpRow(
              icon: Icons.event_note_rounded,
              title: 'No anchor left today',
              onTap: () => openAnchors(context),
            )
          : NpTickRow(
              title: next.title,
              subtitle: when(next),
              ticked: false,
              onTap: () => done(next),
            );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (next == null)
          SuggestionPanel(
            heading:
                '${context.read<AppearanceController>().appearance.pal.name} suggests',
            now: now,
          )
        else
          NpPanel(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(when(next), style: s.second),
                Semantics(
                  header: true,
                  child: Text(next.title, style: s.sectionTitle),
                ),
                if (next.subtitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      next.subtitle,
                      style: s.bodyText.copyWith(color: s.textMuted),
                    ),
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    NpButton(
                      label: 'Done',
                      icon: Icons.check_rounded,
                      semanticLabel: 'Done: ${next.title}',
                      onPressed: () => done(next),
                    ),
                    NpButton(
                      label: 'Edit',
                      kind: NpButtonKind.ghost,
                      semanticLabel: 'Edit ${next.title}',
                      onPressed: () => showAnchorEditor(context, next),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (missed.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Not ticked off yet', style: s.second),
          for (final a in missed.take(size == 'L' ? 5 : 1))
            NpTickRow(
              title: a.title,
              subtitle: when(a),
              ticked: false,
              onTap: () => done(a),
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: Transform.translate(
            offset: const Offset(-8, 0),
            child: NpButton(
              label: 'All anchors',
              kind: NpButtonKind.plain,
              onPressed: () => openAnchors(context),
            ),
          ),
        ),
      ],
    );
  }
}

// ---- reading on ---------------------------------------------------------------------------

class ReadingOn extends StatelessWidget {
  const ReadingOn({super.key, required this.size, required this.doc});
  final String size;
  final DocumentSummary doc;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final wpm = context.select<SettingsController, int>((v) => v.wpm);
    final line = factsOf(doc, wpm).line;
    final read = ['Read on: ${doc.title}', if (doc.author.isNotEmpty) doc.author, line].join(', ');
    final listen = NpPressable(
      onTap: () => openReader(context, doc, listen: true),
      semanticLabel: 'Listen to ${doc.title}',
      tooltip: 'Listen',
      focusRadius: 24,
      builder: (context, pressed, focused) => Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(shape: BoxShape.circle, color: s.selected),
        child: Icon(Icons.headphones_rounded, size: 24, color: s.selectedInk),
      ),
    );
    if (size == 'S') {
      return Row(
        children: [
          Expanded(
            child: NpRow(
              icon: Icons.menu_book_rounded,
              title: doc.title,
              subtitle: line,
              semanticLabel: read,
              onTap: () => openReader(context, doc),
            ),
          ),
          const SizedBox(width: 12),
          listen,
        ],
      );
    }
    return NpSection(
      title: 'Continue reading',
      first: true,
      children: [
        Row(
          children: [
            Expanded(
              child: NpPressable(
                onTap: () => openReader(context, doc),
                semanticLabel: read,
                stretch: true,
                builder: (context, pressed, focused) => Row(
                  children: [
                    SizedBox(
                      width: size == 'L' ? 104 : 76,
                      child: CoverPicture(doc: doc),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            doc.title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: s.bodyStrong,
                          ),
                          if (doc.author.isNotEmpty)
                            Text(
                              doc.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: s.second,
                            ),
                          Text(line, style: s.second.copyWith(color: s.text)),
                          const SizedBox(height: 10),
                          NpProgress(value: doc.readingProgress),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 16),
            listen,
          ],
        ),
      ],
    );
  }
}

// ---- the minimum day --------------------------------------------------------------------------

class MinimumDay extends StatefulWidget {
  const MinimumDay({super.key, required this.size});
  final String size;

  @override
  State<MinimumDay> createState() => _MinimumDayState();
}

class _MinimumDayState extends State<MinimumDay> {
  bool _editing = false;
  bool _all = false;

  void _remove(DayTask task) {
    final store = context.read<DayStore>();
    final gone = store.removeTask(task.id);
    if (gone == null) return;
    context.read<Toasts>().show(
      '“${task.title}” is off your minimum day.',
      undo: () => store.restoreTask(gone),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final tasks = store.tasks;
    final done = tasks.length - store.remainingTasks;
    final count = tasks.isEmpty
        ? 'Nothing on it yet'
        : '$done of ${tasks.length} done';
    if (widget.size == 'S' && !_all && !_editing) {
      return NpRow(
        icon: Icons.checklist_rounded,
        title: 'Minimum day',
        value: count,
        semanticLabel: 'Minimum day, $count. Show the list',
        onTap: () => setState(() => _all = true),
      );
    }
    final shown = widget.size == 'M' && !_all && !_editing
        ? tasks.take(3).toList()
        : tasks;
    return NpSection(
      title: 'Minimum day',
      first: true,
      action: NpButton(
        label: _editing ? 'Done' : 'Edit',
        kind: NpButtonKind.plain,
        semanticLabel: _editing
            ? 'Done editing your minimum day'
            : 'Edit your minimum day',
        onPressed: () => setState(() => _editing = !_editing),
      ),
      children: [
        Semantics(liveRegion: true, child: Text(count, style: s.second)),
        for (final t in shown)
          NpTickRow(
            key: ValueKey(t.id),
            title: t.title,
            subtitle: t.subtitle,
            ticked: store.isTaskDone(t),
            onTap: () => store.toggleTask(t.id),
            trailing: _editing
                ? NpIconButton(
                    icon: Icons.delete_outline_rounded,
                    semanticLabel: 'Remove ${t.title}',
                    onPressed: () => _remove(t),
                  )
                : null,
          ),
        if (shown.length < tasks.length)
          Align(
            alignment: Alignment.centerLeft,
            child: NpButton(
              label: '${tasks.length - shown.length} more',
              kind: NpButtonKind.plain,
              onPressed: () => setState(() => _all = true),
            ),
          ),
        if (_editing || tasks.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: NpQuickField(
              label: 'Something small for today',
              action: 'Add it',
              icon: Icons.add_rounded,
              max: kTitleMax,
              onSubmit: store.addTask,
            ),
          ),
      ],
    );
  }
}

// ---- company, Pal ---------------------------------------------------------------------------------

/// Pal's "Sit with me" is this app's focus timer.
class SitLine extends StatelessWidget {
  const SitLine({super.key});

  @override
  Widget build(BuildContext context) {
    final pal = context.watch<PalController>();
    final name = context.watch<AppearanceController>().appearance.pal.name;
    return ValueListenableBuilder(
      valueListenable: pal.clock,
      builder: (context, _, _) {
        final sit = pal.sit;
        final value = sit == null
            ? '10, 25 or 45 min'
            : sit.ended
            ? 'Time’s up'
            : leftLabel(sit.endsAt, pal.nowMs());
        return NpRow(
          icon: Icons.timer_outlined,
          title: 'Focus with $name',
          value: value,
          onTap: () => context.read<Shell>().goPal(PalTool.sit),
        );
      },
    );
  }
}

class PalLine extends StatelessWidget {
  const PalLine({super.key, required this.size, required this.state});
  final String size;
  final NervousState? state;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final pal = context.watch<AppearanceController>().appearance.pal;
    final says = helloFor(pal, state);
    return NpPressable(
      onTap: () => context.read<Shell>().goPal(),
      semanticLabel: '${pal.name}: $says',
      stretch: true,
      builder: (context, pressed, focused) => Row(
        children: [
          PalAvatar(pal: pal, size: size == 'S' ? 48 : 72, mood: moodFor(state)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pal.name, style: s.bodyStrong),
                Text(says, style: s.bodyText.copyWith(color: s.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
