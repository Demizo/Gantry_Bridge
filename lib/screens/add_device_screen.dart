import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import 'ble_scan_screen.dart';
import 'serial_port_list_screen.dart';

class AddDeviceScreen extends StatelessWidget {
  const AddDeviceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!Platform.isAndroid) ...[
            ElevatedButton.icon(
              icon: const Icon(Icons.usb),
              label: const Text('Serial'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SerialPortListScreen()),
              ),
            ),
            const SizedBox(height: 16),
          ],
          ElevatedButton.icon(
            icon: const Icon(Icons.bluetooth),
            label: const Text('Bluetooth LE'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BleScanScreen()),
            ),
          ),
        ],
      ),
    );
  }
}
