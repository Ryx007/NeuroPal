// What opens for a document in the library: what can be done with it, a new
// title, its details, and the question before it is deleted.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/models.dart';
import '../reader/reader_host.dart';
import '../services.dart';
import '../shell/places.dart';
import '../shell/toasts.dart';
import '../theme/np_style.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_controls.dart';
import '../widgets/np_sheet.dart';
import 'document_facts.dart';
import 'library_controller.dart';

const EdgeInsets _pad = EdgeInsets.fromLTRB(20, 4, 20, 20);

/// Does something with a document and says what came of it.
Future<void> tryWith(
  BuildContext context,
  Future<void> Function(LibraryController library) work,
) async {
  final toasts = context.read<Toasts>();
  try {
    await work(context.read<LibraryController>());
  } on ApiException catch (e) {
    toasts.show(e.message);
  }
}

/// [context] is the library's: the sheets it opens close by themselves.
Future<void> showDocumentMenu(BuildContext context, DocumentSummary doc) {
  final library = context.read<LibraryController>();
  final readable = !doc.isFailed;
  final ready = readable && !doc.isProcessing;
  final kept = library.saved[doc.id]?.pinned ?? false;
  final demo = library.isDemo;
  return showNpSheet<void>(
    context,
    title: doc.title,
    builder: (sheet) {
      Widget row(IconData icon, String title, VoidCallback act) => NpRow(
        icon: icon,
        title: title,
        onTap: () {
          Navigator.of(sheet).pop();
          act();
        },
      );
      return ListView(
        shrinkWrap: true,
        padding: _pad,
        children: [
          if (readable)
            row(Icons.menu_book_rounded, 'Open', () => openReader(context, doc)),
          if (ready)
            row(
              Icons.headphones_rounded,
              'Listen',
              () => openReader(context, doc, listen: true),
            ),
          if (ready && !demo)
            row(
              Icons.question_answer_outlined,
              'Ask about it',
              () => openReader(context, doc, ask: true),
            ),
          if (doc.isFailed)
            row(
              Icons.refresh_rounded,
              'Try again',
              () => tryWith(context, (l) => l.processAgain(doc)),
            ),
          row(
            Icons.info_outline_rounded,
            'Details',
            () => _showDetails(context, doc),
          ),
          if (!demo) ...[
            row(
              Icons.edit_outlined,
              'Rename',
              () => _showRename(context, doc),
            ),
            if (ready)
              row(
                doc.isFinished
                    ? Icons.remove_done_rounded
                    : Icons.done_all_rounded,
                doc.isFinished ? 'Mark as unread' : 'Mark as finished',
                () => tryWith(context, (l) => l.toggleFinished(doc)),
              ),
            if (ready)
              row(
                Icons.offline_pin_outlined,
                kept ? 'Don’t keep on this device' : 'Keep on this device',
                () => tryWith(context, (l) async {
                  if (kept) return l.letGo(doc);
                  final toasts = context.read<Toasts>()
                    ..show('Saving “${doc.title}” on this device…');
                  toasts.show(
                    await l.keep(doc)
                        ? '“${doc.title}” opens without a connection now.'
                        : 'There isn’t room to keep all of “${doc.title}”.',
                  );
                }),
              ),
            row(
              Icons.delete_outline_rounded,
              'Delete',
              () => showDeleteQuestion(context, [doc]),
            ),
          ],
        ],
      );
    },
  );
}

Future<void> _showRename(BuildContext context, DocumentSummary doc) =>
    showNpSheet<void>(
      context,
      title: 'Rename',
      builder: (_) => _Rename(
        doc: doc,
        save: context.read<LibraryController>().rename,
      ),
    );

class _Rename extends StatefulWidget {
  const _Rename({required this.doc, required this.save});
  final DocumentSummary doc;
  final Future<void> Function(DocumentSummary doc, String title) save;

  @override
  State<_Rename> createState() => _RenameState();
}

class _RenameState extends State<_Rename> {
  late final TextEditingController _title = TextEditingController(
    text: widget.doc.title,
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final next = _title.text.trim();
    if (next.isEmpty || _busy) return;
    if (next == widget.doc.title) return Navigator.of(context).pop();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save(widget.doc, next);
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: _pad,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _title,
          autofocus: true,
          maxLength: 300,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.sentences,
          style: NpStyle.of(context).bodyText,
          decoration: InputDecoration(
            labelText: 'Title',
            counterText: '',
            errorText: _error,
            errorMaxLines: 4,
          ),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 16),
        NpButton(
          label: _busy ? 'Saving…' : 'Save',
          onPressed: _busy ? null : _save,
        ),
      ],
    ),
  );
}

Future<void> _showDetails(BuildContext context, DocumentSummary doc) {
  final services = context.read<AppServices>();
  final facts = factsOf(doc, services.settings.wpm);
  final copy = context.read<LibraryController>().saved[doc.id];
  final length = [
    if (doc.pageCount case final n? when n > 0) counted(n, 'page'),
    if (doc.wordCount case final n? when n > 0) counted(n, 'word'),
  ].join(', ');
  return showNpSheet<void>(
    context,
    title: 'Details',
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: _pad,
      children: [
        for (final (what, value) in [
          ('Title', doc.title),
          ('Author', doc.author),
          ('Kind', documentKind(doc.type)),
          ('Length', length),
          ('Reading', facts.failed ?? facts.line),
          ('Last read', ago(doc.lastReadAt, services.clock()) ?? ''),
          ('Added', dayText(doc.createdAt) ?? ''),
          (
            'Without a connection',
            copy == null
                ? 'Once opened, it is kept on this device'
                : 'Opens: ${megabytes(copy.bytes)} on this device',
          ),
        ])
          if (value.isNotEmpty)
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(what, style: NpStyle.of(context).second),
                    Text(value, style: NpStyle.of(context).bodyText),
                  ],
                ),
              ),
            ),
      ],
    ),
  );
}

/// The one thing here that doesn't come back asks first.
Future<void> showDeleteQuestion(
  BuildContext context,
  List<DocumentSummary> docs, {
  VoidCallback? onDone,
}) {
  final one = docs.length == 1;
  return showNpSheet<void>(
    context,
    title: one ? 'Delete this document?' : 'Delete ${docs.length} documents?',
    builder: (sheet) => SingleChildScrollView(
      padding: _pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (one) ...[
            Text(docs.single.title, style: NpStyle.of(sheet).bodyStrong),
            const SizedBox(height: 8),
          ],
          Text(
            'It goes from all your devices, with its bookmarks, highlights '
            'and notes.',
            style: NpStyle.of(sheet).bodyText,
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              NpButton(
                label: 'Delete',
                onPressed: () {
                  Navigator.of(sheet).pop();
                  onDone?.call();
                  unawaited(_delete(context, docs));
                },
              ),
              NpButton(
                label: 'Keep',
                kind: NpButtonKind.ghost,
                onPressed: () => Navigator.of(sheet).pop(),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

Future<void> _delete(BuildContext context, List<DocumentSummary> docs) async {
  final library = context.read<LibraryController>();
  final host = context.read<ReaderHost>();
  final toasts = context.read<Toasts>();
  var gone = 0;
  for (final doc in docs) {
    if (host.session?.id == doc.id) host.close();
    try {
      await library.delete(doc);
      gone += 1;
    } on ApiException catch (e) {
      toasts.show(
        gone == 0
            ? 'Nothing was deleted. ${e.message}'
            : '$gone of ${docs.length} deleted. ${e.message}',
      );
      return;
    }
  }
  toasts.show(
    docs.length == 1
        ? '“${docs.single.title}” is deleted.'
        : '${counted(docs.length, 'document')} are deleted.',
  );
}
