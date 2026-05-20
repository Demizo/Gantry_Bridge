import 'dart:typed_data';

import 'package:cbor/simple.dart';

enum ItemType {
  enum_('Enum'),
  int_('Int'),
  float_('Float'),
  string_('String'),
  byteArray('Byte Array'),
  buffer('Buffer'),
  struct_('Struct');

  final String wire;
  const ItemType(this.wire);

  static ItemType fromWire(String wire) {
    for (final t in ItemType.values) {
      if (t.wire == wire) return t;
    }
    throw ArgumentError('Unknown item type: $wire');
  }
}

enum Storage {
  ephemeral('Ephemeral'),
  persistent('Persistent'),
  tofu('TOFU');

  final String wire;
  const Storage(this.wire);

  static Storage fromWire(String wire) {
    for (final s in Storage.values) {
      if (s.wire == wire) return s;
    }
    throw ArgumentError('Unknown storage type: $wire');
  }
}

sealed class Constraints {
  const Constraints();
}

class EnumValue {
  final int value;
  final String name;
  const EnumValue(this.value, this.name);
}

class EnumConstraints extends Constraints {
  final List<EnumValue> values;
  const EnumConstraints(this.values);
}

class IntConstraints extends Constraints {
  final int min;
  final int max;
  const IntConstraints({required this.min, required this.max});
}

class FloatConstraints extends Constraints {
  final double min;
  final double max;
  const FloatConstraints({required this.min, required this.max});
}

class LengthConstraints extends Constraints {
  final int minLen;
  final int maxLen;
  const LengthConstraints({required this.minLen, required this.maxLen});
}

class StructField {
  final String name;
  final ItemType type;
  final Constraints constraints;
  const StructField({
    required this.name,
    required this.type,
    required this.constraints,
  });
}

class StructConstraints extends Constraints {
  final List<StructField> fields;
  const StructConstraints(this.fields);
}

class ItemDescription {
  final int id;
  final String name;
  final List<String> categories;
  final Storage storage;
  final List<String> readPerm;
  final List<String> writePerm;
  final ItemType type;
  final Object? defaultValue;
  final Constraints constraints;

  const ItemDescription({
    required this.id,
    required this.name,
    required this.categories,
    required this.storage,
    required this.readPerm,
    required this.writePerm,
    required this.type,
    required this.defaultValue,
    required this.constraints,
  });

  bool canRead(String role) => readPerm.contains(role);
  bool canWrite(String role) => writePerm.contains(role);
}

// ---------------------------------------------------------------------------
// Parsing
// ---------------------------------------------------------------------------

Map<String, Object?> _asStringMap(Object? raw) {
  if (raw is! Map) {
    throw FormatException('Expected CBOR map, got $raw');
  }
  return raw.map((k, v) => MapEntry(k.toString(), v));
}

Constraints _parseConstraints(ItemType type, Object? raw) {
  switch (type) {
    case ItemType.enum_:
      if (raw is! List) {
        throw FormatException('Enum constraints must be a list');
      }
      return EnumConstraints([
        for (final entry in raw)
          () {
            final m = _asStringMap(entry);
            return EnumValue(
              (m['value'] as num).toInt(),
              m['name'].toString(),
            );
          }(),
      ]);
    case ItemType.int_:
      final m = _asStringMap(raw);
      return IntConstraints(
        min: (m['min'] as num).toInt(),
        max: (m['max'] as num).toInt(),
      );
    case ItemType.float_:
      final m = _asStringMap(raw);
      return FloatConstraints(
        min: (m['min'] as num).toDouble(),
        max: (m['max'] as num).toDouble(),
      );
    case ItemType.string_:
    case ItemType.byteArray:
    case ItemType.buffer:
      final m = _asStringMap(raw);
      return LengthConstraints(
        minLen: (m['min_len'] as num).toInt(),
        maxLen: (m['max_len'] as num).toInt(),
      );
    case ItemType.struct_:
      if (raw is! List) {
        throw FormatException('Struct constraints must be a list of fields');
      }
      return StructConstraints([
        for (final entry in raw)
          () {
            final m = _asStringMap(entry);
            final fType = ItemType.fromWire(m['type'].toString());
            return StructField(
              name: m['name'].toString(),
              type: fType,
              constraints: _parseConstraints(fType, m['constraints']),
            );
          }(),
      ]);
  }
}

ItemDescription _parseItem(Object? raw) {
  final m = _asStringMap(raw);
  final type = ItemType.fromWire(m['type'].toString());
  return ItemDescription(
    id: (m['id'] as num).toInt(),
    name: m['name'].toString(),
    categories: [for (final c in (m['categories'] as List? ?? const [])) c.toString()],
    storage: Storage.fromWire(m['storage'].toString()),
    readPerm: [for (final r in (m['read_perm'] as List? ?? const [])) r.toString()],
    writePerm: [for (final r in (m['write_perm'] as List? ?? const [])) r.toString()],
    type: type,
    defaultValue: m['default'],
    constraints: _parseConstraints(type, m['constraints']),
  );
}

List<ItemDescription> parseDescription(Uint8List blob) {
  final decoded = cbor.decode(blob);
  if (decoded is! List) {
    throw FormatException('Description blob must decode to a CBOR list');
  }
  return [for (final entry in decoded) _parseItem(entry)];
}

// ---------------------------------------------------------------------------
// Value codec
// ---------------------------------------------------------------------------

Object? decodeValue(ItemType type, Constraints constraints, Object? value) {
  switch (type) {
    case ItemType.struct_:
      if (constraints is! StructConstraints) {
        throw ArgumentError('STRUCT decode requires StructConstraints');
      }
      if (value is! List) {
        throw FormatException('STRUCT value must be a CBOR list');
      }
      if (value.length != constraints.fields.length) {
        throw FormatException(
          'STRUCT field count mismatch: got ${value.length}, expected ${constraints.fields.length}',
        );
      }
      final out = <String, Object?>{};
      for (var i = 0; i < value.length; i++) {
        final f = constraints.fields[i];
        out[f.name] = decodeValue(f.type, f.constraints, value[i]);
      }
      return out;
    case ItemType.byteArray:
    case ItemType.buffer:
      if (value is Uint8List) return value;
      if (value is List<int>) return Uint8List.fromList(value);
      throw FormatException('${type.wire} value must be a byte string');
    case ItemType.string_:
      return value.toString();
    case ItemType.float_:
      return _round4((value as num).toDouble());
    case ItemType.int_:
    case ItemType.enum_:
      return (value as num).toInt();
  }
}

Object? encodeValue(ItemType type, Constraints constraints, Object? value) {
  switch (type) {
    case ItemType.struct_:
      if (constraints is! StructConstraints) {
        throw ArgumentError('STRUCT encode requires StructConstraints');
      }
      List<Object?> ordered;
      if (value is Map) {
        ordered = [for (final f in constraints.fields) value[f.name]];
      } else if (value is List) {
        if (value.length != constraints.fields.length) {
          throw FormatException('STRUCT list value must match field count');
        }
        ordered = value;
      } else {
        throw FormatException('STRUCT value must be a dict or list');
      }
      final out = <Object?>[];
      for (var i = 0; i < constraints.fields.length; i++) {
        final f = constraints.fields[i];
        out.add(encodeValue(f.type, f.constraints, ordered[i]));
      }
      return out;
    case ItemType.byteArray:
    case ItemType.buffer:
      if (value is Uint8List) return value;
      if (value is List<int>) return Uint8List.fromList(value);
      throw FormatException('${type.wire} value must be bytes or a list of ints');
    case ItemType.string_:
      return value.toString();
    case ItemType.float_:
      return _round4((value as num).toDouble());
    case ItemType.int_:
    case ItemType.enum_:
      return (value as num).toInt();
  }
}

double _round4(double v) {
  return (v * 10000).round() / 10000;
}
