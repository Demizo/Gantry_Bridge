import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/device_manager.dart';
import '../services/serial_service.dart';

class SerialPortListScreen extends StatefulWidget {
  const SerialPortListScreen({super.key});

  @override
  State<SerialPortListScreen> createState() => _SerialPortListScreenState();
}

class _SerialPortListScreenState extends State<SerialPortListScreen> {
  late List<String> _ports;
  String? _connecting;

  @override
  void initState() {
    super.initState();
    _ports = SerialService.availablePorts();
  }

  Future<void> _connectToPort(String portName) async {
    setState(() => _connecting = portName);
    try {
      await context.read<DeviceManager>().addSerialDevice(portName);
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to connect: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _connecting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Serial Port'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () => setState(() => _ports = SerialService.availablePorts()),
          ),
        ],
      ),
      body: _ports.isEmpty
          ? const Center(child: Text('No serial ports found'))
          : ListView.builder(
              itemCount: _ports.length,
              itemBuilder: (context, index) {
                final port = _ports[index];
                final isConnecting = _connecting == port;
                return ListTile(
                  leading: const Icon(Icons.usb),
                  title: Text(port),
                  trailing: isConnecting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                  enabled: _connecting == null,
                  onTap: () => _connectToPort(port),
                );
              },
            ),
    );
  }
}
