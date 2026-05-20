import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/device_manager.dart';
import 'device_sidebar_entry.dart';

class DeviceDrawer extends StatelessWidget {
  const DeviceDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final manager = context.watch<DeviceManager>();
    return ListView(
      children: [
        DrawerHeader(
          margin: EdgeInsets.zero,
          child: Text(
            'Gantry Bridge',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        ListTile(
          leading: const Icon(Icons.add_circle_outline),
          title: const Text('Add Device'),
          selected: manager.selectedIndex == 0,
          onTap: () {
            manager.selectPage(0);
            Navigator.of(context).pop();
          },
        ),
        const Divider(height: 1),
        ...manager.devices.asMap().entries.map((entry) {
          final deviceIndex = entry.key + 1;
          return DeviceSidebarEntry(
            device: entry.value,
            selected: manager.selectedIndex == deviceIndex,
            onTap: () {
              manager.selectPage(deviceIndex);
              Navigator.of(context).pop();
            },
            onRemove: () => manager.removeDevice(entry.value.id),
          );
        }),
      ],
    );
  }
}
