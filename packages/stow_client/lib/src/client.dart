import 'dart:async';
import 'dart:typed_data';

import 'cache.dart';
import 'descriptions.dart';
import 'messages.dart';
import 'receiver.dart';
import 'transport.dart';

const int protocolVersion = 1;
const int stowHashItemId = 0;
const Duration _defaultHandshakeTimeout = Duration(seconds: 3);

class StowError implements Exception {
  final int code;
  final StowErrorCode? errorCode;
  StowError(this.code) : errorCode = StowErrorCode.fromWire(code);
  @override
  String toString() => 'StowError(code: $code${errorCode != null ? ' / ${errorCode!.name}' : ''})';
}

class StowNotLoadedError implements Exception {
  final String message;
  StowNotLoadedError([this.message = 'StowClient.load() must complete first']);
  @override
  String toString() => 'StowNotLoadedError: $message';
}

class StowVersionMismatch implements Exception {
  final int deviceVersion;
  StowVersionMismatch(this.deviceVersion);
  @override
  String toString() =>
      'StowVersionMismatch: device reports protocol version $deviceVersion, client supports $protocolVersion';
}

class UnexpectedResponseError implements Exception {
  final String message;
  UnexpectedResponseError(this.message);
  @override
  String toString() => 'UnexpectedResponseError: $message';
}

class StowClient {
  final StowTransport _transport;
  final DescriptionCache _cache;
  final Receiver _receiver;

  List<ItemDescription> _items = const [];
  Map<String, ItemDescription> _byName = const {};
  Map<int, ItemDescription> _byId = const {};
  bool _loaded = false;

  Future<void> _cmdQueue = Future<void>.value();

  StowClient(this._transport, {DescriptionCache? cache})
      : _cache = cache ?? const NoopDescriptionCache(),
        _receiver = Receiver(_transport);

  bool get isLoaded => _loaded;
  List<ItemDescription> getAllItems() {
    _requireLoaded();
    return List.unmodifiable(_items);
  }

  ItemDescription getItemDescription(String name) {
    _requireLoaded();
    final item = _byName[name];
    if (item == null) {
      throw ArgumentError('Unknown stow item: $name');
    }
    return item;
  }

  ItemDescription? getItemDescriptionById(int id) => _byId[id];

  Future<void> load() async {
    _receiver.start();
    await _handshakeVersion();
    final digest = await _fetchHash();
    Uint8List? blob = await _cache.lookup(digest);
    blob ??= await _fetchDescription();
    await _cache.store(digest, blob);
    _items = parseDescription(blob);
    _byName = {for (final it in _items) it.name: it};
    _byId = {for (final it in _items) it.id: it};
    _loaded = true;
  }

  Future<void> close() async {
    // Close the transport first so any pending receive() unblocks and the
    // receiver loop exits.
    try {
      await _transport.close();
    } catch (_) {}
    await _receiver.stop();
  }

  void addResponseCallback(ResponseCallback cb) => _receiver.addCallback(cb);
  void removeResponseCallback(ResponseCallback cb) => _receiver.removeCallback(cb);

  // ---------------------------------------------------------------------
  // Fire-and-forget
  // ---------------------------------------------------------------------

  Future<void> get(String name) async {
    final item = getItemDescription(name);
    await _transport.send(GetRequest(item.id).encode());
  }

  Future<void> set(String name, Object? value) async {
    final item = getItemDescription(name);
    final wire = encodeValue(item.type, item.constraints, value);
    await _transport.send(SetRequest(itemId: item.id, value: wire).encode());
  }

  Future<void> subscribe(String name) async {
    final item = getItemDescription(name);
    await _transport.send(SubscribeRequest(item.id).encode());
  }

  Future<void> unsubscribe(String name) async {
    final item = getItemDescription(name);
    await _transport.send(UnsubscribeRequest(item.id).encode());
  }

  Future<void> multiGet(List<String> names) async {
    final ids = [for (final n in names) getItemDescription(n).id];
    await _transport.send(MultiGetRequest(ids).encode());
  }

  Future<void> multiSet(Map<String, Object?> items) async {
    final pairs = <MapEntry<int, Object?>>[];
    for (final entry in items.entries) {
      final desc = getItemDescription(entry.key);
      pairs.add(MapEntry(
        desc.id,
        encodeValue(desc.type, desc.constraints, entry.value),
      ));
    }
    await _transport.send(MultiSetRequest(pairs).encode());
  }

  // ---------------------------------------------------------------------
  // Sync (await-response)
  // ---------------------------------------------------------------------

  Future<GetResponse> getSync(String name, Duration timeout) async {
    final item = getItemDescription(name);
    return _withLock(() async {
      final response = await _requestResponse(
        GetRequest(item.id),
        timeout,
        [GetResponse, ErrorMessage],
      );
      if (response is ErrorMessage) throw StowError(response.code);
      if (response is! GetResponse) {
        throw UnexpectedResponseError(
          'Expected GetResponse, got ${response.runtimeType}',
        );
      }
      return GetResponse(
        itemId: response.itemId,
        value: decodeValue(item.type, item.constraints, response.value),
      );
    });
  }

  Future<void> setSync(String name, Object? value, Duration timeout) async {
    final item = getItemDescription(name);
    final wire = encodeValue(item.type, item.constraints, value);
    return _withLock(() async {
      final response = await _requestResponse(
        SetRequest(itemId: item.id, value: wire),
        timeout,
        [Ok, ErrorMessage],
      );
      _expectOk(response);
    });
  }

  Future<void> subscribeSync(String name, Duration timeout) async {
    final item = getItemDescription(name);
    return _withLock(() async {
      final response = await _requestResponse(
        SubscribeRequest(item.id),
        timeout,
        [Ok, ErrorMessage],
      );
      _expectOk(response);
    });
  }

  Future<void> unsubscribeSync(String name, Duration timeout) async {
    final item = getItemDescription(name);
    return _withLock(() async {
      final response = await _requestResponse(
        UnsubscribeRequest(item.id),
        timeout,
        [Ok, ErrorMessage],
      );
      _expectOk(response);
    });
  }

  Future<MultiGetResponse> multiGetSync(
    List<String> names,
    Duration timeout,
  ) async {
    final descs = [for (final n in names) getItemDescription(n)];
    final ids = [for (final d in descs) d.id];
    return _withLock(() async {
      final response = await _requestResponse(
        MultiGetRequest(ids),
        timeout,
        [MultiGetResponse, ErrorMessage],
      );
      if (response is ErrorMessage) throw StowError(response.code);
      if (response is! MultiGetResponse) {
        throw UnexpectedResponseError(
          'Expected MultiGetResponse, got ${response.runtimeType}',
        );
      }
      final byId = {for (final d in descs) d.id: d};
      final decoded = <MapEntry<int, Object?>>[];
      for (final entry in response.items) {
        final desc = byId[entry.key];
        if (desc == null) continue;
        decoded.add(MapEntry(
          entry.key,
          decodeValue(desc.type, desc.constraints, entry.value),
        ));
      }
      return MultiGetResponse(decoded);
    });
  }

  Future<void> multiSetSync(
    Map<String, Object?> items,
    Duration timeout,
  ) async {
    final pairs = <MapEntry<int, Object?>>[];
    for (final entry in items.entries) {
      final desc = getItemDescription(entry.key);
      pairs.add(MapEntry(
        desc.id,
        encodeValue(desc.type, desc.constraints, entry.value),
      ));
    }
    return _withLock(() async {
      final response = await _requestResponse(
        MultiSetRequest(pairs),
        timeout,
        [Ok, ErrorMessage],
      );
      _expectOk(response);
    });
  }

  // ---------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------

  void _requireLoaded() {
    if (!_loaded) throw StowNotLoadedError();
  }

  Future<T> _withLock<T>(Future<T> Function() body) {
    final completer = Completer<T>();
    final prev = _cmdQueue;
    _cmdQueue = prev.then((_) async {
      try {
        completer.complete(await body());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<StowMessage> _requestResponse(
    StowMessage request,
    Duration timeout,
    List<Type> expectedTypes,
  ) async {
    final future = _receiver.expectResponse(expectedTypes);
    await _transport.send(request.encode());
    try {
      return await future.timeout(timeout);
    } catch (_) {
      _receiver.clearExpected();
      rethrow;
    }
  }

  void _expectOk(StowMessage response) {
    if (response is ErrorMessage) throw StowError(response.code);
    if (response is! Ok) {
      throw UnexpectedResponseError(
        'Expected Ok, got ${response.runtimeType}',
      );
    }
  }

  Future<void> _handshakeVersion() async {
    final response = await _withLock(() => _requestResponse(
          const VersionRequest(),
          _defaultHandshakeTimeout,
          [VersionResponse],
        ));
    if (response is! VersionResponse) {
      throw UnexpectedResponseError(
        'Expected VersionResponse, got ${response.runtimeType}',
      );
    }
    if (response.version != protocolVersion) {
      throw StowVersionMismatch(response.version);
    }
  }

  Future<String> _fetchHash() async {
    final response = await _withLock(() => _requestResponse(
          const GetRequest(stowHashItemId),
          _defaultHandshakeTimeout,
          [GetResponse, ErrorMessage],
        ));
    if (response is ErrorMessage) throw StowError(response.code);
    if (response is! GetResponse || response.itemId != stowHashItemId) {
      throw UnexpectedResponseError(
        'Expected GetResponse for item 0, got ${response.runtimeType}',
      );
    }
    final value = response.value;
    if (value is! String) {
      throw UnexpectedResponseError('StowHash value must be a text string');
    }
    return value;
  }

  Future<Uint8List> _fetchDescription() async {
    final parts = <int>[];
    return _withLock(() async {
      var startId = 0;
      while (true) {
        final response = await _requestResponse(
          DescribeRequest(startId),
          _defaultHandshakeTimeout,
          [DescribeResponse],
        );
        if (response is! DescribeResponse) {
          throw UnexpectedResponseError(
            'Expected DescribeResponse, got ${response.runtimeType}',
          );
        }
        parts.addAll(response.chunk);
        if (!response.hasMore) break;
        startId = response.nextItemId;
      }
      return Uint8List.fromList(parts);
    });
  }
}
