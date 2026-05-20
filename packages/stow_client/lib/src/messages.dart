import 'dart:typed_data';

import 'package:cbor/simple.dart';

class StowProtocolError implements Exception {
  final String message;
  StowProtocolError(this.message);
  @override
  String toString() => 'StowProtocolError: $message';
}

enum StowErrorCode {
  malformedMsg(1),
  unknownMsg(2),
  invalidItem(3),
  outOfMemory(4),
  permissionDenied(5),
  unknown(6);

  final int wire;
  const StowErrorCode(this.wire);

  static StowErrorCode? fromWire(int code) {
    for (final c in StowErrorCode.values) {
      if (c.wire == code) return c;
    }
    return null;
  }
}

abstract class StowMessage {
  const StowMessage();

  int get msgId;
  List<Object?> toList();

  Uint8List encode() => Uint8List.fromList(cbor.encode(toList()));
}

class VersionRequest extends StowMessage {
  const VersionRequest();
  @override
  int get msgId => 0;
  @override
  List<Object?> toList() => [msgId];
}

class VersionResponse extends StowMessage {
  final int version;
  const VersionResponse(this.version);
  @override
  int get msgId => 1;
  @override
  List<Object?> toList() => [msgId, version];
}

class DescribeRequest extends StowMessage {
  final int startItemId;
  const DescribeRequest(this.startItemId);
  @override
  int get msgId => 2;
  @override
  List<Object?> toList() => [msgId, startItemId];
}

class DescribeResponse extends StowMessage {
  final int nextItemId;
  final bool hasMore;
  final Uint8List chunk;
  const DescribeResponse({
    required this.nextItemId,
    required this.hasMore,
    required this.chunk,
  });
  @override
  int get msgId => 3;
  @override
  List<Object?> toList() => [msgId, nextItemId, hasMore, chunk];
}

class GetRequest extends StowMessage {
  final int itemId;
  const GetRequest(this.itemId);
  @override
  int get msgId => 4;
  @override
  List<Object?> toList() => [msgId, itemId];
}

class GetResponse extends StowMessage {
  final int itemId;
  final Object? value;
  const GetResponse({required this.itemId, required this.value});
  @override
  int get msgId => 5;
  @override
  List<Object?> toList() => [msgId, itemId, value];
}

class SetRequest extends StowMessage {
  final int itemId;
  final Object? value;
  const SetRequest({required this.itemId, required this.value});
  @override
  int get msgId => 6;
  @override
  List<Object?> toList() => [msgId, itemId, value];
}

class MultiGetRequest extends StowMessage {
  final List<int> itemIds;
  const MultiGetRequest(this.itemIds);
  @override
  int get msgId => 7;
  @override
  List<Object?> toList() => [msgId, ...itemIds];
}

class MultiGetResponse extends StowMessage {
  /// List of (itemId, value) pairs.
  final List<MapEntry<int, Object?>> items;
  const MultiGetResponse(this.items);
  @override
  int get msgId => 8;
  @override
  List<Object?> toList() {
    final out = <Object?>[msgId];
    for (final e in items) {
      out
        ..add(e.key)
        ..add(e.value);
    }
    return out;
  }
}

class MultiSetRequest extends StowMessage {
  final List<MapEntry<int, Object?>> items;
  const MultiSetRequest(this.items);
  @override
  int get msgId => 9;
  @override
  List<Object?> toList() {
    final out = <Object?>[msgId];
    for (final e in items) {
      out
        ..add(e.key)
        ..add(e.value);
    }
    return out;
  }
}

class SubscribeRequest extends StowMessage {
  final int itemId;
  const SubscribeRequest(this.itemId);
  @override
  int get msgId => 10;
  @override
  List<Object?> toList() => [msgId, itemId];
}

class UnsubscribeRequest extends StowMessage {
  final int itemId;
  const UnsubscribeRequest(this.itemId);
  @override
  int get msgId => 11;
  @override
  List<Object?> toList() => [msgId, itemId];
}

class Update extends StowMessage {
  final int itemId;
  final Object? value;
  const Update({required this.itemId, required this.value});
  @override
  int get msgId => 12;
  @override
  List<Object?> toList() => [msgId, itemId, value];
}

class Ok extends StowMessage {
  const Ok();
  @override
  int get msgId => 13;
  @override
  List<Object?> toList() => [msgId];
}

class ErrorMessage extends StowMessage {
  final int code;
  const ErrorMessage(this.code);
  StowErrorCode? get errorCode => StowErrorCode.fromWire(code);
  @override
  int get msgId => 14;
  @override
  List<Object?> toList() => [msgId, code];
}

StowMessage decodeMessage(Uint8List frame) {
  final decoded = cbor.decode(frame);
  if (decoded is! List || decoded.isEmpty) {
    throw StowProtocolError('Expected non-empty CBOR list, got $decoded');
  }
  final msgId = decoded[0];
  if (msgId is! int) {
    throw StowProtocolError('Message id must be an int, got $msgId');
  }
  final payload = decoded.sublist(1);
  switch (msgId) {
    case 0:
      return const VersionRequest();
    case 1:
      return VersionResponse(_asInt(payload[0]));
    case 2:
      return DescribeRequest(_asInt(payload[0]));
    case 3:
      final chunk = payload[2];
      if (chunk is! List<int>) {
        throw StowProtocolError('DescribeResponse chunk must be a byte string');
      }
      return DescribeResponse(
        nextItemId: _asInt(payload[0]),
        hasMore: payload[1] == true,
        chunk: Uint8List.fromList(chunk),
      );
    case 4:
      return GetRequest(_asInt(payload[0]));
    case 5:
      return GetResponse(itemId: _asInt(payload[0]), value: payload[1]);
    case 6:
      return SetRequest(itemId: _asInt(payload[0]), value: payload[1]);
    case 7:
      return MultiGetRequest([for (final v in payload) _asInt(v)]);
    case 8:
      if (payload.length.isOdd) {
        throw StowProtocolError('MultiGetResponse payload must have even length');
      }
      final items = <MapEntry<int, Object?>>[];
      for (var i = 0; i < payload.length; i += 2) {
        items.add(MapEntry(_asInt(payload[i]), payload[i + 1]));
      }
      return MultiGetResponse(items);
    case 9:
      if (payload.length.isOdd) {
        throw StowProtocolError('MultiSetRequest payload must have even length');
      }
      final items = <MapEntry<int, Object?>>[];
      for (var i = 0; i < payload.length; i += 2) {
        items.add(MapEntry(_asInt(payload[i]), payload[i + 1]));
      }
      return MultiSetRequest(items);
    case 10:
      return SubscribeRequest(_asInt(payload[0]));
    case 11:
      return UnsubscribeRequest(_asInt(payload[0]));
    case 12:
      return Update(itemId: _asInt(payload[0]), value: payload[1]);
    case 13:
      return const Ok();
    case 14:
      return ErrorMessage(_asInt(payload[0]));
  }
  throw StowProtocolError('Unknown message id $msgId');
}

int _asInt(Object? v) {
  if (v is int) return v;
  if (v is BigInt) return v.toInt();
  throw StowProtocolError('Expected int, got $v');
}
