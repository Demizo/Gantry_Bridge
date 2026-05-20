import 'package:flutter/material.dart';

import '../services/ble_service.dart';

/// Single row in the BLE scan list.
///
/// [stale] is computed by the parent screen (no-recent-advert OR scan stopped)
/// and forces the RSSI badge into the grey state.
class BleDeviceTile extends StatelessWidget {
  final BleScanEntry entry;
  final bool stale;
  final VoidCallback onTap;

  const BleDeviceTile({
    super.key,
    required this.entry,
    required this.stale,
    required this.onTap,
  });

  static const _greenBand = -70;
  static const _amberBand = -85;

  ({Color bg, Color fg, String label}) _rssiStyle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rssi = entry.rssi;
    if (stale || rssi == null) {
      return (
        bg: scheme.surfaceContainerHighest,
        fg: scheme.onSurfaceVariant,
        label: rssi == null ? '—' : '$rssi',
      );
    }
    if (rssi >= _greenBand) {
      return (bg: Colors.green.shade600, fg: Colors.white, label: '$rssi');
    }
    if (rssi >= _amberBand) {
      return (bg: Colors.amber.shade700, fg: Colors.white, label: '$rssi');
    }
    return (bg: Colors.red.shade600, fg: Colors.white, label: '$rssi');
  }

  String _ageLabel(DateTime now) {
    final age = now.difference(entry.lastSeen);
    if (age.inSeconds < 1) return 'just now';
    if (age.inSeconds < 60) return '${age.inSeconds}s ago';
    if (age.inMinutes < 60) return '${age.inMinutes}m ago';
    return 'long ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rssi = _rssiStyle(context);
    final name = (entry.name?.trim().isNotEmpty ?? false)
        ? entry.name!.trim()
        : 'Unknown device';
    final now = DateTime.now();
    return ListTile(
      leading: const Icon(Icons.bluetooth),
      title: Text(name),
      subtitle: Text('${entry.deviceId} · ${_ageLabel(now)}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: rssi.bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${rssi.label} dBm',
              style: theme.textTheme.labelMedium?.copyWith(
                color: rssi.fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.link),
            tooltip: 'Connect',
            onPressed: onTap,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}
