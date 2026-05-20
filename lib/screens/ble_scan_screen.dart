import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:universal_ble/universal_ble.dart' hide BleDevice, BleService;

import '../models/device.dart';
import '../services/ble_service.dart';
import '../services/device_manager.dart';
import '../widgets/ble_device_tile.dart';

class BleScanScreen extends StatefulWidget {
  const BleScanScreen({super.key});

  @override
  State<BleScanScreen> createState() => _BleScanScreenState();
}

class _BleScanScreenState extends State<BleScanScreen> {
  static const _staleAfter = Duration(seconds: 10);

  final TextEditingController _filterController = TextEditingController();
  String _filter = '';
  Timer? _filterDebounce;
  Timer? _ageTicker;
  String? _error;

  // Captured in didChangeDependencies so we can safely use them in dispose
  // without touching context after the tree is unmounted.
  BleService? _bleService;
  DeviceManager? _deviceManager;

  @override
  void initState() {
    super.initState();
    _filterController.addListener(_onFilterChanged);
    // Repaint once per second so the stale-greying updates without needing a
    // new advert event.
    _ageTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    // Defer to after the first frame so the notifyListeners() inside
    // clearDiscoveries() doesn't fire while ancestors are still building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bleService?.clearDiscoveries();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bleService = context.read<BleService>();
    _deviceManager = context.read<DeviceManager>();
  }

  @override
  void dispose() {
    _filterDebounce?.cancel();
    _ageTicker?.cancel();
    _filterController.dispose();
    // Stop scanning if the user backs out of the screen.
    final service = _bleService;
    if (service != null && service.scanning) {
      service.stopScan();
    }
    super.dispose();
  }

  void _onFilterChanged() {
    _filterDebounce?.cancel();
    _filterDebounce = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      setState(() => _filter = _filterController.text.trim().toLowerCase());
    });
  }

  Future<void> _toggleScan(BleService service) async {
    setState(() => _error = null);
    try {
      if (service.scanning) {
        await service.stopScan();
      } else {
        await service.startScan();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _connect(BleScanEntry entry) {
    final service = _bleService;
    final manager = _deviceManager;
    if (service == null || manager == null) return;
    // Kick off the connect attempt and switch to the new device's page right
    // away — the DeviceScreen will show its own connecting/error UI.
    if (service.scanning) {
      // Don't await: we want the navigation to happen immediately.
      service.stopScan();
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    manager.addBleDevice(entry).catchError((Object e) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Failed to connect: $e')),
      );
    });
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Iterable<BleScanEntry> _visibleEntries(
    List<BleScanEntry> all,
    Set<String> hiddenIds,
  ) {
    return all.where((e) {
      if (hiddenIds.contains(e.deviceId)) return false;
      if (_filter.isEmpty) return true;
      final name = (e.name ?? '').toLowerCase();
      final id = e.deviceId.toLowerCase();
      return name.contains(_filter) || id.contains(_filter);
    });
  }

  Widget _buildAvailabilityBanner(BleService service) {
    if (service.availability == AvailabilityState.poweredOn) {
      return const SizedBox.shrink();
    }
    String message = '';
    String? actionLabel;
    VoidCallback? action;
    switch (service.availability) {
      case AvailabilityState.unknown:
        message = 'Checking Bluetooth state…';
      case AvailabilityState.unsupported:
        message = 'Bluetooth Low Energy is not supported on this device.';
      case AvailabilityState.unauthorized:
        message = 'Bluetooth permission is required to scan for devices.';
        actionLabel = 'Grant permission';
        action = () => service.ensurePermissions();
      case AvailabilityState.poweredOff:
        message = 'Bluetooth is turned off.';
        if (!kIsWeb && (Platform.isAndroid || Platform.isLinux)) {
          actionLabel = 'Enable';
          action = () => service.enableBluetooth();
        }
      case AvailabilityState.resetting:
        message = 'Bluetooth is restarting…';
      case AvailabilityState.poweredOn:
        return const SizedBox.shrink();
    }
    return MaterialBanner(
      content: Text(message),
      leading: const Icon(Icons.bluetooth_disabled),
      actions: [
        if (action != null)
          TextButton(onPressed: action, child: Text(actionLabel!))
        else
          const SizedBox.shrink(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<BleService>();
    final manager = context.watch<DeviceManager>();
    final canScan = service.isPoweredOn;
    final hiddenIds = {
      for (final d in manager.devices)
        if (d is BleDevice) d.address,
    };
    final entries = _visibleEntries(service.discoveries, hiddenIds).toList();
    final now = DateTime.now();
    final scanning = service.scanning;
    return Scaffold(
      appBar: AppBar(title: const Text('Add Bluetooth Device')),
      body: Column(
        children: [
          _buildAvailabilityBanner(service),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _filterController,
                    decoration: const InputDecoration(
                      labelText: 'Filter by name',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  icon: Icon(scanning ? Icons.stop : Icons.play_arrow),
                  label: Text(scanning ? 'Stop' : 'Scan'),
                  onPressed: canScan ? () => _toggleScan(service) : null,
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      scanning ? 'Scanning…' : 'No devices yet — start a scan.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final e = entries[index];
                      final stale = !scanning ||
                          now.difference(e.lastSeen) >= _staleAfter;
                      return BleDeviceTile(
                        entry: e,
                        stale: stale,
                        onTap: () => _connect(e),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
