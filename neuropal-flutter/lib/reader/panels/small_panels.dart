// The small panels: More, search, go to page, speed, sleep timer, voice, a
// note, catch me up, about this document.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../library/document_facts.dart' show documentKind;
import '../../pal/crisis.dart';
import '../../shell/places.dart';
import '../../settings/voice_settings.dart';
import '../../theme/np_style.dart';
import '../../widgets/np_buttons.dart';
import '../../widgets/np_controls.dart';
import '../../widgets/np_pressable.dart';
import '../books.dart';
import '../core/reader_core.dart';
import '../reader_bars.dart';
import '../reader_session.dart';

const EdgeInsets _pad = EdgeInsets.fromLTRB(20, 4, 20, 20);

// ---- More -------------------------------------------------------------------------------

class MorePanel extends StatelessWidget {
  const MorePanel({
    super.key,
    required this.session,
    required this.open,
    required this.onCalm,
    required this.onDone,
  });

  final ReaderSession session;
  final OpenPanel open;
  final VoidCallback onCalm;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final text = session.book.value != null;
    final shown = session.original.value != null;
    return ListView(
      shrinkWrap: true,
      padding: _pad,
      children: [
        if (session.canCatchUp)
          NpRow(
            title: 'Catch me up',
            icon: Icons.history_rounded,
            onTap: () => open(ReaderPanel.recap),
          ),
        if (text) ...[
          NpRow(
            title: 'Ask about this document',
            icon: Icons.question_answer_outlined,
            onTap: () => open(ReaderPanel.ask),
          ),
          NpRow(
            title: 'Study',
            icon: Icons.school_outlined,
            onTap: () => open(ReaderPanel.study),
          ),
        ],
        if (session.originals > 0 && (text || !shown))
          NpRow(
            title: shown ? 'Flowing text' : 'Original pages',
            icon: shown ? Icons.notes_rounded : Icons.auto_stories_outlined,
            onTap: () {
              onDone();
              shown ? session.hideOriginal() : session.showOriginal();
            },
          ),
        if (text)
          NpRow(
            title: 'Go to page…',
            icon: Icons.tag_rounded,
            onTap: () => open(ReaderPanel.goTo),
          ),
        NpRow(
          title: 'About this document',
          icon: Icons.info_outline_rounded,
          onTap: () => open(ReaderPanel.about),
        ),
        NpRow(
          title: 'Calm',
          leading: Icon(Icons.spa_outlined, size: 22, color: s.calm),
          line: false,
          onTap: onCalm,
        ),
      ],
    );
  }
}

// ---- search ------------------------------------------------------------------------------

class SearchPanel extends StatefulWidget {
  const SearchPanel({super.key, required this.session, required this.onGo});
  final ReaderSession session;
  final VoidCallback onGo;

  @override
  State<SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends State<SearchPanel> {
  late final TextEditingController _text = TextEditingController(
    text: widget.session.search.value.query,
  );

  /// The list opens again near the hit that was gone to.
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: math.max(0, widget.session.search.value.at - 1) * 84,
  );
  Timer? _soon;

  @override
  void dispose() {
    _soon?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _typed(String q) {
    _soon?.cancel();
    // A book is searched by the server: not at every letter.
    _soon = Timer(
      Duration(milliseconds: widget.session.doc.value.isEpub ? 500 : 250),
      () => unawaited(widget.session.find(q)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final r = widget.session;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: TextField(
            controller: _text,
            autofocus: r.search.value.hits == null,
            textInputAction: TextInputAction.search,
            autocorrect: false,
            style: s.bodyText,
            decoration: const InputDecoration(
              labelText: 'Words to look for',
              prefixIcon: Icon(Icons.search_rounded),
            ),
            onChanged: _typed,
            onSubmitted: (q) {
              _soon?.cancel();
              unawaited(r.find(q));
            },
          ),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: r.search,
            builder: (context, now, _) {
              final hits = now.hits;
              final error = now.error;
              if (error != null) return NpMessage(text: error);
              if (hits == null) {
                return now.busy
                    ? const NpMessage(text: 'Searching…')
                    : const SizedBox.shrink();
              }
              if (hits.isEmpty) {
                // Someone who types that they want to die isn't looking for
                // a word.
                return looksLikeOwnCrisis(now.query)
                    ? NpMessage(
                        text: 'You don’t have to be alone with this.',
                        actions: [
                          NpButton(
                            label: 'Calm, and people to call',
                            calm: true,
                            onPressed: () => openCalm(context),
                          ),
                        ],
                      )
                    : NpMessage(text: 'Nothing found for “${now.query}”.');
              }
              final n = hits.length;
              return ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                itemCount: n + 1,
                itemBuilder: (context, i) => i == 0
                    ? Text(
                        '$n${now.more ? ' or more' : ''} '
                        '${n == 1 ? 'result' : 'results'}',
                        style: s.second,
                      )
                    : _hit(hits[i - 1], now.at == i - 1, () {
                        r.openHit(i - 1);
                        widget.onGo();
                      }),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _hit(SearchHit hit, bool selected, VoidCallback onTap) {
    final s = NpStyle.of(context);
    final ink = selected ? s.selectedInk : s.text;
    final book = widget.session.book.value;
    final chapter = book?.chapterTitle(hit.start) ?? '';
    final page = 'Page ${book?.pageAt(hit.start) ?? ''}';
    return NpPressable(
      onTap: onTap,
      selected: selected ? true : null,
      stretch: true,
      builder: (context, pressed, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected || pressed ? s.selected : null,
          borderRadius: selected ? BorderRadius.circular(s.radiusMedium) : null,
          border: selected ? null : Border(bottom: BorderSide(color: s.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                style: s.bodyText.copyWith(color: ink),
                children: [
                  TextSpan(text: '${hit.before} '),
                  TextSpan(
                    text: hit.match,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: ' ${hit.after}'),
                ],
              ),
            ),
            Text(
              chapter.isEmpty ? page : '$page, $chapter',
              style: s.second.copyWith(color: selected ? ink : null),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- go to page ----------------------------------------------------------------------------

class GoToPanel extends StatefulWidget {
  const GoToPanel({super.key, required this.session, required this.onGo});
  final ReaderSession session;
  final VoidCallback onGo;

  @override
  State<GoToPanel> createState() => _GoToPanelState();
}

class _GoToPanelState extends State<GoToPanel> {
  final TextEditingController _page = TextEditingController();
  String? _problem;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _go() {
    if (widget.session.goToPage(_page.text)) {
      widget.onGo();
      return;
    }
    final pages = widget.session.book.value?.pages;
    if (pages == null) return;
    final first = pages.real ? pages.anchors.first.label : '1';
    setState(() => _problem = 'This document has pages $first–${pages.last}.');
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: _pad,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _page,
            autofocus: true,
            // "xiv" is a page, too.
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.go,
            autocorrect: false,
            style: NpStyle.of(context).bodyText,
            decoration: InputDecoration(
              labelText: 'Page, as printed',
              errorText: _problem,
              errorMaxLines: 3,
            ),
            onChanged: (_) {
              if (_problem != null) setState(() => _problem = null);
            },
            onSubmitted: (_) => _go(),
          ),
        ),
        const SizedBox(width: 12),
        NpButton(label: 'Go', onPressed: _go, minHeight: 56),
      ],
    ),
  );
}

// ---- the voice -------------------------------------------------------------------------------

class SpeedPanel extends StatelessWidget {
  const SpeedPanel({super.key, required this.session});
  final ReaderSession session;

  @override
  Widget build(BuildContext context) {
    final settings = session.services.settings;
    return SingleChildScrollView(
      padding: _pad,
      child: SpeedSettings(settings: settings),
    );
  }
}

class SleepPanel extends StatelessWidget {
  const SleepPanel({super.key, required this.session, required this.onDone});
  final ReaderSession session;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: _pad,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NpChoice<Sleep?>(
          label: 'Stop reading after',
          options: {
            null: 'Off',
            for (final m in const [5, 10, 15, 25])
              (kind: SleepKind.time, minutes: m): '$m minutes',
            if (session.book.value?.hasChapters ?? false)
              (kind: SleepKind.chapter, minutes: 0): 'End of chapter',
          },
          value: session.voice.value.sleep,
          onChanged: (v) {
            session.setSleep(v);
            onDone();
          },
        ),
        const SizedBox(height: 16),
        Text(
          'The voice finishes its sentence first.',
          style: NpStyle.of(context).second,
        ),
      ],
    ),
  );
}

class VoicePanel extends StatelessWidget {
  const VoicePanel({super.key, required this.session, required this.onDone});
  final ReaderSession session;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => ListView(
    padding: _pad,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: NpButton(
          label: 'Stop listening',
          icon: Icons.stop_rounded,
          kind: NpButtonKind.ghost,
          onPressed: () {
            onDone();
            session.stopVoice();
          },
        ),
      ),
      // (With a screen reader two taps are its own: Read from here is in the
      // selection's menu.)
      if (!MediaQuery.accessibleNavigationOf(context)) ...[
        const SizedBox(height: 12),
        Text(
          'Tap a word twice to hear it from there.',
          style: NpStyle.of(context).second,
        ),
      ],
      const SizedBox(height: 20),
      VoiceSettings(
        services: session.services,
        lang: session.book.value?.lang ?? 'en',
      ),
    ],
  );
}

// ---- a note ------------------------------------------------------------------------------------

class NotePanel extends StatefulWidget {
  const NotePanel({
    super.key,
    required this.session,
    required this.mark,
    required this.onDone,
  });

  final ReaderSession session;

  /// The highlight's id.
  final String mark;
  final VoidCallback onDone;

  @override
  State<NotePanel> createState() => _NotePanelState();
}

class _NotePanelState extends State<NotePanel> {
  late final Annotation? _mark = widget.session.markOf(widget.mark);
  late final TextEditingController _note = TextEditingController(
    text: _mark?.note ?? '',
  );
  bool _removed = false;
  Timer? _soon;

  // Kept while typing, and at once when the app goes to the background.
  void _save() {
    _soon?.cancel();
    if (!_removed) widget.session.saveNote(widget.mark, _note.text);
  }

  @override
  void initState() {
    super.initState();
    widget.session.draft = _save;
    _note.addListener(() {
      _soon?.cancel();
      _soon = Timer(const Duration(milliseconds: 800), _save);
    });
  }

  @override
  void dispose() {
    _soon?.cancel();
    if (widget.session.draft == _save) widget.session.draft = null;
    // Closed with Back or beside it: what was written stays all the same.
    if (!_removed) {
      final note = _note.text;
      final session = widget.session;
      scheduleMicrotask(() => session.saveNote(widget.mark, note));
    }
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return ListView(
      shrinkWrap: true,
      padding: _pad,
      children: [
        if (_mark != null)
          Text(
            '“${_mark.excerpt}”',
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: s.second,
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          autofocus: true,
          minLines: 3,
          maxLines: 10,
          maxLength: kMaxNote,
          textCapitalization: TextCapitalization.sentences,
          style: s.bodyText,
          decoration: const InputDecoration(
            labelText: 'Your note',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            NpButton(label: 'Save', onPressed: widget.onDone),
            NpButton(
              label: 'Remove highlight',
              kind: NpButtonKind.plain,
              onPressed: () {
                _removed = true;
                widget.onDone();
                widget.session.remove(widget.mark);
              },
            ),
          ],
        ),
      ],
    );
  }
}

// ---- catch me up --------------------------------------------------------------------------------

class RecapPanel extends StatefulWidget {
  const RecapPanel({super.key, required this.session, required this.onGo});
  final ReaderSession session;
  final VoidCallback onGo;

  @override
  State<RecapPanel> createState() => _RecapPanelState();
}

class _RecapPanelState extends State<RecapPanel> {
  @override
  void initState() {
    super.initState();
    scheduleMicrotask(() => unawaited(widget.session.catchUp()));
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return ValueListenableBuilder(
      valueListenable: widget.session.recap,
      builder: (context, now, _) {
        final recap = now.recap;
        final note = now.note;
        return ListView(
          padding: _pad,
          children: [
            if (now.busy)
              Text('Looking at what you have read…', style: s.bodyText),
            if (note != null) Text(note, style: s.bodyText),
            if (recap != null) ...[
              if (recap.where.isNotEmpty)
                Text(recap.where, style: s.bodyStrong),
              for (final p in recap.points)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(child: Text('•  ', style: s.bodyText)),
                      Expanded(child: Text(p, style: s.bodyText)),
                    ],
                  ),
                ),
              if (recap.terms.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('Words to remember', style: s.sectionTitle),
                for (final t in recap.terms)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text.rich(
                      TextSpan(
                        style: s.bodyText,
                        children: [
                          TextSpan(text: '${t.term}: ', style: s.bodyStrong),
                          TextSpan(text: t.meaning),
                        ],
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 16),
              Text(
                'Made from what comes before this page, and nothing after it.',
                style: s.second,
              ),
            ],
            if (now.lastWords.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Just before this page', style: s.sectionTitle),
              const SizedBox(height: 8),
              Text(now.lastWords, style: s.bodyText),
            ],
            if (now.marks.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Your latest highlights', style: s.sectionTitle),
              for (final a in now.marks)
                NpRow(
                  title: a.excerpt,
                  subtitle: a.note.isEmpty ? null : a.note,
                  onTap: () {
                    widget.session.go(a.wordStart);
                    widget.onGo();
                  },
                ),
            ],
          ],
        );
      },
    );
  }
}

// ---- about ------------------------------------------------------------------------------------------

class AboutPanel extends StatelessWidget {
  const AboutPanel({super.key, required this.session});
  final ReaderSession session;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final doc = session.doc.value;
    final book = session.book.value;
    final words = book?.timeline.total ?? doc.wordCount;
    final author = book?.author ?? doc.author;
    return ListView(
      shrinkWrap: true,
      padding: _pad,
      children: [
        Text(doc.title, style: s.sectionTitle),
        if (author.isNotEmpty) Text(author, style: s.second),
        const SizedBox(height: 12),
        NpRow(title: 'Kind', value: documentKind(doc.type)),
        if (book != null) NpRow(title: 'Pages', value: book.pages.last),
        if (words != null)
          NpRow(
            title: 'To listen to all of it',
            value: durationText(words, session.services.settings.wpm),
          ),
        if (book != null)
          NpRow(
            title: 'Read so far',
            value: '${book.timeline.percentOf(session.position.value)}%',
          ),
        FutureBuilder(
          future: session.shelf?.document(session.id),
          builder: (context, saved) => NpRow(
            title: 'Without a connection',
            value: saved.data?.complete ?? false
                ? 'On this device'
                : 'Not on this device yet',
            line: false,
          ),
        ),
      ],
    );
  }
}
