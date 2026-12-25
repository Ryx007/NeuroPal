// "Break it down": a big task in, three to seven tiny steps out, from the
// server's AI. Without the server (offline, busy, an answer that doesn't
// work) Pal's steps from this phone take over and the panel says so; after
// six seconds it offers them without waiting.
//
// CRISIS SAFETY: the task is checked on the phone first. One that sounds
// like a crisis is never sent: Pal answers here with the careful reply, the
// help lines and the way to the calming steps. The server's own
// `crisis: true` answer is shown the same way.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../day/day_store.dart';
import '../library/document_facts.dart' show counted;
import '../shell/page.dart';
import '../theme/np_style.dart';
import '../theme/pal.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_fields.dart';
import '../widgets/text_limit.dart';
import 'crisis.dart';
import 'crisis_answer.dart';
import 'pal_controller.dart';
import 'pal_logic.dart';

class PalBreakdownPanel extends StatefulWidget {
  const PalBreakdownPanel({super.key, required this.pal, required this.onSit});

  final PalSettings pal;

  /// "Do step 1 with me" started a sit: show it.
  final VoidCallback onSit;

  @override
  State<PalBreakdownPanel> createState() => _PalBreakdownPanelState();
}

enum _Busy { no, thinking, slow }

class _PalBreakdownPanelState extends State<PalBreakdownPanel> {
  final _task = TextEditingController();
  final _field = FocusNode();
  _Busy _busy = _Busy.no;
  ({List<String> steps, OfflineReason? offline})? _result;
  String? _crisis;
  final Set<int> _added = {};

  /// Bumped by every new request (and by leaving): an older answer is
  /// dropped.
  int _request = 0;
  Timer? _patience;

  @override
  void dispose() {
    _request += 1;
    _patience?.cancel();
    _task.dispose();
    _field.dispose();
    super.dispose();
  }

  void _showCrisis(String reply) {
    _patience?.cancel();
    // The keyboard goes down so the reply and the people to call are on
    // the screen.
    _field.unfocus();
    setState(() {
      _busy = _Busy.no;
      _result = null;
      _crisis = reply;
    });
    announce(reply, now: true);
  }

  void _show(List<String> steps, OfflineReason? offline) {
    _patience?.cancel();
    setState(() {
      _busy = _Busy.no;
      _crisis = null;
      _result = (steps: steps, offline: offline);
      _added.clear();
    });
    announce('${counted(steps.length, 'small step')}. ${offline?.note ?? ''}');
  }

  Future<void> _run() async {
    final task = _task.text.trim();
    if (task.isEmpty || _busy != _Busy.no) return;
    if (looksLikeCrisis(task)) return _showCrisis(kCrisisReply);
    final mine = ++_request;
    setState(() {
      _busy = _Busy.thinking;
      _result = null;
      _crisis = null;
    });
    announce('Thinking…');
    _patience = Timer(const Duration(seconds: 6), () {
      setState(() => _busy = _Busy.slow);
      announce('Still thinking. Quick steps are ready if you’d rather not wait.');
    });
    final r = await context.read<PalController>().api.breakdown(task);
    if (!mounted || mine != _request) return;
    r.crisis ? _showCrisis(r.reply ?? kCrisisReply) : _show(r.steps, r.offline);
  }

  /// The steps from this phone, instead of waiting for the server.
  void _quick() {
    _request += 1;
    final task = _task.text.trim();
    looksLikeCrisis(task)
        ? _showCrisis(kCrisisReply)
        : _show(localBreakdown(task), OfflineReason.quick);
  }

  void _add(int i, String step) {
    // Steps are cut to a task title's length already.
    final store = context.read<DayStore>();
    final there = store.tasks.any((t) => t.title == step);
    if (!there && !store.addTask(step)) return;
    setState(() => _added.add(i));
    announce(
      there ? 'It was on your minimum day already.' : 'On your minimum day.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final result = _result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NpTextField(
          label: 'The task',
          hint: 'Write the intro of my thesis',
          controller: _task,
          focusNode: _field,
          capitalization: TextCapitalization.sentences,
          action: TextInputAction.go,
          formatters: const [TextLimit(kTaskMaxChars)],
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => unawaited(_run()),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            NpButton(
              label: _busy == _Busy.no ? 'Break it down' : 'Thinking…',
              onPressed: _busy != _Busy.no || _task.text.trim().isEmpty
                  ? null
                  : () => unawaited(_run()),
            ),
            if (_busy == _Busy.slow)
              NpButton(
                label: 'Quick steps now',
                kind: NpButtonKind.ghost,
                onPressed: _quick,
              ),
          ],
        ),
        if (_crisis != null)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: CrisisAnswer(reply: _crisis),
          ),
        if (result != null)
          NpSection(
            title: counted(result.steps.length, 'small step'),
            children: [
              if (result.offline != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(result.offline!.note, style: s.second),
                ),
              for (final (i, step) in result.steps.indexed)
                _Step(
                  number: i + 1,
                  step: step,
                  added: _added.contains(i),
                  onAdd: () => _add(i, step),
                ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: NpButton(
                  label: 'Do step 1 with me',
                  kind: NpButtonKind.ghost,
                  semanticLabel:
                      'Do step 1 with me: ${result.steps.first}, for 10 minutes',
                  onPressed: () {
                    context.read<PalController>().startSit(
                      minutes: 10,
                      label: result.steps.first,
                    );
                    widget.onSit();
                  },
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.step,
    required this.added,
    required this.onAdd,
  });

  final int number;
  final String step;
  final bool added;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: s.line))),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 28),
                    child: Text('$number', style: s.second),
                  ),
                  Expanded(child: Text(step, style: s.bodyText)),
                ],
              ),
            ),
          ),
          NpIconButton(
            icon: added ? Icons.check_rounded : Icons.playlist_add_rounded,
            semanticLabel: added
                ? '“$step” is on your minimum day'
                : 'Put “$step” on your minimum day',
            onPressed: added ? null : onAdd,
          ),
        ],
      ),
    );
  }
}
