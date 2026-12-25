// What this phone keeps of a library: documents with room for the last ones,
// places and highlights with a mark on what the server hasn't seen.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuropal/data/file_vault.dart';
import 'package:neuropal/data/models.dart';
import 'package:neuropal/data/shelf.dart';
import 'package:neuropal/reader/core/reader_core.dart';

SavedDocument _doc(String id, int usedAt, {bool pinned = false}) => SavedDocument(
  doc: DocumentSummary(id: id, title: 'Doc $id', authors: const ['A. Author']),
  stamp: 's',
  usedAt: usedAt,
  pinned: pinned,
);

void main() {
  test('the last 20 documents stay, and those asked for by name', () async {
    final shelf = Shelf(MemoryVault(), 'ryx');
    for (var i = 0; i < 25; i++) {
      await shelf.saveText(_doc('d$i', i, pinned: i == 0), utf8.encode('{"text":"$i"}'));
    }
    final kept = [for (final d in await shelf.documents()) d.doc.id];
    expect(kept.length, 21);
    expect(kept.first, 'd24');
    expect(kept, contains('d0'));
    expect(kept, isNot(contains('d3')));
    expect(utf8.decode((await shelf.text('d24'))!), '{"text":"24"}');
    expect(await shelf.text('d3'), isNull);
    expect((await shelf.document('d24'))!.doc.author, 'A. Author');
  });

  test('a book processed again starts a new copy', () async {
    final shelf = Shelf(MemoryVault(), 'ryx');
    await shelf.saveManifest(_doc('b', 1), {'spine': <Object>[]});
    await shelf.saveBookFile('b', 'Text/ch 1.xhtml', utf8.encode('<p>one</p>'));
    expect(utf8.decode((await shelf.bookFile('b', 'Text/ch 1.xhtml'))!), '<p>one</p>');
    await shelf.saveManifest(
      SavedDocument(doc: const DocumentSummary(id: 'b', title: 'B'), stamp: 'later', usedAt: 2),
      {'spine': <Object>[]},
    );
    expect(await shelf.bookFile('b', 'Text/ch 1.xhtml'), isNull);
  });

  test('what the server hasn’t heard of is found again; signing out keeps only that', () async {
    final files = MemoryVault();
    final shelf = Shelf(files, 'ryx');
    SavedPlace place(bool unsent) => SavedPlace(position: 5, at: '2026-12-25T10:00:00.000Z', unsent: unsent);
    await shelf.savePlace('sent', place(true));
    await shelf.savePlace('sent', place(false));
    await shelf.savePlace('waiting', place(true));
    await shelf.saveMarks('waiting', SavedMarks(
      items: [
        Annotation.tryParse({
          'id': 'h1', 'kind': 'highlight', 'wordStart': 1, 'wordEnd': 3, 'color': 'green',
          'excerpt': 'one two three', 'createdAt': '2026-12-25T10:00:00.000Z', 'updatedAt': '2026-12-25T10:00:00.000Z',
        })!,
      ],
      dirty: {'h1'},
    ));
    await shelf.saveText(_doc('sent', 1), utf8.encode('{}'));
    final again = Shelf(files, 'ryx');
    expect((await again.unsent()).places, {'waiting'});
    expect((await again.unsent()).marks, {'waiting'});
    expect((await again.marks('waiting'))!.items.single.excerpt, 'one two three');

    await again.leave();
    expect(await again.documents(), isEmpty);
    expect(await again.place('sent'), isNull);
    expect((await again.place('waiting'))!.position, 5);
    expect(await Shelf(files, 'someone else').place('waiting'), isNull);
  });

  test('files on the phone: whole or not at all, the newest content last', () async {
    final dir = await Directory.systemTemp.createTemp('np-shelf');
    addTearDown(() => dir.delete(recursive: true));
    final vault = DiskVault(Future.value(dir));
    final writes = [for (var i = 0; i < 50; i++) vault.write('a/b/c.json', utf8.encode('$i'))];
    await Future.wait(writes);
    expect(utf8.decode((await vault.read('a/b/c.json'))!), '49');
    expect(await vault.list('a/'), {'a/b/c.json': 2});
    await vault.delete('a/b');
    expect(await vault.read('a/b/c.json'), isNull);
    expect(await vault.list('a/'), isEmpty);
    expect(await vault.list('nothing/'), isEmpty);
  });
}
