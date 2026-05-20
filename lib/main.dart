import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/shell.dart';
import 'services/ble_service.dart';
import 'services/device_manager.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final bleService = BleService()..initialize();
  final deviceManager = DeviceManager(bleService: bleService);
  runApp(GantryBridgeApp(
    bleService: bleService,
    deviceManager: deviceManager,
  ));
}

class GantryBridgeApp extends StatelessWidget {
  final BleService bleService;
  final DeviceManager deviceManager;

  const GantryBridgeApp({
    super.key,
    required this.bleService,
    required this.deviceManager,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<BleService>.value(value: bleService),
        ChangeNotifierProvider<DeviceManager>.value(value: deviceManager),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Gantry Bridge',
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueGrey),
          useMaterial3: true,
        ),
        home: const AppShell(),
      ),
    );
  }
}
