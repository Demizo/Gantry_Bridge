import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:stow_client/stow_client.dart';

import '../controllers/stow_items_controller.dart';
import '../stow/roles.dart';
import 'stow_info_dialog.dart';
import 'stow_value_field.dart';

class StowItemTile extends StatefulWidget {
  final ItemDescription item;
  final StowItemsController controller;

  const StowItemTile({
    super.key,
    required this.item,
    required this.controller,
  });

  @override
  State<StowItemTile> createState() => _StowItemTileState();
}

class _StowItemTileState extends State<StowItemTile> {
  late ValueHolder _holder;
  // For struct items: holders for each sub-field.
  Map<String, ValueHolder>? _subHolders;

  @override
  void initState() {
    super.initState();
    _holder = ValueHolder();
    if (widget.item.type == ItemType.struct_) {
      final s = widget.item.constraints as StructConstraints;
      _subHolders = {for (final f in s.fields) f.name: ValueHolder()};
    }
  }

  @override
  void dispose() {
    _holder.dispose();
    _subHolders?.values.forEach((h) => h.dispose());
    super.dispose();
  }

  bool get _canRead => widget.item.canRead(kSessionRole);
  bool get _canWrite => widget.item.canWrite(kSessionRole);

  Future<void> _doGet() async {
    final err = await widget.controller.getOne(widget.item.name);
    if (err != null && mounted) _toast(err);
  }

  Future<void> _doSet() async {
    Object? value;
    if (widget.item.type == ItemType.struct_) {
      final out = <String, Object?>{};
      for (final entry in _subHolders!.entries) {
        if (!entry.value.isValid) {
          _toast('Field "${entry.key}" invalid: ${entry.value.error ?? ''}');
          return;
        }
        out[entry.key] = entry.value.value;
      }
      value = out;
    } else {
      if (!_holder.isValid) {
        _toast(_holder.error ?? 'Invalid value');
        return;
      }
      value = _holder.value;
    }
    final err = await widget.controller.setOne(widget.item.name, value);
    if (err != null && mounted) _toast(err);
  }

  Future<void> _toggleSub() async {
    final err = await widget.controller.toggleSubscription(widget.item.name);
    if (err != null && mounted) _toast(err);
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showInfo() {
    showDialog<void>(
      context: context,
      builder: (_) => StowInfoDialog.forItem(widget.item),
    );
  }

  void _copyValue(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isStruct = widget.item.type == ItemType.struct_;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(theme),
            if (!isStruct) ...[
              const SizedBox(height: 6),
              _buildValueRow(
                theme,
                _readTimeText(),
                _formattedItemValue(),
              ),
              const SizedBox(height: 8),
              _buildScalarInputRow(),
            ] else ...[
              const SizedBox(height: 4),
              _buildStructBody(theme),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    return Row(
      children: [
        Expanded(
          child: Text(
            widget.item.name,
            style: theme.textTheme.titleMedium,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            widget.item.type.wire,
            style: theme.textTheme.labelSmall,
          ),
        ),
        IconButton(
          icon: const Icon(Icons.info_outline),
          tooltip: 'Info',
          onPressed: _showInfo,
        ),
      ],
    );
  }

  String _readTimeText() {
    final state = widget.controller.stateFor(widget.item.id);
    return state.lastReadAt == null
        ? 'Never read'
        : _formatTime(state.lastReadAt!);
  }

  String _formattedItemValue() {
    final state = widget.controller.stateFor(widget.item.id);
    if (state.lastReadAt == null) return '';
    return _formatTypedValue(
        widget.item.type, widget.item.constraints, state.lastValue);
  }

  Widget _buildValueRow(ThemeData theme, String timeText, String valueText) {
    final hasValue = valueText.isNotEmpty;
    final timeStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(timeText, style: timeStyle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SelectableText(
              hasValue ? valueText : '—',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              maxLines: null,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.copy_outlined, size: 18),
          tooltip: 'Copy value',
          onPressed: hasValue ? () => _copyValue(valueText) : null,
        ),
      ],
    );
  }

  Widget _buildScalarInputRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: StowValueField(
            item: widget.item,
            holder: _holder,
            enabled: _canWrite,
          ),
        ),
        const SizedBox(width: 8),
        ..._buildActionButtons(),
      ],
    );
  }

  Widget _buildStructBody(ThemeData theme) {
    final s = widget.item.constraints as StructConstraints;
    final defaults = widget.item.defaultValue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: _buildActionButtons(),
        ),
        for (var i = 0; i < s.fields.length; i++)
          _buildStructFieldTile(theme, s.fields[i], _defaultFor(defaults, i), i),
      ],
    );
  }

  Object? _defaultFor(Object? structDefault, int index) {
    if (structDefault is List && index < structDefault.length) {
      return structDefault[index];
    }
    return null;
  }

  Object? _fieldLastValue(StructField field, int index) {
    final state = widget.controller.stateFor(widget.item.id);
    final v = state.lastValue;
    if (v is Map) return v[field.name];
    if (v is List && index < v.length) return v[index];
    return null;
  }

  Widget _buildStructFieldTile(
      ThemeData theme, StructField field, Object? defaultValue, int index) {
    final holder = _subHolders![field.name]!;
    final state = widget.controller.stateFor(widget.item.id);
    final hasValue = state.lastReadAt != null;
    final fieldValue = _fieldLastValue(field, index);
    final fieldValueText = hasValue
        ? _formatTypedValue(field.type, field.constraints, fieldValue)
        : '';
    final fieldTimeText = hasValue ? _formatTime(state.lastReadAt!) : 'Never read';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  field.name,
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.info_outline, size: 18),
                tooltip: 'Field info',
                visualDensity: VisualDensity.compact,
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => StowInfoDialog.forStructField(field, defaultValue),
                ),
              ),
            ],
          ),
          _buildValueRow(theme, fieldTimeText, fieldValueText),
          const SizedBox(height: 6),
          StowValueField(
            item: widget.item,
            holder: holder,
            overrideType: field.type,
            overrideConstraints: field.constraints,
            overrideDefault: defaultValue,
            enabled: _canWrite,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildActionButtons() {
    final state = widget.controller.stateFor(widget.item.id);
    return [
      IconButton(
        icon: const Icon(Icons.download),
        tooltip: 'Get',
        onPressed: (_canRead && !state.busy) ? _doGet : null,
      ),
      IconButton(
        icon: const Icon(Icons.upload),
        tooltip: 'Set',
        onPressed: (_canWrite && !state.busy) ? _doSet : null,
      ),
      IconButton(
        icon: Icon(state.subscribed
            ? Icons.notifications_active
            : Icons.notifications_none),
        tooltip: state.subscribed ? 'Unsubscribe' : 'Subscribe',
        onPressed: (_canRead && !state.busy) ? _toggleSub : null,
      ),
    ];
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final isToday = now.year == dt.year && now.month == dt.month && now.day == dt.day;
    if (isToday) return DateFormat.Hms().format(dt);
    return DateFormat('yyyy-MM-dd HH:mm:ss').format(dt);
  }

  String _formatTypedValue(ItemType type, Constraints constraints, Object? value) {
    if (value == null) return '(no value)';
    if (type == ItemType.byteArray || type == ItemType.buffer) {
      List<int>? bytes;
      if (value is Uint8List) {
        bytes = value;
      } else if (value is List<int>) {
        bytes = value;
      }
      if (bytes != null) {
        if (bytes.isEmpty) return 'NULL';
        return bytes
            .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
            .join(' ');
      }
    }
    if (type == ItemType.enum_) {
      final c = constraints as EnumConstraints;
      for (final ev in c.values) {
        if (ev.value == value) return ev.name;
      }
    }
    if (type == ItemType.struct_) {
      final s = constraints as StructConstraints;
      if (value is Map) {
        final parts = <String>[];
        for (final f in s.fields) {
          parts.add('${f.name}=${_formatTypedValue(f.type, f.constraints, value[f.name])}');
        }
        return parts.join(', ');
      }
      if (value is List) {
        final parts = <String>[];
        for (var i = 0; i < s.fields.length && i < value.length; i++) {
          final f = s.fields[i];
          parts.add('${f.name}=${_formatTypedValue(f.type, f.constraints, value[i])}');
        }
        return parts.join(', ');
      }
    }
    return value.toString();
  }
}
