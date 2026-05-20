import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_libserialport/flutter_libserialport.dart';
import 'package:stow_client/stow_client.dart';

/// UART transport that delimits Stow frames with COBS + 0x00.
///
/// The transport does not configure or open the serial port — callers should
/// supply a port that's already opened and configured.
class UartTransport implements StowTransport {
  final SerialPort _port;
  final SerialPortReader _reader;
  late final StreamSubscription<Uint8List> _sub;
  final CobsFramer _framer = CobsFramer();
  bool _closed = false;

  UartTransport(this._port) : _reader = SerialPortReader(_port) {
    _sub = _reader.stream.listen(
      _framer.addChunk,
      onError: _framer.addError,
      cancelOnError: false,
    );
  }

  @override
  Future<void> send(Uint8List data) async {
    if (_closed) throw StateError('UartTransport is closed');
    final encoded = cobsEncode(data);
    final written = _port.write(encoded);
    if (written != encoded.length) {
      throw StateError(
        'Short write to serial port: wrote $written of ${encoded.length} bytes',
      );
    }
  }

  @override
  Future<Uint8List> receive() {
    if (_closed) return Future.error(StateError('UartTransport is closed'));
    return _framer.next();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _framer.drain(StateError('UartTransport closed'));
    try {
      await _sub.cancel();
    } catch (_) {}
    try {
      _port.close();
    } catch (_) {}
  }
}
