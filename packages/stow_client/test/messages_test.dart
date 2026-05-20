import 'dart:typed_data';

import 'package:stow_client/stow_client.dart';
import 'package:test/test.dart';

void main() {
  group('round-trip', () {
    test('VersionRequest', () {
      final msg = const VersionRequest();
      final decoded = decodeMessage(msg.encode());
      expect(decoded, isA<VersionRequest>());
    });

    test('VersionResponse', () {
      final decoded = decodeMessage(const VersionResponse(1).encode());
      expect(decoded, isA<VersionResponse>());
      expect((decoded as VersionResponse).version, 1);
    });

    test('DescribeResponse with chunk', () {
      final chunk = Uint8List.fromList([1, 2, 3, 0, 0, 5]);
      final decoded = decodeMessage(DescribeResponse(
        nextItemId: 4,
        hasMore: true,
        chunk: chunk,
      ).encode());
      expect(decoded, isA<DescribeResponse>());
      final r = decoded as DescribeResponse;
      expect(r.nextItemId, 4);
      expect(r.hasMore, true);
      expect(r.chunk, chunk);
    });

    test('GetRequest/Response', () {
      expect((decodeMessage(const GetRequest(42).encode()) as GetRequest).itemId, 42);
      final got = decodeMessage(const GetResponse(itemId: 7, value: 'hi').encode());
      expect(got, isA<GetResponse>());
      expect((got as GetResponse).value, 'hi');
    });

    test('Ok/Error', () {
      expect(decodeMessage(const Ok().encode()), isA<Ok>());
      final err = decodeMessage(const ErrorMessage(5).encode());
      expect((err as ErrorMessage).code, 5);
      expect(err.errorCode, StowErrorCode.permissionDenied);
    });

    test('Update', () {
      final upd = decodeMessage(const Update(itemId: 9, value: 1234).encode());
      expect(upd, isA<Update>());
      expect((upd as Update).itemId, 9);
      expect(upd.value, 1234);
    });

    test('MultiGet round-trip', () {
      final req = decodeMessage(MultiGetRequest([1, 2, 3]).encode());
      expect((req as MultiGetRequest).itemIds, [1, 2, 3]);
      final resp = decodeMessage(MultiGetResponse([
        MapEntry(1, 'a'),
        MapEntry(2, 99),
      ]).encode());
      expect((resp as MultiGetResponse).items.length, 2);
      expect(resp.items[0].key, 1);
      expect(resp.items[0].value, 'a');
    });

    test('MultiSet round-trip', () {
      final req = decodeMessage(MultiSetRequest([
        MapEntry(1, 'a'),
        MapEntry(2, 99),
      ]).encode());
      expect((req as MultiSetRequest).items.length, 2);
    });

    test('Sub/Unsub', () {
      expect((decodeMessage(const SubscribeRequest(1).encode()) as SubscribeRequest).itemId, 1);
      expect((decodeMessage(const UnsubscribeRequest(1).encode()) as UnsubscribeRequest).itemId, 1);
    });
  });

  test('decode rejects unknown message id', () {
    final framed = const GetRequest(0).encode();
    // Tamper: change msg id to 99
    final raw = Uint8List.fromList([0x82, 0x18, 99, ...framed.sublist(2)]);
    expect(() => decodeMessage(raw), throwsA(isA<StowProtocolError>()));
  });
}
