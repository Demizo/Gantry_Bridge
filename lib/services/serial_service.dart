import 'package:flutter_libserialport/flutter_libserialport.dart';

class SerialService {
  static List<String> availablePorts() => SerialPort.availablePorts;

  // Retries on transient EINVAL from ACM drivers that aren't fully ready after open.
  static Future<SerialPort> openPort(String portName) async {
    Exception? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) await Future.delayed(const Duration(milliseconds: 200));
      final port = SerialPort(portName);
      var opened = false;
      try {
        if (!port.openReadWrite()) {
          lastError = Exception('Failed to open $portName: ${SerialPort.lastError?.message}');
          port.dispose();
          continue;
        }
        opened = true;
        configurePort(port);
        return port;
      } catch (e) {
        if (opened) port.close();
        port.dispose();
        lastError = e is Exception ? e : Exception(e.toString());
      }
    }
    throw lastError ?? Exception('Failed to open $portName');
  }

  static void configurePort(SerialPort port) {
    final config = SerialPortConfig()
      ..baudRate = 115200
      ..bits = 8
      ..parity = SerialPortParity.none
      ..stopBits = 1;
    port.config = config;
    // Do NOT dispose config, the port takes ownership and disposes it in port.dispose().
  }
}
