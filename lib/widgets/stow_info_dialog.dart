import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stow_client/stow_client.dart';

class StowInfoDialog extends StatelessWidget {
  /// When set, this is a struct sub-field info dialog, show only the
  /// constraints + default of the field.
  final String? fieldName;
  final ItemType type;
  final Constraints constraints;
  final Object? defaultValue;

  // Top-level item context (omitted for sub-fields).
  final Storage? storage;
  final List<String>? readPerm;
  final List<String>? writePerm;
  final List<String>? categories;

  const StowInfoDialog._({
    required this.type,
    required this.constraints,
    required this.defaultValue,
    this.fieldName,
    this.storage,
    this.readPerm,
    this.writePerm,
    this.categories,
  });

  factory StowInfoDialog.forItem(ItemDescription item) {
    return StowInfoDialog._(
      type: item.type,
      constraints: item.constraints,
      defaultValue: item.defaultValue,
      storage: item.storage,
      readPerm: item.readPerm,
      writePerm: item.writePerm,
      categories: item.categories,
    );
  }

  factory StowInfoDialog.forStructField(StructField field, Object? defaultValue) {
    return StowInfoDialog._(
      type: field.type,
      constraints: field.constraints,
      defaultValue: defaultValue,
      fieldName: field.name,
    );
  }

  bool get _isStructRoot => fieldName == null && type == ItemType.struct_;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    if (fieldName != null) {
      rows.add(_KV(label: 'Field', value: fieldName!));
    }
    if (storage != null) {
      rows.add(_KV(label: 'Storage', value: storage!.wire));
      rows.add(_KV(label: 'Read roles', value: _formatRoles(readPerm!)));
      rows.add(_KV(label: 'Write roles', value: _formatRoles(writePerm!)));
    }
    if (categories != null) {
      rows.add(_KV(label: 'Categories', value: _formatCategories(categories!)));
    }
    if (!_isStructRoot) {
      rows.add(_KV(
        label: 'Constraints',
        value: _formatConstraints(type, constraints),
      ));
      final defaultText = _formatDefault(type, defaultValue);
      rows.add(_KV(
        label: 'Default',
        value: defaultText,
        trailing: defaultValue == null
            ? null
            : IconButton(
                icon: const Icon(Icons.copy_outlined, size: 18),
                tooltip: 'Copy',
                onPressed: () => _copy(context, defaultText),
              ),
      ));
    }
    return AlertDialog(
      title: Text(fieldName != null ? 'Field info' : 'Item info'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rows,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  void _copy(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied')));
  }

  String _formatRoles(List<String> roles) =>
      roles.isEmpty ? '(firmware-only)' : roles.join(', ');

  String _formatCategories(List<String> cats) =>
      cats.isEmpty ? '(none)' : cats.join(', ');

  String _formatConstraints(ItemType type, Constraints c) {
    switch (type) {
      case ItemType.enum_:
        return '${(c as EnumConstraints).values.length} values';
      case ItemType.int_:
        final ic = c as IntConstraints;
        return '${ic.min}..${ic.max}';
      case ItemType.float_:
        final fc = c as FloatConstraints;
        return '${fc.min}..${fc.max}';
      case ItemType.string_:
      case ItemType.byteArray:
      case ItemType.buffer:
        final lc = c as LengthConstraints;
        return 'length ${lc.minLen}..${lc.maxLen}';
      case ItemType.struct_:
        return '${(c as StructConstraints).fields.length} fields';
    }
  }

  String _formatDefault(ItemType type, Object? value) {
    if (value == null) return '(none)';
    if (type == ItemType.byteArray || type == ItemType.buffer) {
      if (value is List<int>) {
        if (value.isEmpty) return 'NULL';
        final bytes = Uint8List.fromList(value);
        return bytes
            .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
            .join(' ');
      }
    }
    return value.toString();
  }
}

class _KV extends StatelessWidget {
  final String label;
  final String value;
  final Widget? trailing;
  const _KV({required this.label, required this.value, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: Text(value)),
          ?trailing,
        ],
      ),
    );
  }
}
