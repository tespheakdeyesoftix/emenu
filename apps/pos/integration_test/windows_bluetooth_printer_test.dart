import 'dart:io';

import 'package:emenu_pos/features/settings/printer_discovery.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Windows Bluetooth inquiry returns assignable print endpoints', (
    _,
  ) async {
    final discovery = PrinterDiscovery();
    final result = await discovery.bluetooth();
    final installed = (await discovery.installed())
        .map((d) => d.settings.identity)
        .toSet();
    for (final device in result.endpoints) {
      expect(installed, contains(device.settings.identity));
      expect(['serial', 'windows'], contains(device.settings.transport));
    }
    debugPrint(
      'Bluetooth scan: ${result.endpoints.length} print endpoints, ${result.nearby.length} nearby printers.',
    );
  }, skip: !Platform.isWindows);
}
