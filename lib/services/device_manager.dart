import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:stow_client/stow_client.dart';
import 'package:stow_client_ble/stow_client_ble.dart';
import 'package:stow_client_uart/stow_client_uart.dart';
import 'package:uuid/uuid.dart';

import '../models/device.dart';
import 'ble_service.dart';
import 'serial_service.dart';

class DeviceManager extends ChangeNotifier {
  static const _maxReconnectAttempts = 5;
  static const _reconnectDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 16),
  ];

  final BleService _bleService;
  final List<ConnectedDevice> _devices = [];
  final DescriptionCache _descriptionCache = FileDescriptionCache();
  int selectedIndex = 0;

  DeviceManager({required BleService bleService}) : _bleService = bleService {
    _bleService.onDisconnect = _handleBleDisconnect;
  }

  List<ConnectedDevice> get devices => List.unmodifiable(_devices);

  StowClient? clientFor(String id) {
    for (final d in _devices) {
      if (d.id == id) return d.stowClient;
    }
    return null;
  }

  Future<StowClient> _buildSerialClient(SerialDevice device) async {
    final port = device.port!;
    final transport = UartTransport(port);
    final client = StowClient(transport, cache: _descriptionCache);
    try {
      await client.load();
    } catch (e) {
      await client.close();
      rethrow;
    }
    return client;
  }

  Future<StowClient> _buildBleClient(BleDevice device) async {
    final mtu = await _bleService.connectAndPrepare(device.address);
    device.mtu = mtu;
    final transport = BleTransport(device.address, mtu: mtu);
    final client = StowClient(transport, cache: _descriptionCache);
    try {
      await client.load();
    } catch (e) {
      await client.close();
      rethrow;
    }
    return client;
  }

  Future<void> addSerialDevice(String portName) async {
    final port = await SerialService.openPort(portName);
    final device = SerialDevice(
      id: const Uuid().v4(),
      name: portName,
      portName: portName,
    )
      ..port = port
      ..status = ConnectionStatus.connecting;
    _devices.add(device);
    selectedIndex = _devices.length; // 1-based: index 0 is Add Device
    notifyListeners();
    try {
      device.stowClient = await _buildSerialClient(device);
      device.status = ConnectionStatus.connected;
    } catch (e) {
      device.status = ConnectionStatus.error;
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  Future<void> addBleDevice(BleScanEntry entry) async {
    final device = BleDevice(
      id: const Uuid().v4(),
      name: entry.name?.isNotEmpty == true ? entry.name! : entry.deviceId,
      address: entry.deviceId,
    )..status = ConnectionStatus.connecting;
    _devices.add(device);
    selectedIndex = _devices.length;
    notifyListeners();
    try {
      device.stowClient = await _buildBleClient(device);
      device.status = ConnectionStatus.connected;
      device.reconnectAttempts = 0;
    } catch (e) {
      device.status = ConnectionStatus.error;
      // Roll back the BLE link if the Stow handshake failed after connecting.
      try {
        await _bleService.tearDown(device.address);
      } catch (_) {}
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  Future<void> removeDevice(String id) async {
    final index = _devices.indexWhere((d) => d.id == id);
    if (index == -1) return;
    final device = _devices[index];
    if (device is BleDevice) {
      await _bleService.tearDown(device.address);
    }
    await device.disconnect();
    _devices.removeAt(index);
    final newPageIndex = _devices.length + 1;
    if (selectedIndex > newPageIndex || selectedIndex - 1 >= _devices.length) {
      selectedIndex = _devices.isEmpty ? 0 : _devices.length;
    }
    notifyListeners();
  }

  Future<void> toggleConnection(String id) async {
    final device = _devices.firstWhere((d) => d.id == id);
    if (device.status == ConnectionStatus.connected) {
      if (device is BleDevice) {
        await _bleService.tearDown(device.address);
      }
      await device.disconnect();
    } else {
      device.status = ConnectionStatus.connecting;
      notifyListeners();
      try {
        if (device is SerialDevice) {
          device.port = await SerialService.openPort(device.portName);
          device.stowClient = await _buildSerialClient(device);
          device.status = ConnectionStatus.connected;
        } else if (device is BleDevice) {
          device.manualDisconnect = false;
          device.cancelReconnect();
          device.stowClient = await _buildBleClient(device);
          device.status = ConnectionStatus.connected;
          device.reconnectAttempts = 0;
        }
      } catch (_) {
        device.status = ConnectionStatus.error;
      }
    }
    notifyListeners();
  }

  void _handleBleDisconnect(String address, {required bool unexpected}) {
    final device = _devices.firstWhere(
      (d) => d is BleDevice && d.address == address,
      orElse: () => _NoDevice(),
    );
    if (device is _NoDevice || device is! BleDevice) return;
    final old = device.stowClient;
    device.stowClient = null;
    if (old != null) {
      // Don't await — best-effort cleanup, the transport is already dead.
      old.close().catchError((_) {});
    }
    if (!unexpected || device.manualDisconnect) {
      device.status = ConnectionStatus.disconnected;
      notifyListeners();
      return;
    }
    device.status = ConnectionStatus.connecting;
    notifyListeners();
    _scheduleReconnect(device);
  }

  void _scheduleReconnect(BleDevice device) {
    if (device.manualDisconnect) return;
    if (device.reconnectAttempts >= _maxReconnectAttempts) {
      device.status = ConnectionStatus.error;
      device.reconnectAttempts = 0;
      notifyListeners();
      return;
    }
    final delay = _reconnectDelays[device.reconnectAttempts];
    device.cancelReconnect();
    device.reconnectTimer = Timer(delay, () async {
      device.reconnectTimer = null;
      device.reconnectAttempts += 1;
      if (device.manualDisconnect || !_devices.contains(device)) return;
      try {
        device.stowClient = await _buildBleClient(device);
        device.status = ConnectionStatus.connected;
        device.reconnectAttempts = 0;
        notifyListeners();
      } catch (_) {
        try {
          await _bleService.tearDown(device.address);
        } catch (_) {}
        _scheduleReconnect(device);
      }
    });
  }

  @override
  void dispose() {
    for (final device in _devices) {
      device.disconnect();
    }
    _bleService.onDisconnect = null;
    super.dispose();
  }

  void selectPage(int index) {
    selectedIndex = index;
    notifyListeners();
  }

  void setDeviceDisplayName(String id, String? name) {
    final index = _devices.indexWhere((d) => d.id == id);
    if (index == -1) return;
    final device = _devices[index];
    if (device.displayName == (name ?? device.name)) return;
    device.setDeviceName(name);
    notifyListeners();
  }
}

/// Sentinel used by `_handleBleDisconnect` when no matching device exists.
class _NoDevice extends ConnectedDevice {
  _NoDevice() : super(id: '', name: '', type: DeviceType.ble);
  @override
  String get subtitle => '';
  @override
  Future<void> disconnect() async {}
}
