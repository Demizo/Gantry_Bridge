import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/device_manager.dart';
import 'device_sidebar_entry.dart';

class DeviceSidebar extends StatelessWidget {
  const DeviceSidebar({super.key});

  @override
  Widget build(BuildContext context) {
    final manager = context.watch<DeviceManager>();
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListView(
        children: [
          _AddDeviceEntry(selected: manager.selectedIndex == 0),
          const Divider(height: 1),
          ...manager.devices.asMap().entries.map((entry) {
            final deviceIndex = entry.key + 1;
            return DeviceSidebarEntry(
              device: entry.value,
              selected: manager.selectedIndex == deviceIndex,
              onTap: () => manager.selectPage(deviceIndex),
              onRemove: () => manager.removeDevice(entry.value.id),
            );
          }),
        ],
      ),
    );
  }
}

class _AddDeviceEntry extends StatelessWidget {
  final bool selected;

  const _AddDeviceEntry({required this.selected});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.add_circle_outline),
      title: const Text('Add Device'),
      selected: selected,
      onTap: () => context.read<DeviceManager>().selectPage(0),
    );
  }
}
