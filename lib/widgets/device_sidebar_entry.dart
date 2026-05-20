import 'package:flutter/material.dart';
import '../models/device.dart';

class DeviceSidebarEntry extends StatelessWidget {
  final ConnectedDevice device;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const DeviceSidebarEntry({
    super.key,
    required this.device,
    required this.selected,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: selected,
      onTap: onTap,
      leading: Icon(
        device.type == DeviceType.serial ? Icons.usb : Icons.bluetooth,
      ),
      title: Text(device.displayName, overflow: TextOverflow.ellipsis),
      subtitle: Text(device.subtitle, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        icon: const Icon(Icons.close, size: 18),
        tooltip: 'Disconnect and remove',
        onPressed: onRemove,
      ),
    );
  }
}
