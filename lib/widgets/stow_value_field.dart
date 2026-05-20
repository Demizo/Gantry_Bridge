import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stow_client/stow_client.dart';

/// Holds the current parsed value of a [StowValueField] (or null on invalid).
///
/// Each [StowItemTile] owns one of these and reads `value` when the user
/// presses the Set button.
class ValueHolder extends ChangeNotifier {
  Object? _value;
  String? _error;

  Object? get value => _value;
  String? get error => _error;
  bool get isValid => _error == null;

  void update(Object? v, [String? error]) {
    _value = v;
    _error = error;
    notifyListeners();
  }
}

class StowValueField extends StatefulWidget {
  final ItemDescription item;
  final ValueHolder holder;
  final bool enabled;

  /// For struct sub-fields, the encoded type/constraints differ from the
  /// outer item, pass them explicitly here.
  final ItemType? overrideType;
  final Constraints? overrideConstraints;
  final Object? overrideDefault;

  const StowValueField({
    super.key,
    required this.item,
    required this.holder,
    this.enabled = true,
    this.overrideType,
    this.overrideConstraints,
    this.overrideDefault,
  });

  @override
  State<StowValueField> createState() => _StowValueFieldState();
}

class _StowValueFieldState extends State<StowValueField> {
  late TextEditingController _controller;
  int? _enumValue;

  ItemType get _type => widget.overrideType ?? widget.item.type;
  Constraints get _constraints =>
      widget.overrideConstraints ?? widget.item.constraints;
  Object? get _default => widget.overrideDefault ?? widget.item.defaultValue;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _initFromDefault();
  }

  void _initFromDefault() {
    switch (_type) {
      case ItemType.enum_:
        final c = _constraints as EnumConstraints;
        final def = _default is int
            ? _default as int
            : (c.values.isNotEmpty ? c.values.first.value : 0);
        _enumValue = def;
        widget.holder.update(def);
        break;
      case ItemType.byteArray:
      case ItemType.buffer:
        if (_default is List<int>) {
          _controller.text = _toHex(Uint8List.fromList(_default as List<int>));
        }
        _parseAndUpdate(_controller.text);
        break;
      case ItemType.struct_:
        // Sub-fields handle their own values; the parent doesn't drive a value.
        break;
      default:
        if (_default != null) {
          _controller.text = _default.toString();
        }
        _parseAndUpdate(_controller.text);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _toHex(Uint8List bytes) {
    final buf = StringBuffer();
    for (var i = 0; i < bytes.length; i++) {
      if (i > 0) buf.write(' ');
      buf.write(bytes[i].toRadixString(16).padLeft(2, '0').toUpperCase());
    }
    return buf.toString();
  }

  Uint8List? _parseHex(String value) {
    final cleaned = value.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return Uint8List(0);
    if (cleaned.length.isOdd) return null;
    final out = Uint8List(cleaned.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      final byte = int.tryParse(cleaned.substring(i * 2, i * 2 + 2), radix: 16);
      if (byte == null) return null;
      out[i] = byte;
    }
    return out;
  }

  void _parseAndUpdate(String text) {
    final c = _constraints;
    try {
      switch (_type) {
        case ItemType.int_:
          if (text.isEmpty) {
            widget.holder.update(null, 'Required');
            return;
          }
          final v = int.tryParse(text);
          if (v == null) {
            widget.holder.update(null, 'Not an integer');
            return;
          }
          final ic = c as IntConstraints;
          if (v < ic.min || v > ic.max) {
            widget.holder.update(null, 'Must be ${ic.min}..${ic.max}');
            return;
          }
          widget.holder.update(v);
          return;
        case ItemType.float_:
          if (text.isEmpty) {
            widget.holder.update(null, 'Required');
            return;
          }
          final v = double.tryParse(text);
          if (v == null) {
            widget.holder.update(null, 'Not a number');
            return;
          }
          final fc = c as FloatConstraints;
          if (v < fc.min || v > fc.max) {
            widget.holder.update(null, 'Must be ${fc.min}..${fc.max}');
            return;
          }
          widget.holder.update(v);
          return;
        case ItemType.string_:
          final lc = c as LengthConstraints;
          if (text.length < lc.minLen || text.length > lc.maxLen) {
            widget.holder.update(null, 'Length ${lc.minLen}..${lc.maxLen}');
            return;
          }
          widget.holder.update(text);
          return;
        case ItemType.byteArray:
        case ItemType.buffer:
          final bytes = _parseHex(text);
          if (bytes == null) {
            widget.holder.update(null, 'Invalid hex');
            return;
          }
          final lc = c as LengthConstraints;
          if (bytes.length < lc.minLen || bytes.length > lc.maxLen) {
            widget.holder.update(null, 'Length ${lc.minLen}..${lc.maxLen} bytes');
            return;
          }
          widget.holder.update(bytes);
          return;
        case ItemType.enum_:
          widget.holder.update(_enumValue);
          return;
        case ItemType.struct_:
          return;
      }
    } catch (e) {
      widget.holder.update(null, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    switch (_type) {
      case ItemType.int_:
        return _buildText(
          keyboardType: const TextInputType.numberWithOptions(signed: true),
          formatters: [FilteringTextInputFormatter.allow(RegExp(r'[\-0-9]'))],
        );
      case ItemType.float_:
        return _buildText(
          keyboardType: const TextInputType.numberWithOptions(
            signed: true,
            decimal: true,
          ),
          formatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\-0-9.eE]')),
          ],
        );
      case ItemType.string_:
        return _buildText();
      case ItemType.byteArray:
      case ItemType.buffer:
        return _buildText(
          formatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Fa-f\s]')),
          ],
        );
      case ItemType.enum_:
        return _buildEnum();
      case ItemType.struct_:
        return const SizedBox.shrink();
    }
  }

  Widget _buildText({
    TextInputType? keyboardType,
    List<TextInputFormatter>? formatters,
  }) {
    return ListenableBuilder(
      listenable: widget.holder,
      builder: (context, _) {
        return TextField(
          controller: _controller,
          enabled: widget.enabled,
          keyboardType: keyboardType,
          inputFormatters: formatters,
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            hintText: _hintText(),
            errorText: widget.holder.error,
          ),
          onChanged: _parseAndUpdate,
        );
      },
    );
  }

  String? _hintText() {
    if (_type == ItemType.byteArray || _type == ItemType.buffer) {
      final d = _default;
      if (d is! List<int>) return null;
      if (d.isEmpty) return 'NULL';
      return _toHex(Uint8List.fromList(d));
    }
    return _default?.toString();
  }

  Widget _buildEnum() {
    final c = _constraints as EnumConstraints;
    return DropdownButtonFormField<int>(
      isDense: true,
      initialValue: _enumValue,
      decoration: const InputDecoration(
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: [
        for (final ev in c.values)
          DropdownMenuItem(value: ev.value, child: Text(ev.name)),
      ],
      onChanged: widget.enabled
          ? (v) {
              setState(() => _enumValue = v);
              widget.holder.update(v);
            }
          : null,
    );
  }
}
