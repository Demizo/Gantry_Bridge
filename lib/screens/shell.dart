import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/device.dart';
import '../services/device_manager.dart';
import '../widgets/device_sidebar.dart';
import '../widgets/device_drawer.dart';
import 'add_device_screen.dart';
import 'device_screen.dart';

const double kWideLayoutBreakpoint = 600.0;

class AppShell extends StatelessWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= kWideLayoutBreakpoint) {
          return const _WideShell();
        } else {
          return const _NarrowShell();
        }
      },
    );
  }
}

class _WideShell extends StatelessWidget {
  const _WideShell();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          const SizedBox(width: 220, child: DeviceSidebar()),
          const VerticalDivider(width: 1, thickness: 1),
          const Expanded(child: _ActivePage()),
        ],
      ),
    );
  }
}

class _NarrowShell extends StatelessWidget {
  const _NarrowShell();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const _AppBarTitle(),
        actions: const [_AppBarConnectButton()],
      ),
      drawer: const Drawer(child: DeviceDrawer()),
      body: const _ActivePage(),
    );
  }
}

class _ActivePage extends StatelessWidget {
  const _ActivePage();

  @override
  Widget build(BuildContext context) {
    final manager = context.watch<DeviceManager>();
    final devices = manager.devices;
    // IndexedStack keeps every device page mounted so each maintains its own
    // state (search query, scroll position, fetched item values) across
    // switches. Index 0 is the Add Device screen.
    var activeIndex = manager.selectedIndex;
    if (activeIndex > devices.length) {
      activeIndex = 0;
    }
    return IndexedStack(
      index: activeIndex,
      children: [
        const AddDeviceScreen(),
        for (final device in devices)
          DeviceScreen(key: ValueKey(device.id), device: device),
      ],
    );
  }
}

class _AppBarTitle extends StatelessWidget {
  const _AppBarTitle();

  @override
  Widget build(BuildContext context) {
    final device = _selectedDevice(context);
    if (device == null) {
      return const Text('Add Device');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(device.displayName, style: const TextStyle(fontSize: 16)),
        Text(
          device.subtitle,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
        ),
      ],
    );
  }
}

class _AppBarConnectButton extends StatelessWidget {
  const _AppBarConnectButton();

  @override
  Widget build(BuildContext context) {
    final device = _selectedDevice(context);
    if (device == null) return const SizedBox.shrink();
    final isConnecting = device.status == ConnectionStatus.connecting;
    final isConnected = device.status == ConnectionStatus.connected;
    if (isConnecting) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      icon: Icon(isConnected ? Icons.link_off : Icons.link),
      tooltip: isConnected ? 'Disconnect' : 'Connect',
      onPressed: () => context.read<DeviceManager>().toggleConnection(device.id),
    );
  }
}

ConnectedDevice? _selectedDevice(BuildContext context) {
  final manager = context.watch<DeviceManager>();
  if (manager.selectedIndex == 0 || manager.devices.isEmpty) return null;
  final deviceIndex = manager.selectedIndex - 1;
  if (deviceIndex >= manager.devices.length) return null;
  return manager.devices[deviceIndex];
}
