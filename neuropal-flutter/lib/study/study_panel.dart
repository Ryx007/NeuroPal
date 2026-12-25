// Study, beside or over the page: make a summary, a quiz, a cheat sheet,
// flashcards or an explanation, and use it here.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_routes.dart';
import '../ask/answer_text.dart';
import '../data/document_source.dart';
import '../data/shelf.dart';
import '../pal/pal_bits.dart';
import '../services.dart';
import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import 'quiz_text.dart';
import 'study_controller.dart';

class StudyPanel extends StatefulWidget {
  const StudyPanel({
    super.key,
    required this.id,
    required this.source,
    required this.shelf,
    required this.onCite,
    required this.sentenceHere,
  });

  final String id;
  final DocumentSource source;
  final Shelf? shelf;
  final Cite onCite;

  /// The sentence the person is at.
  final String Function() sentenceHere;

  @override
  State<StudyPanel> createState() => _StudyPanelState();
}

class _StudyPanelState extends State<StudyPanel> {
  late final StudyController _study = context.read<StudyController>();

  static const _intro = {
    StudyTool.summary:
        'Quick gives the main points, Intuitive explains in plain words, '
        'Comprehensive goes section by section.',
    StudyTool.quiz: 'Each answer stays hidden until you ask for it.',
    StudyTool.cheatSheet:
        'One page: the definitions, the results, the pitfalls, and the '
        'argument in short.',
    StudyTool.flashcards:
        'Recall the answer. “Again” brings the card back later, “Got it” '
        'puts it away.',
  };

  @override
  void initState() {
    super.initState();
    unawaited(_study.readDeck(widget.shelf, widget.id));
  }

  void _change(void Function(DocumentStudy s) edit) =>
      _study.change(widget.id, edit);

  void _make(StudyTool tool) =>
      unawaited(_study.make(widget.source, widget.shelf, widget.id, tool));

  void _explainHere() {
    final words = widget.sentenceHere();
    if (words.isEmpty) {
      announce('There is no sentence on this page.');
      return;
    }
    _study.explain(widget.source, widget.shelf, widget.id, words);
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final services = context.read<AppServices>();
    return Watch(
      of: [_study, services.backend, services.auth],
      builder: (context) {
        final doc = _study.of(widget.id);
        final tool = doc.tool;
        final work = doc.work[tool]!;
        final result = work.result;
        final deck = doc.deck;
        final made = tool == StudyTool.flashcards
            ? deck != null
            : result != null;
        final blocked = services.whyNot('Study');
        final ready =
            blocked == null &&
            !work.running &&
            (tool != StudyTool.explain || doc.passage != null);
        return ListView(
          key: ValueKey(tool),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in StudyTool.values)
                  NpChip(
                    label: t.label,
                    semanticLabel:
                        '${t.label}'
                        '${doc.work[t]!.running ? ', working' : ''}',
                    selected: t == tool,
                    onTap: () => _change((s) => s.tool = t),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            if (blocked != null) ...[
              Text(blocked, style: s.bodyText),
              const SizedBox(height: 16),
            ],
            if (tool == StudyTool.explain)
              _Passage(passage: doc.passage)
            else if (tool == StudyTool.flashcards && deck != null)
              _Cards(
                deck: deck,
                flipped: doc.flipped,
                onFlip: () => _change((s) => s.flipped = true),
                onGrade: (known) =>
                    _study.grade(widget.shelf, widget.id, known: known),
                onShuffle: () => _study.shuffle(widget.shelf, widget.id),
              )
            else if (!made)
              Text(_intro[tool]!, style: s.bodyText),
            const SizedBox(height: 16),
            ..._options(tool, doc),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (tool != StudyTool.explain || doc.passage != null)
                  NpButton(
                    label: made
                        ? 'Make a new one'
                        : work.failure?.retry ?? false
                        ? 'Try again'
                        : tool == StudyTool.explain
                        ? 'Explain'
                        : 'Make ${tool == StudyTool.flashcards ? '' : 'a '}'
                              '${tool.noun}',
                    kind: made ? NpButtonKind.ghost : NpButtonKind.primary,
                    onPressed: ready ? () => _make(tool) : null,
                  ),
                if (tool == StudyTool.explain)
                  NpButton(
                    label: 'Explain the sentence I’m at',
                    kind: doc.passage == null
                        ? NpButtonKind.primary
                        : NpButtonKind.plain,
                    onPressed: blocked == null ? _explainHere : null,
                  ),
                if (work.running)
                  NpButton(
                    label: 'Cancel',
                    icon: Icons.close_rounded,
                    kind: NpButtonKind.plain,
                    onPressed: () => _study.cancel(widget.id, tool),
                  ),
              ],
            ),
            if (work.startedAt case final since?) _Working(since: since),
            if (work.failure case final failure? when !work.running)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(failure.text, style: s.bodyText),
              ),
            if (result != null && tool != StudyTool.flashcards)
              _Result(
                tool: tool,
                result: result,
                revealed: doc.revealed,
                onCite: widget.onCite,
                onReveal: (i) => _change((s) {
                  s.revealed = s.revealed.contains(i)
                      ? s.revealed.difference({i})
                      : {...s.revealed, i};
                }),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _options(StudyTool tool, DocumentStudy doc) {
    final choices = switch (tool) {
      StudyTool.summary => [
        NpChoice(
          label: 'Depth',
          options: kDepths,
          value: doc.depth,
          onChanged: (v) => _change((s) => s.depth = v),
        ),
      ],
      StudyTool.explain => [
        NpChoice(
          label: 'Depth',
          options: kDepths,
          value: doc.explainDepth,
          onChanged: (v) => _change((s) => s.explainDepth = v),
        ),
      ],
      StudyTool.quiz => [
        NpChoice(
          label: 'Questions',
          options: const {5: '5', 10: '10', 15: '15'},
          value: doc.questions,
          onChanged: (v) => _change((s) => s.questions = v),
        ),
        NpChoice(
          label: 'Difficulty',
          options: kDifficulties,
          value: doc.difficulty,
          onChanged: (v) => _change((s) => s.difficulty = v),
        ),
      ],
      StudyTool.flashcards => [
        NpChoice(
          label: doc.deck == null
              ? 'Cards'
              : 'Cards in a new deck, which replaces this one',
          options: const {10: '10', 15: '15', 25: '25'},
          value: doc.cards,
          onChanged: (v) => _change((s) => s.cards = v),
        ),
      ],
      StudyTool.cheatSheet => const <Widget>[],
    };
    return [
      for (final c in choices)
        Padding(padding: const EdgeInsets.only(bottom: 16), child: c),
    ];
  }
}

/// Slower than this, it says that it is still going.
class _Working extends StatefulWidget {
  const _Working({required this.since});
  final DateTime since;

  @override
  State<_Working> createState() => _WorkingState();
}

class _WorkingState extends State<_Working> {
  bool _slow = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      const Duration(seconds: 25),
      () => setState(() => _slow = true),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Text(
      _slow
          ? 'Still working. Long documents take longer. It will be here when '
                'it is done, even if you close this.'
          : 'Reading the document and writing. You can keep reading or '
                'listening.',
      style: NpStyle.of(context).second,
    ),
  );
}

class _Passage extends StatelessWidget {
  const _Passage({required this.passage});
  final String? passage;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final words = passage;
    return words == null
        ? Text(
            'Select some words on the page, then More, Explain this. Or start '
            'with the sentence you are at.',
            style: s.bodyText,
          )
        : Text(
            '“$words”',
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: s.bodyText.copyWith(color: s.textMuted),
          );
  }
}

class _Result extends StatelessWidget {
  const _Result({
    required this.tool,
    required this.result,
    required this.revealed,
    required this.onCite,
    required this.onReveal,
  });

  final StudyTool tool;
  final StudyResult result;
  final Set<int> revealed;
  final Cite onCite;
  final ValueChanged<int> onReveal;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final answer = result.answer;
    final quiz = result.quiz;
    if (answer.crisis) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: PalCrisisReply(
          reply: answer.answer,
          onCalm: () => Navigator.of(context).pushNamed(AppRoutes.calm),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(result.label, style: s.second),
          const SizedBox(height: 8),
          if (quiz != null)
            _QuizView(quiz: quiz, revealed: revealed, onReveal: onReveal)
          else
            AnswerText(
              answer.answer,
              citations: answer.citations,
              onCite: onCite,
            ),
          Sources(citations: answer.citations, onCite: onCite),
          CopyButton(text: answer.answer, what: tool.noun),
        ],
      ),
    );
  }
}

class _QuizView extends StatelessWidget {
  const _QuizView({
    required this.quiz,
    required this.revealed,
    required this.onReveal,
  });
  final Quiz quiz;
  final Set<int> revealed;
  final ValueChanged<int> onReveal;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final n = quiz.items.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (quiz.intro.isNotEmpty) AnswerText(quiz.intro),
        for (final (i, q) in quiz.items.indexed)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: s.line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Question ${i + 1} of $n'
                  '${q.level == null ? '' : ', ${q.level}'}',
                  style: s.second,
                ),
                const SizedBox(height: 4),
                AnswerText(q.question),
                const SizedBox(height: 8),
                NpButton(
                  label: revealed.contains(i) ? 'Hide answer' : 'Show answer',
                  kind: NpButtonKind.ghost,
                  semanticLabel:
                      '${revealed.contains(i) ? 'Hide' : 'Show'} the answer to '
                      'question ${i + 1}',
                  onPressed: () => onReveal(i),
                ),
                if (revealed.contains(i)) ...[
                  const SizedBox(height: 12),
                  AnswerText(
                    q.answer.isEmpty
                        ? 'No answer came back for this question.'
                        : q.answer,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _Cards extends StatelessWidget {
  const _Cards({
    required this.deck,
    required this.flipped,
    required this.onFlip,
    required this.onGrade,
    required this.onShuffle,
  });

  final Deck deck;
  final bool flipped;
  final VoidCallback onFlip;
  final ValueChanged<bool> onGrade;
  final VoidCallback onShuffle;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final n = deck.cards.length;
    if (deck.queue.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('All $n recalled.', style: s.sectionTitle),
          const SizedBox(height: 12),
          NpButton(
            label: 'Shuffle and start again',
            icon: Icons.shuffle_rounded,
            onPressed: onShuffle,
          ),
        ],
      );
    }
    final card = deck.cards[deck.queue.first];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${deck.recalled} recalled, ${deck.queue.length} to go',
          style: s.second,
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          container: true,
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 160),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: s.panelSolid,
              borderRadius: BorderRadius.circular(s.radius),
              border: Border.all(color: s.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnswerText(card.front),
                if (flipped) ...[
                  Divider(height: 28, color: s.line),
                  AnswerText(card.back),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (flipped)
          Row(
            children: [
              Expanded(
                child: NpButton(
                  label: 'Again',
                  kind: NpButtonKind.ghost,
                  semanticLabel: 'Again: show this card later',
                  expand: true,
                  onPressed: () => onGrade(false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: NpButton(
                  label: 'Got it',
                  semanticLabel: 'Got it: put this card away',
                  expand: true,
                  onPressed: () => onGrade(true),
                ),
              ),
            ],
          )
        else
          NpButton(label: 'Show answer', expand: true, onPressed: onFlip),
      ],
    );
  }
}
