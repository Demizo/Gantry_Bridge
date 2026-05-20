import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:cbor/simple.dart';
import 'package:stow_client/stow_client.dart';
import 'package:test/test.dart';

/// Test transport that lets the test script responses for each outgoing frame.
class FakeTransport implements StowTransport {
  final Queue<Uint8List> _outgoing = Queue<Uint8List>();
  final Queue<Completer<Uint8List>> _waiters = Queue<Completer<Uint8List>>();
  StowMessage? Function(StowMessage request)? responder;
  final List<StowMessage> sent = [];

  @override
  Future<void> send(Uint8List data) async {
    final msg = decodeMessage(data);
    sent.add(msg);
    final resp = responder?.call(msg);
    if (resp != null) push(resp.encode());
  }

  @override
  Future<Uint8List> receive() {
    if (_closed) return Future.error(StateError('Transport closed'));
    if (_outgoing.isNotEmpty) {
      return Future.value(_outgoing.removeFirst());
    }
    final c = Completer<Uint8List>();
    _waiters.add(c);
    return c.future;
  }

  bool _closed = false;
  @override
  Future<void> close() async {
    _closed = true;
    while (_waiters.isNotEmpty) {
      _waiters.removeFirst().completeError(StateError('Transport closed'));
    }
  }

  void push(Uint8List frame) {
    if (_waiters.isNotEmpty) {
      _waiters.removeFirst().complete(frame);
    } else {
      _outgoing.add(frame);
    }
  }
}

Uint8List _descBlob() {
  return Uint8List.fromList(cbor.encode([
    {
      'id': 1,
      'name': 'temp',
      'categories': ['Sensors'],
      'storage': 'Persistent',
      'read_perm': ['Session'],
      'write_perm': ['Session'],
      'type': 'Int',
      'default': 42,
      'constraints': {'min': 0, 'max': 100},
    }
  ]));
}

StowMessage _handshakeResponder(StowMessage request, Uint8List descBlob) {
  if (request is VersionRequest) return const VersionResponse(1);
  if (request is GetRequest && request.itemId == stowHashItemId) {
    return const GetResponse(itemId: stowHashItemId, value: 'abc123');
  }
  if (request is DescribeRequest) {
    return DescribeResponse(
      nextItemId: 999,
      hasMore: false,
      chunk: descBlob,
    );
  }
  throw StateError('Unhandled handshake request: $request');
}

Future<StowClient> _loaded(FakeTransport transport, {Uint8List? blob}) async {
  final descBlob = blob ?? _descBlob();
  transport.responder = (req) => _handshakeResponder(req, descBlob);
  final client = StowClient(transport);
  await client.load();
  transport.responder = null;
  return client;
}

void main() {
  test('load handshake + parse description', () async {
    final t = FakeTransport();
    final client = await _loaded(t);
    final items = client.getAllItems();
    expect(items.length, 1);
    expect(items[0].name, 'temp');
    await client.close();
  });

  test('getSync decodes value', () async {
    final t = FakeTransport();
    final client = await _loaded(t);
    t.responder = (req) {
      if (req is GetRequest) {
        return const GetResponse(itemId: 1, value: 50);
      }
      return null;
    };
    final resp = await client.getSync('temp', const Duration(seconds: 1));
    expect(resp.value, 50);
    await client.close();
  });

  test('setSync propagates StowError', () async {
    final t = FakeTransport();
    final client = await _loaded(t);
    t.responder = (req) => req is SetRequest ? const ErrorMessage(3) : null;
    await expectLater(
      client.setSync('temp', 5, const Duration(seconds: 1)),
      throwsA(isA<StowError>()),
    );
    await client.close();
  });

  test('multiGetSync decodes per-item', () async {
    final t = FakeTransport();
    final client = await _loaded(t);
    t.responder = (req) {
      if (req is MultiGetRequest) {
        return MultiGetResponse([MapEntry(1, 77)]);
      }
      return null;
    };
    final resp = await client.multiGetSync(['temp'], const Duration(seconds: 1));
    expect(resp.items.length, 1);
    expect(resp.items[0].value, 77);
    await client.close();
  });

  test('Update fans out to callback without satisfying waiter', () async {
    final t = FakeTransport();
    final client = await _loaded(t);
    final updates = <Update>[];
    client.addResponseCallback((m) {
      if (m is Update) updates.add(m);
    });
    t.push(const Update(itemId: 1, value: 99).encode());
    // Let receiver loop process.
    await Future.delayed(const Duration(milliseconds: 20));
    expect(updates, hasLength(1));
    expect(updates.single.value, 99);
    await client.close();
  });

  test('handshake mismatch throws', () async {
    final t = FakeTransport();
    t.responder = (req) {
      if (req is VersionRequest) return const VersionResponse(99);
      return null;
    };
    final client = StowClient(t);
    await expectLater(client.load(), throwsA(isA<StowVersionMismatch>()));
    await client.close();
  });

  test('description cache returns cached blob', () async {
    final cache = InMemoryDescriptionCache();
    // Pre-seed cache for the next session.
    final t1 = FakeTransport();
    final descBlob = _descBlob();
    t1.responder = (req) => _handshakeResponder(req, descBlob);
    final c1 = StowClient(t1, cache: cache);
    await c1.load();
    await c1.close();

    final t2 = FakeTransport();
    t2.responder = (req) {
      if (req is DescribeRequest) {
        fail('DescribeRequest should not be sent when cache hits');
      }
      return _handshakeResponder(req, descBlob);
    };
    final c2 = StowClient(t2, cache: cache);
    await c2.load();
    expect(c2.getAllItems().length, 1);
    await c2.close();
  });
}
