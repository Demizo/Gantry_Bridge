/// Nordic UART Service (NUS) UUIDs used by Stow BLE devices.
class NordicUart {
  /// Primary service.
  static const service = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';

  /// RX characteristic — written by the central (app → device).
  static const rxCharacteristic = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';

  /// TX characteristic — notified by the peripheral (device → app).
  static const txCharacteristic = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';
}
