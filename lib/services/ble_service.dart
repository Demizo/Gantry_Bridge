import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:stow_client_ble/stow_client_ble.dart';
import 'package:universal_ble/universal_ble.dart';

/// One advertising device observed during a scan.
class BleScanEntry {
  final String deviceId;
  String? name;
  int? rssi;
  DateTime lastSeen;

  BleScanEntry({
    required this.deviceId,
    this.name,
    this.rssi,
    required this.lastSeen,
  });
}

typedef BleDisconnectCallback = void Function(String deviceId, {required bool unexpected});

/// Manages BLE adapter state, scanning, and connection prep for Stow devices.
class BleService extends ChangeNotifier {
  AvailabilityState _availability = AvailabilityState.unknown;
  bool _scanning = false;
  final Map<String, BleScanEntry> _discoveries = {};
  final Map<String, StreamSubscription<bool>> _connectionSubs = {};

  /// Listener fired when a *connected* device disconnects. Receives
  /// `unexpected: true` if the disconnect did not come from our own
  /// `tearDown(deviceId)` call.
  BleDisconnectCallback? onDisconnect;

  AvailabilityState get availability => _availability;
  bool get isPoweredOn => _availability == AvailabilityState.poweredOn;
  bool get isUnsupported => _availability == AvailabilityState.unsupported;
  bool get isUnauthorized => _availability == AvailabilityState.unauthorized;
  bool get scanning => _scanning;

  /// Sorted by RSSI desc (strongest first); unknown RSSI ranks last.
  List<BleScanEntry> get discoveries {
    final list = _discoveries.values.toList();
    list.sort((a, b) {
      final ar = a.rssi ?? -200;
      final br = b.rssi ?? -200;
      return br.compareTo(ar);
    });
    return list;
  }

  void initialize() {
    UniversalBle.onAvailabilityChange = (state) {
      _availability = state;
      if (!isPoweredOn && _scanning) {
        _scanning = false;
      }
      notifyListeners();
    };
    UniversalBle.onScanResult = _onScanResult;
  }

  bool get _supportsEnableBluetooth {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isLinux;
  }

  /// Attempts to power on the adapter where the platform allows it.
  Future<bool> enableBluetooth() async {
    if (!_supportsEnableBluetooth) return false;
    try {
      await UniversalBle.enableBluetooth();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> ensurePermissions() async {
    try {
      if (await UniversalBle.hasPermissions()) return true;
      await UniversalBle.requestPermissions();
      return await UniversalBle.hasPermissions();
    } catch (_) {
      return false;
    }
  }

  Future<void> startScan() async {
    if (_scanning) return;
    if (!isPoweredOn) {
      throw StateError('Bluetooth is not available');
    }
    if (!await ensurePermissions()) {
      throw StateError('Bluetooth permissions denied');
    }
    _discoveries.clear();
    _scanning = true;
    notifyListeners();
    try {
      await UniversalBle.startScan();
    } catch (e) {
      _scanning = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> stopScan() async {
    if (!_scanning) return;
    _scanning = false;
    notifyListeners();
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
  }

  void clearDiscoveries() {
    if (_discoveries.isEmpty) return;
    _discoveries.clear();
    notifyListeners();
  }

  void _onScanResult(BleDevice result) {
    if (!_scanning) return;
    final id = result.deviceId;
    final existing = _discoveries[id];
    if (existing == null) {
      _discoveries[id] = BleScanEntry(
        deviceId: id,
        name: result.name,
        rssi: result.rssi,
        lastSeen: DateTime.now(),
      );
    } else {
      existing.name = result.name ?? existing.name;
      existing.rssi = result.rssi ?? existing.rssi;
      existing.lastSeen = DateTime.now();
    }
    notifyListeners();
  }

  /// Connect to [deviceId], discover services, subscribe to the NUS TX
  /// characteristic, and negotiate an MTU. Returns the negotiated MTU.
  Future<int> connectAndPrepare(String deviceId) async {
    await UniversalBle.connect(deviceId);
    await UniversalBle.discoverServices(deviceId);
    await UniversalBle.subscribeNotifications(
      deviceId,
      NordicUart.service,
      NordicUart.txCharacteristic,
    );
    int mtu = 23;
    try {
      mtu = await UniversalBle.requestMtu(deviceId, 517);
    } catch (_) {
      // Some platforms don't support MTU negotiation.
    }
    _watchConnection(deviceId);
    return mtu;
  }

  void _watchConnection(String deviceId) {
    _connectionSubs[deviceId]?.cancel();
    _connectionSubs[deviceId] =
        UniversalBle.connectionStream(deviceId).listen((connected) {
      if (!connected) {
        final hadSub = _connectionSubs.remove(deviceId);
        hadSub?.cancel();
        onDisconnect?.call(deviceId, unexpected: true);
      }
    });
  }

  /// Stop watching a device's connection state without firing the disconnect
  /// callback. Call this when intentionally tearing down a connection.
  Future<void> tearDown(String deviceId) async {
    await _connectionSubs.remove(deviceId)?.cancel();
  }

  @override
  void dispose() {
    UniversalBle.onAvailabilityChange = null;
    UniversalBle.onScanResult = null;
    for (final sub in _connectionSubs.values) {
      sub.cancel();
    }
    _connectionSubs.clear();
    super.dispose();
  }
}
