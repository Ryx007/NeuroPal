// Ask, beside or over the page: questions, answers from the document, and the
// passages they come from; a tap on one goes there.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_routes.dart';
import '../data/document_source.dart';
import '../pal/pal_bits.dart';
import '../services.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import 'answer_text.dart';
import 'ask_controller.dart';

class AskPanel extends StatefulWidget {
  const AskPanel({
    super.key,
    required this.id,
    required this.source,
    required this.onCite,
  });

  /// The document's id.
  final String id;
  final DocumentSource source;
  final Cite onCite;

  @override
  State<AskPanel> createState() => _AskPanelState();
}

class _AskPanelState extends State<AskPanel> {
  late final AskController _ask = context.read<AskController>();
  late final TextEditingController _input = TextEditingController(
    text: _ask.of(widget.id).draft,
  );
  final ScrollController _scroll = ScrollController();
  int _shown = 0;

  static const _starters = [
    'What is the main result?',
    'Explain the key equation in plain words.',
    'What does this rely on?',
  ];

  @override
  void initState() {
    super.initState();
    if (context.read<AppServices>().whyNot('Ask') == null) {
      Future.microtask(() => _ask.loadHistory(widget.source, widget.id));
    }
  }

  @override
  void dispose() {
    _ask.of(widget.id).draft = _input.text;
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send([String? text]) {
    if (_ask.send(widget.source, widget.id, text ?? _input.text)) {
      _input.clear();
    }
  }

  /// The newest at the bottom, in view.
  void _follow(int count) {
    if (count == _shown) return;
    _shown = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final services = context.read<AppServices>();
    return Watch(
      of: [_ask, services.backend, services.auth],
      builder: (context) {
        final t = _ask.of(widget.id);
        final blocked = services.whyNot('Ask');
        _follow(t.messages.length + (t.waiting ? 1 : 0));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                children: [
                  if (blocked != null) Text(blocked, style: s.bodyText),
                  if (t.messages.isEmpty && blocked == null) ...[
                    Text(
                      'Answers come from this document and say where they '
                      'were found.',
                      style: s.bodyText,
                    ),
                    const SizedBox(height: 16),
                    for (final q in _starters)
                      NpRow(title: q, onTap: () => _send(q)),
                    if (t.historyLoading)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          'Loading earlier questions…',
                          style: s.second,
                        ),
                      ),
                  ],
                  if (t.historyError case final why?)
                    _Problem(
                      text: 'Earlier questions couldn’t be loaded. $why',
                      onAgain: () => _ask.loadHistory(
                        widget.source,
                        widget.id,
                        again: true,
                      ),
                    ),
                  for (final m in t.messages)
                    if (m.isQuestion)
                      _Question(
                        message: m,
                        onAgain: t.waiting
                            ? null
                            : () => _ask.again(widget.source, widget.id, m),
                      )
                    else
                      _Answer(message: m, onCite: widget.onCite),
                  if (t.waiting)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text('Reading the document…', style: s.second),
                    ),
                ],
              ),
            ),
            if (t.quote case final quote?)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '“$quote”',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: s.second,
                      ),
                    ),
                    NpIconButton(
                      icon: Icons.close_rounded,
                      iconSize: 18,
                      semanticLabel: 'Ask without these words',
                      onPressed: () => _ask.quote(widget.id, null),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: blocked == null,
                      minLines: 1,
                      maxLines: 6,
                      maxLength: 2000,
                      textInputAction: TextInputAction.send,
                      textCapitalization: TextCapitalization.sentences,
                      onSubmitted: (_) => _send(),
                      style: s.bodyText,
                      decoration: InputDecoration(
                        labelText: t.quote == null
                            ? 'Your question'
                            : 'What about these words?',
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: NpIconButton(
                      icon: Icons.send_rounded,
                      semanticLabel: 'Ask',
                      color: s.accentText,
                      onPressed: t.waiting || blocked != null ? null : _send,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({required this.message, required this.onAgain});
  final AskMessage message;
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 20, left: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: s.selected,
            borderRadius: BorderRadius.circular(s.radiusMedium.clamp(0, 18)),
          ),
          child: Semantics(
            label: 'You asked:',
            child: Text(
              message.text,
              style: s.bodyText.copyWith(color: s.selectedInk),
            ),
          ),
        ),
        if (message.error case final why?)
          _Problem(text: 'Not answered. $why', onAgain: onAgain),
      ],
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.text, required this.onAgain});
  final String text;
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: NpStyle.of(context).bodyText),
        const SizedBox(height: 10),
        NpButton(
          label: 'Try again',
          icon: Icons.refresh_rounded,
          kind: NpButtonKind.ghost,
          onPressed: onAgain,
        ),
      ],
    ),
  );
}

class _Answer extends StatelessWidget {
  const _Answer({required this.message, required this.onCite});
  final AskMessage message;
  final Cite onCite;

  @override
  Widget build(BuildContext context) {
    final answer = message.answer!;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnswerText(
            answer.answer.trim().isEmpty
                ? 'No answer came back. Try asking it another way.'
                : answer.answer,
            citations: answer.citations,
            onCite: onCite,
          ),
          if (answer.crisis)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: PalCrisisReply(
                reply: answer.answer,
                showReply: false,
                onCalm: () => Navigator.of(context).pushNamed(AppRoutes.calm),
              ),
            )
          else ...[
            Sources(citations: answer.citations, onCite: onCite),
            CopyButton(text: answer.answer, what: 'answer'),
          ],
        ],
      ),
    );
  }
}
