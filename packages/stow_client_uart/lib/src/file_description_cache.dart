import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:stow_client/stow_client.dart';

const int _maxEntries = 10;

/// On-disk LRU cache of Stow descriptions, keyed by hash.
///
/// Mirrors the layout of the Python implementation: one file per digest,
/// pruned to [_maxEntries] entries by mtime.
class FileDescriptionCache implements DescriptionCache {
  Directory? _dir;
  Future<Directory>? _dirInit;

  FileDescriptionCache();

  Future<Directory> _ensureDir() {
    if (_dir != null) return Future.value(_dir);
    return _dirInit ??= _initDir();
  }

  Future<Directory> _initDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'stow-client'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _dir = dir;
    return dir;
  }

  File _fileFor(Directory dir, String digest) =>
      File(p.join(dir.path, '$digest.cbor'));

  @override
  Future<Uint8List?> lookup(String digest) async {
    final dir = await _ensureDir();
    final f = _fileFor(dir, digest);
    if (!await f.exists()) return null;
    try {
      final bytes = await f.readAsBytes();
      try {
        final now = DateTime.now();
        await f.setLastModified(now);
      } catch (_) {}
      return bytes;
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> store(String digest, Uint8List blob) async {
    final dir = await _ensureDir();
    final f = _fileFor(dir, digest);
    await f.writeAsBytes(blob, flush: true);
    try {
      await f.setLastModified(DateTime.now());
    } catch (_) {}
    await _prune(dir);
  }

  Future<void> _prune(Directory dir) async {
    final entries = <File>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.cbor')) {
        entries.add(entity);
      }
    }
    if (entries.length <= _maxEntries) return;
    final withMtime = await Future.wait(entries.map((f) async {
      final stat = await f.stat();
      return MapEntry(f, stat.modified);
    }));
    withMtime.sort((a, b) => b.value.compareTo(a.value));
    for (final entry in withMtime.skip(_maxEntries)) {
      try {
        await entry.key.delete();
      } catch (_) {}
    }
  }
}
