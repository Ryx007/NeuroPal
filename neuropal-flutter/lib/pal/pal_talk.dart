// "Talk": a plain conversation. The last messages show; the field stays under
// them (pal_screen.dart puts it there).
//
// CRISIS SAFETY: every message is checked on the phone first. One that
// sounds like a crisis is never sent: it is answered here with the careful
// reply, people to call and the way to the calming steps, and a screen
// reader hears it at once. The server's own crisis answer is shown the same
// way. The check can miss things, and the page says so.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../day/day_models.dart';
import '../day/day_store.dart';
import '../home/home_logic.dart' show checkinToday;
import '../shell/places.dart';
import '../shell/toasts.dart';
import '../theme/np_style.dart';
import '../theme/pal.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_sheet.dart';
import '../widgets/text_limit.dart';
import 'crisis.dart';
import 'crisis_answer.dart';
import 'pal_controller.dart';
import 'pal_logic.dart';
import 'pal_models.dart';

class PalTalkPanel extends StatefulWidget {
  const PalTalkPanel({super.key, required this.pal});
  final PalSettings pal;

  @override
  State<PalTalkPanel> createState() => _PalTalkPanelState();
}

class _PalTalkPanelState extends State<PalTalkPanel> {
  final _last = GlobalKey();
  int _seen = -1;

  /// The newest message from its beginning: a long answer, and the help
  /// under a careful one, is read from the top.
  void _toLast() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final last = _last.currentContext;
    if (last != null && last.mounted) {
      unawaited(Scrollable.ensureVisible(last));
    }
  });

  Future<void> _clear() async {
    final controller = context.read<PalController>();
    final toasts = context.read<Toasts>();
    final sure = await showNpSheet<bool>(
      context,
      title: 'Clear the chat?',
      builder: (sheet) {
        final s = NpStyle.of(sheet);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'It goes from this phone and from your server.',
                style: s.bodyText,
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  NpButton(
                    label: 'Clear it',
                    onPressed: () => Navigator.of(sheet).pop(true),
                  ),
                  NpButton(
                    label: 'Keep it',
                    kind: NpButtonKind.ghost,
                    onPressed: () => Navigator.of(sheet).pop(),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    if (sure != true) return;
    final everywhere = await controller.clearChat();
    toasts.show(
      everywhere
          ? 'The chat is cleared.'
          : 'Cleared on this phone. Your server’s copy stays until it can be '
                'reached.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final pal = widget.pal;
    final controller = context.watch<PalController>();
    final chat = controller.chat;
    final shown = chat.length > kChatShown
        ? chat.sublist(chat.length - kChatShown)
        : chat;
    if (chat.length != _seen) {
      if (chat.isNotEmpty) _toLast();
      _seen = chat.length;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in shown)
          Padding(
            key: identical(m, shown.last) ? _last : null,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: _Message(item: m, pal: pal),
          ),
        if (controller.sending)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text('${pal.name} is thinking…', style: s.second),
          ),
        Text(
          'Your messages and today’s plan go to the AI service your server '
          'uses. If a message sounds like a crisis, it stays on this phone. '
          'The check can miss things.',
          style: s.second,
        ),
        if (chat.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: Transform.translate(
              offset: const Offset(-8, 0),
              child: NpButton(
                label: 'Clear the chat',
                kind: NpButtonKind.plain,
                onPressed: () => unawaited(_clear()),
              ),
            ),
          ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.item, required this.pal});
  final PalChatItem item;
  final PalSettings pal;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    if (item.crisis) return CrisisAnswer(reply: item.text);
    // The server's words are words, never markup.
    if (item.fromPal) {
      return Padding(
        padding: const EdgeInsets.only(right: 24),
        child: Text(
          item.text,
          semanticsLabel: '${pal.name}: ${item.text}',
          style: s.bodyText,
        ),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(left: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: s.selected,
          borderRadius: BorderRadius.circular(s.isSignal ? s.radiusMedium : 20),
        ),
        child: Text(
          item.text,
          semanticsLabel: 'You: ${item.text}',
          style: s.bodyText.copyWith(color: s.selectedInk),
        ),
      ),
    );
  }
}

/// What one writes to Pal, and while overwhelmed the way to the calming
/// steps right above it.
class PalTalkField extends StatefulWidget {
  const PalTalkField({super.key, required this.pal});
  final PalSettings pal;

  @override
  State<PalTalkField> createState() => _PalTalkFieldState();
}

class _PalTalkFieldState extends State<PalTalkField> {
  final _draft = TextEditingController();
  final _field = FocusNode();

  @override
  void dispose() {
    _draft.dispose();
    _field.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final controller = context.read<PalController>();
    final text = _draft.text.trim();
    if (text.isEmpty || controller.sending) return;
    final pal = widget.pal;
    final store = context.read<DayStore>();
    _draft.clear();
    setState(() {});
    if (!looksLikeCrisis(text)) announce('${pal.name} is thinking…');
    final reply = await controller.sendChat(
      text,
      context: chatContext(
        state: checkinToday(store.checkins, store.now())?.state,
        now: store.now(),
        today: store.today,
        anchors: store.anchors,
        tasks: store.tasks,
        pal: pal,
      ),
    );
    // Gone meanwhile: nothing speaks over what came next.
    if (!mounted || reply == null) return;
    announce('${pal.name}: ${reply.text}', now: reply.crisis);
    // The keyboard goes down so the careful reply and the people to call
    // have the whole page.
    reply.crisis ? _field.unfocus() : _field.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final store = context.watch<DayStore>();
    final controller = context.watch<PalController>();
    final red =
        checkinToday(store.checkins, store.now())?.state == NervousState.red;
    final empty = _draft.text.trim().isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (red && controller.chat.lastOrNull?.crisis != true)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: NpButton(
                label: 'Open the calming steps',
                icon: Icons.spa_rounded,
                kind: NpButtonKind.ghost,
                calm: true,
                onPressed: () => openCalm(context),
              ),
            ),
          ),
        Semantics(
          label: 'Write to ${widget.pal.name}',
          child: TextField(
            controller: _draft,
            focusNode: _field,
            inputFormatters: const [TextLimit(kMessageMaxChars)],
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.send,
            style: s.bodyText,
            decoration: InputDecoration(
              hint: ExcludeSemantics(
                child: Text('Write to ${widget.pal.name}'),
              ),
              suffixIcon: IconButton(
                icon: const Icon(Icons.send_rounded),
                tooltip: 'Send',
                color: s.accentText,
                onPressed: empty || controller.sending
                    ? null
                    : () => unawaited(_send()),
              ),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => unawaited(_send()),
          ),
        ),
      ],
    );
  }
}
