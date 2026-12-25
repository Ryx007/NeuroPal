// The offline demo library: two short physics samples bundled in
// assets/demo/. Only used when the person turns on Settings, "Demo library".
// Places and bookmarks stay on the phone; what needs a server says so
// instead of faking an answer.

import 'dart:convert';

import 'package:flutter/services.dart';

import '../reader/core/reader_core.dart';
import 'backend.dart';
import 'document_source.dart';
import 'models.dart';

class DemoDocumentSource extends DocumentSource {
  DemoDocumentSource({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  Map<String, String>? _docs;

  @override
  bool get isDemo => true;

  /// id → the document as `/text` would answer it.
  Future<Map<String, String>> _load() async {
    final have = _docs;
    if (have != null) return have;
    // `cache: false`: the bundle needn't hold a second copy of the strings.
    final index = jsonDecode(
      await _bundle.loadString('assets/demo/index.json', cache: false),
    ) as Map;
    return _docs = {
      for (final name in (index['documents'] as List).cast<String>())
        name.replaceFirst('.json', ''): await _bundle.loadString(
          'assets/demo/$name',
          cache: false,
        ),
    };
  }

  Future<String> _raw(String id) async =>
      (await _load())[id] ??
      (throw const ApiException(
        'That demo document doesn’t exist.',
        status: 404,
      ));

  @override
  Future<List<DocumentSummary>> listDocuments() async => [
    for (final json in (await _load()).values)
      DocumentSummary.fromJson((jsonDecode(json) as Map).cast()),
  ];

  @override
  Future<DocumentSummary> getDocument(String id) async =>
      DocumentSummary.fromJson((jsonDecode(await _raw(id)) as Map).cast());

  @override
  Future<Uint8List> getText(String id) async => utf8.encode(await _raw(id));

  @override
  Future<Object?> getProgress(String id) async => null;

  @override
  Future<Object?> saveProgress(String id, Map<String, Object?> body) async =>
      null;

  @override
  Future<List<Annotation>> syncMarks(String id, List<Annotation> items) async =>
      const [];
}
