import 'dart:async';

import 'package:flutter_libserialport/flutter_libserialport.dart';
import 'package:stow_client/stow_client.dart';
import 'package:universal_ble/universal_ble.dart';

enum DeviceType { serial, ble }

enum ConnectionStatus { disconnected, connecting, connected, error }

abstract class ConnectedDevice {
  final String id;
  final String name;
  final DeviceType type;
  ConnectionStatus status;
  StowClient? stowClient;
  String? _deviceName;

  ConnectedDevice({
    required this.id,
    required this.name,
    required this.type,
    this.status = ConnectionStatus.disconnected,
  });

  String get displayName => _deviceName ?? name;

  void setDeviceName(String? value) {
    _deviceName = value;
  }

  String get subtitle;

  Future<void> disconnect();
}

class SerialDevice extends ConnectedDevice {
  final String portName;
  SerialPort? port;

  SerialDevice({
    required super.id,
    required super.name,
    required this.portName,
  }) : super(type: DeviceType.serial);

  @override
  String get subtitle => portName;

  @override
  Future<void> disconnect() async {
    final client = stowClient;
    stowClient = null;
    if (client != null) {
      try {
        await client.close();
      } catch (_) {}
    }
    // UartTransport.close() closes the port already; only fall back if no
    // client owned the port.
    if (client == null) {
      port?.close();
    }
    port?.dispose();
    port = null;
    status = ConnectionStatus.disconnected;
  }
}

class BleDevice extends ConnectedDevice {
  final String address;
  int? mtu;

  /// Set to true when the user explicitly tears down the connection. Suppresses
  /// the auto-reconnect chain.
  bool manualDisconnect = false;

  /// In-progress reconnect chain; replaced/cancelled on manual disconnect.
  Timer? reconnectTimer;
  int reconnectAttempts = 0;

  /// Subscription to UniversalBle.connectionStream for this device.
  StreamSubscription<bool>? connectionSub;

  BleDevice({
    required super.id,
    required super.name,
    required this.address,
  }) : super(type: DeviceType.ble);

  @override
  String get subtitle => address;

  void cancelReconnect() {
    reconnectTimer?.cancel();
    reconnectTimer = null;
  }

  @override
  Future<void> disconnect() async {
    manualDisconnect = true;
    cancelReconnect();
    await connectionSub?.cancel();
    connectionSub = null;
    final client = stowClient;
    stowClient = null;
    if (client != null) {
      try {
        await client.close();
      } catch (_) {}
    }
    try {
      await UniversalBle.disconnect(address);
    } catch (_) {}
    status = ConnectionStatus.disconnected;
  }
}
