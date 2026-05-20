import 'dart:typed_data';

import 'package:cbor/simple.dart';
import 'package:stow_client/stow_client.dart';
import 'package:test/test.dart';

Uint8List _encodeDescription(List<Object?> items) =>
    Uint8List.fromList(cbor.encode(items));

void main() {
  test('parses int item', () {
    final blob = _encodeDescription([
      {
        'id': 1,
        'name': 'temp',
        'categories': ['Sensors'],
        'storage': 'Persistent',
        'read_perm': ['Session'],
        'write_perm': <String>[],
        'type': 'Int',
        'default': 42,
        'constraints': {'min': 0, 'max': 100},
      }
    ]);
    final items = parseDescription(blob);
    expect(items.length, 1);
    final it = items[0];
    expect(it.name, 'temp');
    expect(it.id, 1);
    expect(it.categories, ['Sensors']);
    expect(it.storage, Storage.persistent);
    expect(it.canRead('Session'), true);
    expect(it.canWrite('Session'), false);
    expect(it.type, ItemType.int_);
    expect((it.constraints as IntConstraints).min, 0);
    expect((it.constraints as IntConstraints).max, 100);
    expect(it.defaultValue, 42);
  });

  test('parses enum item', () {
    final blob = _encodeDescription([
      {
        'id': 2,
        'name': 'mode',
        'categories': <String>[],
        'storage': 'Ephemeral',
        'read_perm': <String>[],
        'write_perm': <String>[],
        'type': 'Enum',
        'default': 1,
        'constraints': [
          {'value': 0, 'name': 'off'},
          {'value': 1, 'name': 'on'},
        ],
      }
    ]);
    final it = parseDescription(blob)[0];
    expect(it.type, ItemType.enum_);
    final c = it.constraints as EnumConstraints;
    expect(c.values.length, 2);
    expect(c.values[1].name, 'on');
  });

  test('parses nested struct', () {
    final blob = _encodeDescription([
      {
        'id': 3,
        'name': 'point',
        'categories': <String>[],
        'storage': 'Ephemeral',
        'read_perm': <String>[],
        'write_perm': <String>[],
        'type': 'Struct',
        'default': [1, 2],
        'constraints': [
          {
            'name': 'x',
            'type': 'Int',
            'constraints': {'min': -10, 'max': 10},
          },
          {
            'name': 'y',
            'type': 'Int',
            'constraints': {'min': -10, 'max': 10},
          },
        ],
      }
    ]);
    final it = parseDescription(blob)[0];
    final s = it.constraints as StructConstraints;
    expect(s.fields.length, 2);
    expect(s.fields[0].name, 'x');
    expect((s.fields[0].constraints as IntConstraints).min, -10);
  });

  group('value codec', () {
    test('int', () {
      final c = const IntConstraints(min: 0, max: 10);
      expect(encodeValue(ItemType.int_, c, 5), 5);
      expect(decodeValue(ItemType.int_, c, 5), 5);
    });

    test('float rounds to 4 decimals', () {
      final c = const FloatConstraints(min: 0, max: 1);
      expect(encodeValue(ItemType.float_, c, 0.123456789), 0.1235);
      expect(decodeValue(ItemType.float_, c, 0.123456789), 0.1235);
    });

    test('byte array round-trip', () {
      final c = const LengthConstraints(minLen: 0, maxLen: 8);
      final encoded = encodeValue(ItemType.byteArray, c, [1, 2, 3]);
      expect(encoded, isA<Uint8List>());
      final back = decodeValue(ItemType.byteArray, c, encoded);
      expect(back, isA<Uint8List>());
      expect(back, [1, 2, 3]);
    });

    test('struct dict <-> list', () {
      final c = StructConstraints([
        StructField(
          name: 'a',
          type: ItemType.int_,
          constraints: const IntConstraints(min: 0, max: 10),
        ),
        StructField(
          name: 'b',
          type: ItemType.string_,
          constraints: const LengthConstraints(minLen: 0, maxLen: 16),
        ),
      ]);
      final encoded = encodeValue(ItemType.struct_, c, {'a': 1, 'b': 'hi'});
      expect(encoded, [1, 'hi']);
      final decoded = decodeValue(ItemType.struct_, c, [1, 'hi']);
      expect(decoded, {'a': 1, 'b': 'hi'});
    });
  });
}
