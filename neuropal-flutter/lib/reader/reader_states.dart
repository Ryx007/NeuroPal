// What the page area shows when there is no page: opening, being prepared, a
// problem; and the quiet last page of a finished document.

import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../theme/np_style.dart';
import '../widgets/cover_picture.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import 'reader_session.dart';

String _percent(double part) => '${(part * 100).round()}%';

/// The page's colour at once, grey lines after a moment, a word after two
/// seconds, a way out after ten.
class OpeningPage extends StatefulWidget {
  const OpeningPage({
    super.key,
    required this.ground,
    required this.ink,
    required this.onLeave,
  });

  final Color ground;
  final Color ink;
  final VoidCallback onLeave;

  @override
  State<OpeningPage> createState() => _OpeningPageState();
}

class _OpeningPageState extends State<OpeningPage> {
  int _stage = 0;
  final List<Timer> _timers = [];

  @override
  void initState() {
    super.initState();
    for (final (i, ms) in const [140, 2000, 10000].indexed) {
      _timers.add(
        Timer(Duration(milliseconds: ms), () => setState(() => _stage = i + 1)),
      );
    }
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return ColoredBox(
      color: widget.ground,
      child: _stage == 0
          ? const SizedBox.expand()
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Stack(
                  children: [
                    ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final w in const [.62, 1, .96, .99, .7, 1, .94])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 18),
                              child: FractionallySizedBox(
                                widthFactor: w.toDouble(),
                                child: Container(
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: widget.ink.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_stage > 1)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                'Opening…',
                                style: s.fonts.body(16, widget.ink),
                              ),
                            ),
                            if (_stage > 2) ...[
                              const SizedBox(height: 16),
                              NpButton(
                                label: 'Back to the library',
                                onPressed: widget.onLeave,
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// A cover, what there is to say, and what to do.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.doc,
    required this.title,
    required this.actions,
    this.lines = const [],
  });

  final DocumentSummary doc;
  final String title;
  final List<Widget> lines;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return ColoredBox(
      color: s.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 96, child: CoverPicture(doc: doc)),
                  const SizedBox(height: 20),
                  Semantics(
                    header: true,
                    liveRegion: true,
                    child: Text(title, style: s.sectionTitle),
                  ),
                  for (final l in lines)
                    Padding(padding: const EdgeInsets.only(top: 8), child: l),
                  const SizedBox(height: 20),
                  Wrap(spacing: 10, runSpacing: 10, children: actions),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PreparingPage extends StatelessWidget {
  const PreparingPage({super.key, required this.session, required this.onLeave});
  final ReaderSession session;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.doc,
    builder: (context, doc, _) => _Notice(
      doc: doc,
      title: doc.title,
      lines: [
        Text(
          'Preparing: ${_percent(doc.ingestProgress)}',
          style: NpStyle.of(context).bodyText,
        ),
        Text(
          'It opens by itself as soon as there is text.',
          style: NpStyle.of(context).second,
        ),
      ],
      actions: [
        if (session.originals > 0)
          NpButton(
            label: 'Look at the original pages',
            onPressed: session.showOriginal,
          ),
        NpButton(
          label: 'Back to the library',
          kind: NpButtonKind.ghost,
          onPressed: onLeave,
        ),
      ],
    ),
  );
}

class ProblemPage extends StatelessWidget {
  const ProblemPage({super.key, required this.session, required this.onLeave});
  final ReaderSession session;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) => Watch(
    of: [session.problem, session.doc],
    builder: (context) {
      final problem = session.problem.value;
      if (problem == null) return const SizedBox.shrink();
      final failed = problem.kind == ProblemKind.failed;
      final missing = problem.kind == ProblemKind.missing;
      return _Notice(
        doc: session.doc.value,
        title: problem.text,
        lines: [
          if (problem.detail case final detail?)
            Text(detail, style: NpStyle.of(context).second),
        ],
        actions: [
          if (!missing)
            NpButton(
              label: failed ? 'Process again' : 'Try again',
              icon: Icons.refresh_rounded,
              onPressed: failed ? session.processAgain : session.retry,
            ),
          if (failed && session.originals > 0)
            NpButton(
              label: 'Look at the original pages',
              kind: NpButtonKind.ghost,
              onPressed: session.showOriginal,
            ),
          NpButton(
            label: 'Back to the library',
            kind: missing ? NpButtonKind.primary : NpButtonKind.ghost,
            onPressed: onLeave,
          ),
        ],
      );
    },
  );
}

/// The quiet last page.
class EndPage extends StatelessWidget {
  const EndPage({
    super.key,
    required this.session,
    required this.ground,
    required this.ink,
    required this.onStudy,
    required this.onLeave,
  });

  final ReaderSession session;
  final Color ground;
  final Color ink;
  final VoidCallback onStudy;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    return ColoredBox(
      color: ground,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'You finished “${session.doc.value.title}”.',
                      style: s.pageTitle.copyWith(color: ink),
                    ),
                  ),
                  const SizedBox(height: 28),
                  NpButton(
                    label: 'Back to the library',
                    expand: true,
                    onPressed: onLeave,
                  ),
                  for (final (label, act) in [
                    ('Study', onStudy),
                    ('Read again', session.readAgain),
                    ('Back to the last page', session.leaveEnd),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: NpPlainOn(label: label, ink: ink, onPressed: act),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A button of words on the page's own colour.
class NpPlainOn extends StatelessWidget {
  const NpPlainOn({
    super.key,
    required this.label,
    required this.ink,
    required this.onPressed,
  });
  final String label;
  final Color ink;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: ink,
      minimumSize: const Size.fromHeight(48),
    ),
    child: Text(
      label,
      style: NpStyle.of(
        context,
      ).fonts.body(16, ink, weight: FontWeight.w600),
    ),
  );
}
