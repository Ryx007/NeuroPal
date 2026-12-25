// "Sit with me": quiet company for 10, 25 or 45 minutes. Minutes, not
// ticking seconds; Pal asks once at halfway and offers a note at the end.
// The clock lives in PalController, so a sit goes on whatever page is open
// and when the app starts again.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../day/day_store.dart';
import '../library/document_facts.dart' show counted;
import '../shell/toasts.dart';
import '../theme/np_style.dart';
import '../theme/pal.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_fields.dart';
import '../widgets/np_panel.dart';
import '../widgets/np_tick.dart';
import '../widgets/text_limit.dart';
import 'pal_controller.dart';
import 'pal_logic.dart';
import 'pal_models.dart';

class PalSitPanel extends StatelessWidget {
  const PalSitPanel({super.key, required this.pal});
  final PalSettings pal;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PalController>();
    final sit = controller.sit;
    return switch (sit) {
      null => _Choose(pal: pal, last: controller.sitNotes.firstOrNull),
      PalSit(ended: true) => _Ended(key: ValueKey('ended ${sit.id}'), sit: sit),
      _ => _Running(key: ValueKey('running ${sit.id}'), pal: pal, sit: sit),
    };
  }
}

class _Choose extends StatefulWidget {
  const _Choose({required this.pal, required this.last});
  final PalSettings pal;
  final PalSitNote? last;

  @override
  State<_Choose> createState() => _ChooseState();
}

class _ChooseState extends State<_Choose> {
  final _label = TextEditingController();

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _start(int minutes) {
    context.read<PalController>().startSit(
      minutes: minutes,
      label: _label.text,
    );
    announce('${widget.pal.name}: ${palSay(widget.pal, 'sitStart')}');
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final last = widget.last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NpTextField(
          label: 'What are you working on?',
          hint: 'Optional',
          controller: _label,
          capitalization: TextCapitalization.sentences,
          formatters: const [TextLimit(kSitLabelMax)],
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            for (final m in kSitLengths)
              NpButton(
                label: '$m min',
                kind: NpButtonKind.ghost,
                semanticLabel: '$m min: sit with ${widget.pal.name}',
                onPressed: () => _start(m),
              ),
          ],
        ),
        if (last != null)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(
              'Last time: ${last.minutes} min'
              '${last.note.isEmpty ? '' : ', ${last.note}'}',
              style: s.second,
            ),
          ),
      ],
    );
  }
}

class _Running extends StatefulWidget {
  const _Running({super.key, required this.pal, required this.sit});
  final PalSettings pal;
  final PalSit sit;

  @override
  State<_Running> createState() => _RunningState();
}

class _RunningState extends State<_Running> {
  /// "Not really" was the answer to "Still with it?".
  bool _unsure = false;

  void _end() {
    context.read<PalController>().endSit();
    announce('${widget.pal.name}: ${palSay(widget.pal, 'sitEnd')}');
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final pal = widget.pal;
    final sit = widget.sit;
    final controller = context.read<PalController>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Not a live region: it would speak every minute.
        ValueListenableBuilder(
          valueListenable: controller.clock,
          builder: (context, _, _) {
            final now = controller.nowMs();
            final left = leftLabel(sit.endsAt, now);
            final whole = sit.endsAt - sit.startedAt;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  left,
                  semanticsLabel: '${pal.name} is sitting with you, $left',
                  style: s.pageTitle,
                ),
                Text(
                  sit.label.isEmpty
                      ? 'Just company. No task needed.'
                      : sit.label,
                  style: s.bodyText.copyWith(color: s.textMuted),
                ),
                const SizedBox(height: 12),
                NpProgress(
                  value: whole <= 0 ? 0 : (now - sit.startedAt) / whole,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        if (sit.checkIn == SitCheck.asked)
          NpPanel(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _unsure
                        ? 'That’s okay. Stop here, or keep going?'
                        : palSay(pal, 'sitCheck'),
                    style: s.bodyStrong,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    NpButton(
                      label: _unsure ? 'Keep going' : 'Still going',
                      onPressed: () => controller.answerSitCheck(
                        _unsure ? SitCheck.no : SitCheck.yes,
                      ),
                    ),
                    NpButton(
                      label: _unsure ? 'Stop here' : 'Not really',
                      kind: NpButtonKind.ghost,
                      onPressed: _unsure
                          ? _end
                          : () => setState(() => _unsure = true),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          Text(palSay(pal, 'sitStart'), style: s.bodyText),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: NpButton(
            label: 'I’m done',
            icon: Icons.check_rounded,
            kind: NpButtonKind.ghost,
            semanticLabel: 'I’m done, end it here',
            onPressed: _end,
          ),
        ),
      ],
    );
  }
}

class _Ended extends StatefulWidget {
  const _Ended({super.key, required this.sit});
  final PalSit sit;

  @override
  State<_Ended> createState() => _EndedState();
}

class _EndedState extends State<_Ended> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _close() {
    final controller = context.read<PalController>();
    if (_note.text.trim().isEmpty) return controller.clearSit();
    controller.saveSitNote(_note.text);
    context.read<Toasts>().show('Saved.');
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final sit = widget.sit;
    final store = context.watch<DayStore>();
    final task = sit.taskId == null
        ? null
        : store.tasks.where((t) => t.id == sit.taskId).firstOrNull;
    final ms = (sit.endedAt ?? sit.endsAt) - sit.startedAt;
    final minutes = sit.endReason == SitEnd.time
        ? sit.minutes
        : (ms / 60000).round().clamp(1, sit.minutes);
    final spent = counted(minutes, 'minute');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            sit.endReason != SitEnd.time
                ? '$spent. That counts.'
                : sit.label.isEmpty
                ? spent
                : '$spent on ${sit.label}',
            style: s.sectionTitle,
          ),
        ),
        if (task != null && !store.isTaskDone(task))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: NpButton(
                label: 'Tick off “${task.title}”',
                icon: Icons.check_rounded,
                kind: NpButtonKind.ghost,
                onPressed: () {
                  store.setTaskDone(task.id, true);
                  announce('Ticked off today’s list.');
                },
              ),
            ),
          ),
        const SizedBox(height: 20),
        NpTextField(
          label: 'What did you do?',
          hint: 'Optional',
          controller: _note,
          lines: 4,
          capitalization: TextCapitalization.sentences,
          formatters: const [TextLimit(kSitNoteMax)],
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: NpButton(
            label: _note.text.trim().isEmpty ? 'Close' : 'Save note',
            onPressed: _close,
          ),
        ),
      ],
    );
  }
}
