import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import '../../core/pos_api.dart';
import '../printing/receipt_printer.dart';

class DiscoveredPrinter {
  const DiscoveredPrinter(this.settings, this.description);
  final ReceiptPrinterSettings settings;
  final String description;

  factory DiscoveredPrinter.fromNative(Object? row) {
    final data = jsonObject(row);
    return DiscoveredPrinter(
      ReceiptPrinterSettings(
        name: data['name'] as String,
        host: data['host'] as String?,
        escPos: data['escPos'] == true,
        dpi: data['dpi'] as int? ?? 203,
        widthDots: data['widthDots'] as int? ?? 576,
        transport: data['transport'] as String? ?? 'windows',
      ),
      data['description'] as String? ?? '',
    );
  }
}

class PrinterDiscovery {
  bool get supportsBluetooth => defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.android;
  bool cancelled = false;
  void cancel() => cancelled = true;

  Future<List<DiscoveredPrinter>> installed() async {
    List<dynamic>? rows;
    try {
      rows = await WindowsReceiptPrinter.channel.invokeListMethod<dynamic>(
        'devices',
      );
    } on MissingPluginException {
      // Older Windows runners expose only the printer queue list.
    } on PlatformException {
      // Older receipt handlers report an unsupported command as PRINT_FAILED.
    }
    if (rows == null || rows.isEmpty) {
      return [
        for (final name in await WindowsReceiptPrinter().printers())
          DiscoveredPrinter(ReceiptPrinterSettings(name: name), 'Windows'),
      ];
    }
    return rows.map(DiscoveredPrinter.fromNative).toList();
  }

  Future<({List<DiscoveredPrinter> endpoints, List<String> nearby})>
  bluetooth() async {
    final result = await WindowsReceiptPrinter.channel
        .invokeMapMethod<String, dynamic>('bluetoothPrinters');
    if (result == null) throw const FormatException('printer_discovery_failed');
    return (
      endpoints: (result['endpoints'] as List)
          .map(DiscoveredPrinter.fromNative)
          .toList(),
      nearby: (result['nearby'] as List).cast<String>(),
    );
  }

  Future<void> openBluetoothSettings() async {
    await WindowsReceiptPrinter.channel.invokeMethod<bool>('bluetoothSettings');
  }

  Future<bool> probe(String host, int port) async {
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 400),
      );
      socket.destroy(); // Discovery never sends print data.
      return true;
    } on SocketException {
      return false;
    }
  }

  Future<List<String>> localRanges() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return {
      for (final interface in interfaces)
        for (final ip in interface.addresses)
          if (!ip.isLoopback && !ip.address.startsWith('169.254.'))
            ip.address.split('.').take(3).join('.'),
    }.toList();
  }

  /// Bounded scan: one selected local /24, 24 probes at a time, raw-print ports only.
  Future<void> scan(
    String prefix,
    void Function(DiscoveredPrinter) onFound,
    void Function(int, int) onProgress, {
    List<int> ports = const [9100, 9101, 9102],
  }) async {
    if (!RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(prefix) ||
        prefix.split('.').any((value) => int.parse(value) > 255)) {
      throw const FormatException('printer_invalid_address');
    }
    cancelled = false;
    final jobs = [
      for (var i = 1; i < 255; i++)
        for (final port in ports) ('$prefix.$i', port),
    ];
    var index = 0, completed = 0;
    Future<void> worker() async {
      while (!cancelled && index < jobs.length) {
        final (host, port) = jobs[index++];
        if (await probe(host, port) && !cancelled) {
          onFound(
            DiscoveredPrinter(
              ReceiptPrinterSettings(
                name: '$host:$port',
                transport: 'network',
                host: host,
                port: port,
                escPos: true,
              ),
              'LAN · ESC/POS',
            ),
          );
        }
        completed++;
        if (!cancelled) onProgress(completed, jobs.length);
      }
    }

    await Future.wait(List.generate(24, (_) => worker()));
  }
}
