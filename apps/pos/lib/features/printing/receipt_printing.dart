import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import 'receipt_assets.dart';
import 'receipt_data.dart';
import 'receipt_print_service.dart';
import 'receipt_printer.dart';
import 'receipt_template.dart';
import 'receipt_template_picker.dart';
import 'templates/pos_receipt.dart';
import 'printer_mapping_store.dart';

typedef PrintReceipts = Future<void> Function(
  List<ReceiptData> bills,
  Json config,
  ReceiptPrintEvent event,
);

/// Device-local configuration; templates remain in the existing context cache.
class ReceiptPrinting {
  ReceiptPrinting({ReceiptPrintService? service, PrinterMappingStore? mappings})
    : service =
          service ?? ReceiptPrintService(printer: WindowsReceiptPrinter()),
      mappings = mappings ?? PrinterMappingStore.instance;
  static final instance = ReceiptPrinting();
  final ReceiptPrintService service;
  final PrinterMappingStore mappings;
  Future<void> _queue = Future.value();

  Future<void> printBatch(
    List<ReceiptData> bills,
    Json config,
    ReceiptPrintEvent event, {
    bool automatic = true,
    Future<void> Function(ReceiptData, int)? onPrinted,
  }) {
    // Prevent concurrent jobs and selection dialogs from interleaving.
    final job = _queue
        .then((_) => _print(bills, config, event, automatic, onPrinted))
        .catchError((Object error, StackTrace stack) {
          debugPrint('Receipt printing failed: $error\n$stack');
          throw error is FormatException
              ? error
              : const FormatException('receipt_print_failed');
        });
    _queue = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  Future<void> _print(
    List<ReceiptData> bills,
    Json config,
    ReceiptPrintEvent event,
    bool automatic,
    Future<void> Function(ReceiptData, int)? onPrinted,
  ) async {
    if (bills.isEmpty) return;
    final choices = PosReceiptSettings.templates(config);
    final settings = choices.length == 1 ? choices.first :
        await chooseReceiptTemplate(Get.key.currentState!.overlay!.context, choices);
    if (settings == null) return;
    config = {...config, 'pos_receipt': settings.toJson()};
    final template = settings.template;
    final scope = config['_printer_scope'] as String?;
    if (scope == null) throw const FormatException('printer_not_assigned');
    final printers = await mappings.receiptTargets(
      scope,
      jsonRows(config['_printer_directory']),
    );
    if (printers.isEmpty) throw const FormatException('printer_not_assigned');
    final logo = settings.showLogo ? await receiptLogo(config) : null;
    final failures = <String>{};
    try {
      for (final bill in bills) {
        var printedCopies = 0;
        for (final printer in printers) {
          try {
            // PDF output goes to a known file without the driver's save prompt.
            final output = printer.name == 'Microsoft Print to PDF'
                ? '${(await receiptDirectory()).path}/${bill.id.replaceAll(RegExp(r"[^a-zA-Z0-9_-]"), "_")}-${bill.status}-${DateTime.now().microsecondsSinceEpoch}.pdf'
                : null;
            final sent = await service.print(
              data: bill,
              template: template,
              event: event,
              settings: printer,
              logo: logo,
              outputPath: output,
              automatic: automatic,
            );
            if (sent) printedCopies += template.copies(event);
          } catch (error, stack) {
            final reason = switch (error) {
              FormatException(:final message) => message.tr,
              FlutterError(:final message) => message.split('\n').first,
              PlatformException(:final message, :final code) => message ?? code,
              SocketException(:final message) => message,
              _ => error.runtimeType.toString(),
            };
            failures.add('${printer.name} ($reason)');
            debugPrint('Receipt delivery failed for ${printer.name}: $error\n$stack');
          }
        }
        if (printedCopies > 0 && onPrinted != null) {
          await onPrinted(bill, printedCopies);
        }
      }
    } finally {
      logo?.dispose();
    }
    if (failures.isNotEmpty) {
      throw FormatException(
        '${'printer_delivery_failed'.tr}: ${failures.join(', ')}',
      );
    }
  }
}
