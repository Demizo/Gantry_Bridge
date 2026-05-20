import 'dart:typed_data';

abstract class DescriptionCache {
  Future<Uint8List?> lookup(String digest);
  Future<void> store(String digest, Uint8List blob);
}

class InMemoryDescriptionCache implements DescriptionCache {
  final Map<String, Uint8List> _entries = {};

  @override
  Future<Uint8List?> lookup(String digest) async => _entries[digest];

  @override
  Future<void> store(String digest, Uint8List blob) async {
    _entries[digest] = blob;
  }
}

class NoopDescriptionCache implements DescriptionCache {
  const NoopDescriptionCache();

  @override
  Future<Uint8List?> lookup(String digest) async => null;

  @override
  Future<void> store(String digest, Uint8List blob) async {}
}
