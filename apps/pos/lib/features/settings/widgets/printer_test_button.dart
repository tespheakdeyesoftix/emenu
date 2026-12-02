import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Trans;

import '../../printing/receipt_printer.dart';

class PrinterTestButton extends StatefulWidget {
  const PrinterTestButton({super.key, required this.device});

  final ReceiptPrinterSettings device;

  @override
  State<PrinterTestButton> createState() => _PrinterTestButtonState();
}

class _PrinterTestButtonState extends State<PrinterTestButton> {
  bool sending = false;

  Future<void> _print() async {
    if (sending) return;
    final device = widget.device;
    setState(() => sending = true);
    String message;
    try {
      final path = await WindowsReceiptPrinter().printTest(device);
      message = 'printer_test_sent'.trParams({'printer': device.displayName});
      if (path != null) message += '\n$path';
    } catch (error) {
      final detail = switch (error) {
        PlatformException(:final code, :final message) =>
          code.startsWith('printer_') && code.tr != code
              ? code.tr
              : message ?? code.tr,
        FormatException(:final message) => message.tr,
        _ => error.toString(),
      };
      message =
          '${'printer_test_failed'.trParams({'printer': device.displayName})}\n$detail';
    }
    if (!mounted) return;
    setState(() => sending = false);
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('printer_test'.tr),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('close'.tr),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final icon = sending
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.print_outlined);
    final label = 'printer_test'.tr;
    return MediaQuery.sizeOf(context).width >= 700
        ? TextButton.icon(
            onPressed: sending ? null : _print,
            icon: icon,
            label: Text(label),
          )
        : IconButton(
            onPressed: sending ? null : _print,
            icon: icon,
            tooltip: label,
          );
  }
}
