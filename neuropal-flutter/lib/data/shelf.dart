// What this phone keeps of one account's library, so that reading works
// without a connection and nothing is lost on the way to the server: the
// documents last opened (their text, or a book's chapters and pictures), the
// library list, the place in each document, bookmarks and highlights with
// those the server hasn't seen yet.
//
//   library.json · covers/<id>
//   places/<id>.json · marks/<id>.json · unsent/<p|m>-<id> (still to send)
//   documents/<id>/about.json, text.json, manifest.json, files/<name>
//
// One shelf per account: another person's sign-in never shows it.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../reader/core/reader_core.dart';
import 'file_vault.dart';
import 'models.dart';
import 'opaque_key.dart';

/// The last 20 documents, up to 200 MB; the oldest go first.
const int kKeepDocuments = 20;
const int kKeepBytes = 200 * 1024 * 1024;

/// Where the person was in a document, as this phone knows it.
class SavedPlace {
  const SavedPlace({
    required this.position,
    required this.at,
    required this.unsent,
    this.heard,
    this.epub = false,
    this.chapter = '',
    this.body = const {},
  });

  static SavedPlace? fromJson(Object? json) {
    if (json is! Map) return null;
    final position = json['position'];
    final at = json['at'];
    if (position is! int || at is! String) return null;
    final body = json['body'];
    return SavedPlace(
      position: position,
      at: at,
      unsent: json['unsent'] == true,
      heard: json['heard'] is String ? json['heard']! as String : null,
      epub: json['epub'] == true,
      chapter: json['chapter'] is String ? json['chapter']! as String : '',
      body: body is Map ? body.cast<String, Object?>() : const {},
    );
  }

  final int position;
  final String at;

  /// The server hasn't heard of it yet.
  final bool unsent;

  /// The stamp of the server's place this phone had last heard of then.
  final String? heard;

  /// The position is a chapter and a word in it.
  final bool epub;

  /// The chapter it is in, for "Continue reading".
  final String chapter;

  /// What the server wants beside it: progress, lastWordIndex, lastPage.
  final Map<String, Object?> body;

  SavedPlace asSent() => SavedPlace(
    position: position,
    at: at,
    unsent: false,
    heard: at,
    epub: epub,
    chapter: chapter,
    body: body,
  );

  Map<String, Object?> toJson() => {
    'position': position,
    'at': at,
    'unsent': unsent,
    if (heard != null) 'heard': heard,
    if (epub) 'epub': true,
    'chapter': chapter,
    'body': body,
  };
}

class SavedMarks {
  const SavedMarks({required this.items, required this.dirty});

  final List<Annotation> items;

  /// Ids changed here since the server last answered.
  final Set<String> dirty;
}

/// A document kept on this phone.
class SavedDocument {
  const SavedDocument({
    required this.doc,
    required this.stamp,
    required this.usedAt,
    this.complete = false,
    this.pinned = false,
    this.bytes = 0,
  });

  static SavedDocument? fromJson(Object? json) {
    if (json is! Map || json['doc'] is! Map) return null;
    return SavedDocument(
      doc: DocumentSummary.fromJson((json['doc']! as Map).cast()),
      stamp: json['stamp'] is String ? json['stamp']! as String : null,
      usedAt: json['usedAt'] is int ? json['usedAt']! as int : 0,
      complete: json['complete'] == true,
      pinned: json['pinned'] == true,
      bytes: json['bytes'] is int ? json['bytes']! as int : 0,
    );
  }

  final DocumentSummary doc;

  /// `ingestFinishedAt` of what was saved: an edited note has new text under
  /// the same id.
  final String? stamp;

  /// Milliseconds since the epoch.
  final int usedAt;

  /// Every chapter and picture is here (books are saved bit by bit).
  final bool complete;

  /// Asked for by name ("Keep on this device"): it isn't cleared away.
  final bool pinned;
  final int bytes;

  SavedDocument copyWith({int? usedAt, bool? complete, bool? pinned, int? bytes}) =>
      SavedDocument(
        doc: doc,
        stamp: stamp,
        usedAt: usedAt ?? this.usedAt,
        complete: complete ?? this.complete,
        pinned: pinned ?? this.pinned,
        bytes: bytes ?? this.bytes,
      );

  Map<String, Object?> toJson() => {
    'doc': doc.toJson(),
    'stamp': stamp,
    'usedAt': usedAt,
    'complete': complete,
    'pinned': pinned,
    'bytes': bytes,
  };
}

final RegExp _plainId = RegExp(r'^[A-Za-z0-9_-]{1,80}$');

class Shelf {
  /// [account]: the server-issued user id (the same person at another address
  /// of the same server has the same one), or "demo".
  Shelf(this._vault, String account) : folder = 'shelf/${opaqueKey(account)}';

  final FileVault _vault;
  final String folder;

  String _at(String path) => '$folder/$path';

  Future<Object?> _json(String path) async {
    final bytes = await _vault.read(_at(path));
    if (bytes == null) return null;
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null; // half a file from a phone that died: as if it weren't there
    }
  }

  Future<void> _put(String path, Object? json) =>
      _vault.write(_at(path), utf8.encode(jsonEncode(json)));

  // ---- places, bookmarks and highlights -----------------------------------------

  Future<SavedPlace?> place(String id) async => _plainId.hasMatch(id)
      ? SavedPlace.fromJson(await _json('places/$id.json'))
      : null;

  Future<void> savePlace(String id, SavedPlace place) async {
    if (!_plainId.hasMatch(id)) return;
    await _put('places/$id.json', place.toJson());
    await _flag('p-$id', place.unsent);
  }

  Future<SavedMarks?> marks(String id) async {
    if (!_plainId.hasMatch(id)) return null;
    final json = await _json('marks/$id.json');
    if (json is! Map) return null;
    final items = json['items'];
    final dirty = json['dirty'];
    return SavedMarks(
      items: [
        if (items is List)
          for (final a in items) ?Annotation.tryParse(a),
      ],
      dirty: {
        if (dirty is List)
          for (final d in dirty) '$d',
      },
    );
  }

  Future<void> saveMarks(String id, SavedMarks marks) async {
    if (!_plainId.hasMatch(id)) return;
    await _put('marks/$id.json', {
      'items': [for (final a in marks.items) a.toJson()],
      'dirty': marks.dirty.toList(),
    });
    await _flag('m-$id', marks.dirty.isNotEmpty);
  }

  final Set<String> _flags = {};
  Future<void> _flag(String name, bool on) async {
    if (on) {
      if (_flags.add(name)) await _vault.write(_at('unsent/$name'), const [1]);
    } else {
      _flags.remove(name);
      await _vault.delete(_at('unsent/$name'));
    }
  }

  /// Documents whose place or marks the server hasn't heard of.
  Future<({Set<String> places, Set<String> marks})> unsent() async {
    final names = [
      for (final path in (await _vault.list(_at('unsent/'))).keys)
        path.split('/').last,
    ];
    Set<String> of(String kind) => {
      for (final n in names)
        if (n.startsWith(kind)) n.substring(kind.length),
    };
    return (places: of('p-'), marks: of('m-'));
  }

  // ---- the library ------------------------------------------------------------------

  Future<List<DocumentSummary>?> library() async {
    final json = await _json('library.json');
    return json is List
        ? [
            for (final d in json)
              if (d is Map) DocumentSummary.fromJson(d.cast()),
          ]
        : null;
  }

  Future<void> saveLibrary(List<DocumentSummary> docs) =>
      _put('library.json', [for (final d in docs) d.toJson()]);

  /// [key] changes when the document was processed again.
  Future<Uint8List?> cover(String key) => _vault.read(_at('covers/$key'));
  Future<void> saveCover(String key, List<int> bytes) =>
      _vault.write(_at('covers/$key'), bytes);

  /// Flashcards made from a document, and how far one is in them.
  Future<Object?> deck(String id) => _json('decks/$id.json');
  Future<void> saveDeck(String id, Object? deck) =>
      _put('decks/$id.json', deck);

  // ---- documents ---------------------------------------------------------------------

  Future<SavedDocument?> document(String id) async => _plainId.hasMatch(id)
      ? SavedDocument.fromJson(await _json('documents/$id/about.json'))
      : null;

  /// The answer of `/text`, as it came.
  Future<Uint8List?> text(String id) =>
      _vault.read(_at('documents/$id/text.json'));
  Future<Object?> manifest(String id) => _json('documents/$id/manifest.json');

  Future<void> saveText(SavedDocument about, Uint8List answer) async {
    final id = about.doc.id;
    if (!_plainId.hasMatch(id)) return;
    await _vault.write(_at('documents/$id/text.json'), answer);
    await saveAbout(about.copyWith(complete: true, bytes: answer.length));
  }

  Future<void> saveManifest(SavedDocument about, Object? manifest) async {
    final id = about.doc.id;
    if (!_plainId.hasMatch(id)) return;
    final before = await document(id);
    if (before != null && before.stamp != about.stamp) await drop(id);
    await _put('documents/$id/manifest.json', manifest);
    await saveAbout(about);
  }

  Future<void> saveAbout(SavedDocument about) async {
    if (!_plainId.hasMatch(about.doc.id)) return;
    await _put('documents/${about.doc.id}/about.json', about.toJson());
    await _makeRoom(about.doc.id);
  }

  String _file(String id, String path) =>
      _at('documents/$id/files/${opaqueKey(path)}');
  Future<Uint8List?> bookFile(String id, String path) =>
      _vault.read(_file(id, path));
  Future<void> saveBookFile(String id, String path, List<int> bytes) =>
      _vault.write(_file(id, path), bytes);

  /// Every document kept here, the last used first.
  Future<List<SavedDocument>> documents() async {
    final out = <SavedDocument>[];
    for (final path in (await _vault.list(_at('documents/'))).keys) {
      if (!path.endsWith('/about.json')) continue;
      final about = SavedDocument.fromJson(
        await _json(path.substring(folder.length + 1)),
      );
      if (about != null) out.add(about);
    }
    return out..sort((a, b) => b.usedAt - a.usedAt);
  }

  /// Takes a document off the phone (its place and marks stay).
  Future<void> drop(String id) => _vault.delete(_at('documents/$id'));

  Future<void> _makeRoom(String keep) async {
    var count = 0;
    var bytes = 0;
    for (final d in await documents()) {
      count += 1;
      bytes += d.bytes;
      if (d.pinned || d.doc.id == keep) continue;
      if (count > kKeepDocuments || bytes > kKeepBytes) await drop(d.doc.id);
    }
  }

  /// Settings, "Remove saved copies": texts go, places and marks stay.
  Future<void> clearDocuments() async {
    await _vault.delete(_at('documents'));
    await _vault.delete(_at('covers'));
  }

  /// The document was deleted from the library: nothing of it stays.
  Future<void> forget(String id) async {
    if (!_plainId.hasMatch(id)) return;
    await drop(id);
    for (final path in [
      'places/$id.json',
      'marks/$id.json',
      'decks/$id.json',
    ]) {
      await _vault.delete(_at(path));
    }
    await _flag('p-$id', false);
    await _flag('m-$id', false);
  }

  /// Signed out: what the person reads leaves the phone. Only what the
  /// server hasn't heard of yet waits here for this account.
  Future<void> leave() async {
    await clearDocuments();
    await _vault.delete(_at('library.json'));
    await _vault.delete(_at('decks'));
    final waiting = await unsent();
    for (final (dir, ids) in [
      ('places', waiting.places),
      ('marks', waiting.marks),
    ]) {
      for (final path in (await _vault.list(_at('$dir/'))).keys) {
        final id = path.split('/').last.replaceFirst('.json', '');
        if (!ids.contains(id)) await _vault.delete(path);
      }
    }
  }

  /// The account was deleted.
  Future<void> erase() async {
    _flags.clear();
    await _vault.delete(folder);
  }
}
