// Files of the app's own, behind a small interface: the phone's storage in
// the app, memory in tests. Paths are relative ("places/65f….json").

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

abstract interface class FileVault {
  Future<Uint8List?> read(String path);

  /// Whole or not at all: a write that is cut short leaves the old file.
  Future<void> write(String path, List<int> bytes);
  Future<void> delete(String path);

  /// Every file under a folder ("documents/"), with its size.
  Future<Map<String, int>> list(String folder);
}

class MemoryVault implements FileVault {
  final Map<String, Uint8List> files = {};

  @override
  Future<Uint8List?> read(String path) async => files[path];

  @override
  Future<void> write(String path, List<int> bytes) async =>
      files[path] = Uint8List.fromList(bytes);

  @override
  Future<void> delete(String path) async =>
      files.removeWhere((k, _) => k == path || k.startsWith('$path/'));

  @override
  Future<Map<String, int>> list(String folder) async => {
    for (final MapEntry(:key, :value) in files.entries)
      if (key.startsWith(folder)) key: value.length,
  };
}

/// A folder on the phone. Nothing here throws: a full or broken storage
/// means that nothing is kept, and the app goes on without.
class DiskVault implements FileVault {
  DiskVault(this._folder);

  final Future<Directory> _folder;

  /// What is being written now, and the newest content waiting behind it.
  final Map<String, Future<void>> _writing = {};
  final Map<String, List<int>> _next = {};

  Future<File> _file(String path) async => File('${(await _folder).path}/$path');

  @override
  Future<Uint8List?> read(String path) async {
    await _writing[path];
    try {
      return await (await _file(path)).readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> write(String path, List<int> bytes) {
    _next[path] = bytes;
    return _writing[path] ??= _drain(path).whenComplete(() {
      _writing.remove(path);
    });
  }

  Future<void> _drain(String path) async {
    while (true) {
      final bytes = _next.remove(path);
      if (bytes == null) return;
      try {
        final file = await _file(path);
        await file.parent.create(recursive: true);
        final part = await File(
          '${file.path}.part',
        ).writeAsBytes(bytes, flush: true);
        await part.rename(file.path);
      } on FileSystemException catch (e) {
        debugPrint('Not kept on this phone: ${e.osError?.message ?? e.message}');
      }
    }
  }

  @override
  Future<void> delete(String path) async {
    _next.remove(path);
    await _writing[path];
    try {
      final root = (await _folder).path;
      final kind = await FileSystemEntity.type('$root/$path');
      if (kind == FileSystemEntityType.notFound) return;
      await (kind == FileSystemEntityType.directory
              ? Directory('$root/$path')
              : File('$root/$path'))
          .delete(recursive: true);
    } on FileSystemException catch (e) {
      debugPrint('Not deleted: ${e.osError?.message ?? e.message}');
    }
  }

  @override
  Future<Map<String, int>> list(String folder) async {
    final out = <String, int>{};
    try {
      final root = '${(await _folder).path}/';
      final dir = Directory('$root$folder');
      if (!await dir.exists()) return out;
      await for (final f in dir.list(recursive: true, followLinks: false)) {
        if (f is! File || f.path.endsWith('.part')) continue;
        out[f.path.substring(root.length)] = await f.length();
      }
    } on FileSystemException catch (e) {
      debugPrint('Not listed: ${e.osError?.message ?? e.message}');
    }
    return out;
  }
}
