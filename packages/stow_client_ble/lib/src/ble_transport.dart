import 'dart:async';
import 'dart:typed_data';

import 'package:stow_client/stow_client.dart';
import 'package:universal_ble/universal_ble.dart';

import 'nordic_uart.dart';

/// Stow transport over the Nordic UART service. COBS-framed (0x00 delimiter)
/// like [UartTransport]; outgoing writes are chunked to fit the negotiated MTU.
///
/// The caller is expected to have already:
///   1. Connected to the device.
///   2. Discovered services.
///   3. Subscribed to notifications on [NordicUart.txCharacteristic].
///   4. Requested an MTU.
///
/// [close] tears down the notification listener but does not disconnect the
/// device — that's the device layer's job.
class BleTransport implements StowTransport {
  final String deviceId;

  /// Negotiated MTU (ATT). Outgoing chunks are sized to `mtu - 3` (ATT header).
  final int mtu;

  late final StreamSubscription<Uint8List> _sub;
  final CobsFramer _framer = CobsFramer();
  bool _closed = false;

  BleTransport(this.deviceId, {required this.mtu}) {
    _sub = UniversalBle.characteristicValueStream(
      deviceId,
      NordicUart.txCharacteristic,
    ).listen(
      _framer.addChunk,
      onError: _framer.addError,
      cancelOnError: false,
    );
  }

  @override
  Future<void> send(Uint8List data) async {
    if (_closed) throw StateError('BleTransport is closed');
    final encoded = cobsEncode(data);
    // ATT header is 3 bytes (1 op + 2 handle) for write commands.
    final chunkSize = (mtu - 3).clamp(20, 512);
    for (var offset = 0; offset < encoded.length; offset += chunkSize) {
      final end = (offset + chunkSize < encoded.length)
          ? offset + chunkSize
          : encoded.length;
      await UniversalBle.write(
        deviceId,
        NordicUart.service,
        NordicUart.rxCharacteristic,
        Uint8List.sublistView(encoded, offset, end),
        withoutResponse: true,
      );
    }
  }

  @override
  Future<Uint8List> receive() {
    if (_closed) return Future.error(StateError('BleTransport is closed'));
    return _framer.next();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _framer.drain(StateError('BleTransport closed'));
    try {
      await _sub.cancel();
    } catch (_) {}
  }
}
