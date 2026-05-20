import 'dart:typed_data';

import 'package:stow_client/stow_client.dart';
import 'package:test/test.dart';

Uint8List _b(List<int> bytes) => Uint8List.fromList(bytes);

void main() {
  group('cobsEncode', () {
    test('empty input', () {
      // Empty payload still needs the leading length byte + frame delimiter.
      expect(cobsEncode(_b([])), _b([0x01, 0x00]));
    });

    test('single zero', () {
      expect(cobsEncode(_b([0x00])), _b([0x01, 0x01, 0x00]));
    });

    test('non-zero bytes', () {
      expect(cobsEncode(_b([0x01, 0x02, 0x03])),
          _b([0x04, 0x01, 0x02, 0x03, 0x00]));
    });

    test('zero in middle', () {
      expect(cobsEncode(_b([0x01, 0x00, 0x02])),
          _b([0x02, 0x01, 0x02, 0x02, 0x00]));
    });

    test('round-trip non-trivial payload', () {
      final payload = _b([1, 2, 0, 3, 4, 5, 0, 0, 6, 7]);
      final encoded = cobsEncode(payload);
      expect(encoded.last, 0);
      final stripped = encoded.sublist(0, encoded.length - 1);
      expect(cobsDecode(stripped), payload);
    });

    test('round-trip 254-byte run (no overflow)', () {
      final payload = Uint8List(254);
      for (var i = 0; i < payload.length; i++) {
        payload[i] = 0xAA;
      }
      final encoded = cobsEncode(payload);
      final stripped = encoded.sublist(0, encoded.length - 1);
      expect(cobsDecode(stripped), payload);
    });

    test('round-trip 255-byte run (FF overflow)', () {
      final payload = Uint8List(255);
      for (var i = 0; i < payload.length; i++) {
        payload[i] = 0xAA;
      }
      final encoded = cobsEncode(payload);
      final stripped = encoded.sublist(0, encoded.length - 1);
      expect(cobsDecode(stripped), payload);
    });

    test('round-trip 600-byte mixed payload', () {
      final payload = Uint8List(600);
      for (var i = 0; i < payload.length; i++) {
        payload[i] = i % 256;
      }
      final encoded = cobsEncode(payload);
      final stripped = encoded.sublist(0, encoded.length - 1);
      expect(cobsDecode(stripped), payload);
    });
  });

  group('cobsDecode', () {
    test('rejects zero byte in middle', () {
      expect(() => cobsDecode(_b([0x02, 0x01, 0x00, 0x01])),
          throwsA(isA<FormatException>()));
    });

    test('rejects truncated frame', () {
      expect(() => cobsDecode(_b([0x05, 0x01])),
          throwsA(isA<FormatException>()));
    });
  });
}
