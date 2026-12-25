// The library: going on where one stopped, then every document as a cover or
// a row. Searching, sorting and filtering happen on the list that is here
// already, so they work without a connection, too.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../data/settings_controller.dart';
import '../home/home_logic.dart' show resumeDocument;
import '../shell/app_shell.dart' show kRailFrom;
import '../shell/page.dart';
import '../shell/places.dart';
import '../theme/np_style.dart';
import '../widgets/cover_picture.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_panel.dart';
import '../widgets/np_pressable.dart';
import '../widgets/np_sheet.dart';
import '../widgets/np_tick.dart';
import 'document_facts.dart';
import 'document_item.dart';
import 'document_picker.dart';
import 'document_sheets.dart';
import 'library_controller.dart';
import 'upload_rows.dart';

const double _gap = 20;

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final LibraryController _library = context.read<LibraryController>();
  final TextEditingController _query = TextEditingController();
  LibraryFilter _filter = LibraryFilter.all;

  /// Choosing several: their ids. Null when nobody is.
  Set<String>? _chosen;

  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onHide: () => _library.setInView(false),
    onShow: () => _look(context.read<Shell>()),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _query.dispose();
    super.dispose();
  }

  void _look(Shell shell) => _library.setInView(shell.place == Place.library);

  void _showAll() => setState(() {
    _query.clear();
    _filter = LibraryFilter.all;
  });

  void _add() {
    _showAll();
    unawaited(_library.uploads.pickAndUpload(DocumentPicker.of(context)));
  }

  void _tap(DocumentSummary doc) {
    final chosen = _chosen;
    if (chosen != null) {
      setState(
        () => _chosen = chosen.contains(doc.id)
            ? chosen.difference({doc.id})
            : {...chosen, doc.id},
      );
    } else if (doc.isFailed) {
      unawaited(showDocumentMenu(context, doc));
    } else {
      openReader(context, doc);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final shell = context.watch<Shell>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _look(shell);
    });
    final library = context.watch<LibraryController>();
    final wpm = context.select<SettingsController, int>((v) => v.wpm);
    final docs = library.documents;
    final query = _query.text;
    final chosen = _chosen;
    final plain =
        query.trim().isEmpty && _filter == LibraryFilter.all && chosen == null;
    final shown = [
      for (final d in docs)
        if (_filter.shows(d) && matchesQuery(d, query)) d,
    ]..sort(library.order.compare);
    final resume = plain ? resumeDocument(docs) : null;
    final picked = chosen == null
        ? const <DocumentSummary>[]
        : [
            for (final d in shown)
              if (chosen.contains(d.id)) d,
          ];

    final page = LayoutBuilder(
      builder: (context, box) {
        final edge = box.maxWidth + 100 < kRailFrom ? 20 : 32;
        final width = math.min(1200.0, box.maxWidth - 2 * edge);
        final big = MediaQuery.textScalerOf(context).scale(16) > 23;
        final across = !library.covers
            ? (width >= 900 ? 2 : 1)
            : width < 480
            ? (big ? 1 : 2)
            : math.max(2, ((width + _gap) / ((big ? 220 : 166) + _gap)).floor());
        return NpPage(
          title: 'Library',
          width: 1200,
          onRefresh: library.refresh,
          actions: [
            NpButton(
              label: 'Add',
              icon: Icons.add_rounded,
              semanticLabel: 'Add a document',
              kind: resume == null ? NpButtonKind.primary : NpButtonKind.ghost,
              onPressed: _add,
            ),
          ],
          slivers: [
            SliverList.builder(
              itemCount: (shown.length / across).ceil(),
              itemBuilder: (context, row) => Padding(
                padding: EdgeInsets.only(bottom: library.covers ? 16 : 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < across; i++) ...[
                      if (i > 0) const SizedBox(width: _gap),
                      Expanded(
                        child: row * across + i < shown.length
                            ? _item(library, shown[row * across + i], wpm)
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          children: [
            if (docs.isNotEmpty) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _query,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                style: s.bodyText,
                decoration: InputDecoration(
                  labelText: 'Search your library',
                  hintText: 'Title or author',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded),
                          tooltip: 'Clear the search',
                          onPressed: () => setState(_query.clear),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              _bar(s, library),
            ],
            UploadRows(uploads: library.uploads),
            if (resume != null)
              _Continue(doc: resume, wpm: wpm, beside: width >= 640 && !big),
            if (docs.isNotEmpty && !plain)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(
                  header: true,
                  child: Text(
                    counted(shown.length, 'document'),
                    style: s.sectionTitle,
                  ),
                ),
              ),
            if (shown.isEmpty) _nothing(library) else const SizedBox(height: 20),
          ],
        );
      },
    );

    return PopScope(
      canPop: chosen == null,
      onPopInvokedWithResult: (left, _) {
        if (!left) setState(() => _chosen = null);
      },
      child: chosen == null
          ? page
          : Column(
              children: [
                Expanded(child: page),
                _choice(s, picked),
              ],
            ),
    );
  }

  Widget _item(LibraryController library, DocumentSummary doc, int wpm) =>
      DocumentItem(
        key: ValueKey(doc.id),
        doc: doc,
        wpm: wpm,
        asCover: library.covers,
        pinned: library.saved[doc.id]?.pinned ?? false,
        chosen: _chosen?.contains(doc.id),
        onOpen: () => _tap(doc),
        onMenu: () => unawaited(showDocumentMenu(context, doc)),
        onRetry: () =>
            unawaited(tryWith(context, (l) => l.processAgain(doc))),
      );

  /// What is shown and in which order; covers or rows; choosing several.
  Widget _bar(NpStyle s, LibraryController library) {
    final what = '${_filter.label}, by ${library.order.label.toLowerCase()}';
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: NpPressable(
              onTap: () => unawaited(_choose(library)),
              semanticLabel: 'Showing $what. Change',
              builder: (context, pressed, focused) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      what,
                      style: s.fonts.body(15, s.text, weight: FontWeight.w600),
                    ),
                  ),
                  Icon(Icons.expand_more_rounded, size: 20, color: s.textMuted),
                ],
              ),
            ),
          ),
        ),
        NpIconButton(
          icon: library.covers
              ? Icons.view_list_rounded
              : Icons.grid_view_rounded,
          semanticLabel: library.covers ? 'Show as a list' : 'Show as covers',
          onPressed: () => library.show(covers: !library.covers),
        ),
        if (!library.isDemo)
          NpButton(
            label: _chosen == null ? 'Select' : 'Done',
            kind: NpButtonKind.plain,
            semanticLabel: _chosen == null
                ? 'Select several documents'
                : 'Done selecting',
            onPressed: () =>
                setState(() => _chosen = _chosen == null ? const {} : null),
          ),
      ],
    );
  }

  Future<void> _choose(LibraryController library) => showNpSheet<void>(
    context,
    title: 'What is shown',
    builder: (sheet) => StatefulBuilder(
      builder: (context, again) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NpChoice(
              label: 'Show',
              options: {for (final f in LibraryFilter.values) f: f.label},
              value: _filter,
              onChanged: (f) {
                setState(() => _filter = f);
                again(() {});
              },
            ),
            const SizedBox(height: 24),
            NpChoice(
              label: 'Order',
              options: {for (final o in LibraryOrder.values) o: o.label},
              value: library.order,
              onChanged: (o) {
                library.show(order: o);
                again(() {});
              },
            ),
          ],
        ),
      ),
    ),
  );

  Widget _nothing(LibraryController library) {
    if (library.documents.isNotEmpty) {
      return NpMessage(
        text: 'Nothing here fits that.',
        actions: [
          NpButton(
            label: 'Show everything',
            kind: NpButtonKind.ghost,
            onPressed: _showAll,
          ),
        ],
      );
    }
    final error = library.error;
    if (error != null) {
      return NpMessage(
        text: error.message,
        actions: [
          NpButton(
            label: 'Try again',
            icon: Icons.refresh_rounded,
            kind: NpButtonKind.ghost,
            onPressed: library.loading ? null : library.refresh,
          ),
        ],
      );
    }
    return library.loadedOnce
        ? const NpMessage(
            text:
                'Add a paper or a book, and read it or have it read to you. '
                'Files can be PDF, EPUB, Word, PowerPoint, Markdown, text or '
                'DjVu.',
          )
        : const NpMessage(text: 'Loading your library…');
  }

  /// Always in reach, however far down the last one was chosen.
  Widget _choice(NpStyle s, List<DocumentSummary> picked) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    decoration: BoxDecoration(
      color: s.surfaceLow,
      border: Border(top: BorderSide(color: s.line)),
    ),
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          liveRegion: true,
          child: Text('${picked.length} chosen', style: s.bodyStrong),
        ),
        NpButton(
          label: 'Finished',
          icon: Icons.done_all_rounded,
          kind: NpButtonKind.ghost,
          semanticLabel: 'Mark as finished',
          onPressed: picked.isEmpty
              ? null
              : () {
                  setState(() => _chosen = null);
                  unawaited(
                    tryWith(context, (l) async {
                      for (final d in picked) {
                        if (!d.isFinished) await l.toggleFinished(d);
                      }
                    }),
                  );
                },
        ),
        NpButton(
          label: 'Delete',
          icon: Icons.delete_outline_rounded,
          kind: NpButtonKind.ghost,
          onPressed: picked.isEmpty
              ? null
              : () => unawaited(
                  showDeleteQuestion(
                    context,
                    picked,
                    onDone: () => setState(() => _chosen = null),
                  ),
                ),
        ),
      ],
    ),
  );
}

/// Going on where one stopped: the one thing to do next here.
class _Continue extends StatelessWidget {
  const _Continue({
    required this.doc,
    required this.wpm,
    required this.beside,
  });

  final DocumentSummary doc;
  final int wpm;

  /// The buttons stand beside the words.
  final bool beside;

  @override
  Widget build(BuildContext context) {
    final s = NpStyle.of(context);
    final facts = factsOf(doc, wpm);
    final buttons = Wrap(
      spacing: 12,
      runSpacing: 10,
      children: [
        NpButton(
          label: 'Read',
          icon: Icons.menu_book_rounded,
          semanticLabel: 'Read on: ${doc.title}',
          onPressed: () => openReader(context, doc),
        ),
        NpButton(
          label: 'Listen',
          icon: Icons.headphones_rounded,
          kind: NpButtonKind.ghost,
          semanticLabel: 'Listen to ${doc.title}',
          onPressed: () => openReader(context, doc, listen: true),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: NpPanel(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: NpPage.isShort(context) ? 72 : 88,
                  child: CoverPicture(doc: doc),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        doc.title,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: s.sectionTitle,
                      ),
                      if (doc.author.isNotEmpty)
                        Text(
                          doc.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: s.second,
                        ),
                      const SizedBox(height: 6),
                      Text(
                        facts.line,
                        style: s.fonts.body(
                          15,
                          s.text,
                          weight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      NpProgress(value: doc.readingProgress),
                    ],
                  ),
                ),
                if (beside) ...[const SizedBox(width: 24), buttons],
              ],
            ),
            if (!beside) ...[const SizedBox(height: 16), buttons],
          ],
        ),
      ),
    );
  }
}
