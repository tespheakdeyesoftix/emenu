import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/sale_reference.dart';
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
  ReceiptPrinting({
    ReceiptPrintService? service,
    PrinterMappingStore? mappings,
    ReceiptAssets? assets,
  }) : assets = assets ?? ReceiptAssets.instance,
       service =
           service ?? ReceiptPrintService(printer: WindowsReceiptPrinter()),
       mappings = mappings ?? PrinterMappingStore.instance;
  static final instance = ReceiptPrinting();
  final ReceiptPrintService service;
  final PrinterMappingStore mappings;
  final ReceiptAssets assets;
  Future<void> _queue = Future.value();

  Future<bool> openCashDrawer(Json config) {
    final job = _queue.then((_) async {
      final scope = config['_printer_scope'] as String?;
      final directory = jsonRows(config['_printer_directory']);
      if (scope == null || directory.isEmpty) return false;
      final devices = await mappings.receiptTargets(scope, directory);
      final printer = WindowsReceiptPrinter();
      for (final device in devices) {
        // A register opens one drawer, even if it prints several receipt copies.
        if (await printer.openCashDrawer(device)) return true;
      }
      return false;
    });
    _queue = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  Future<void> printBatch(
    List<ReceiptData> bills,
    Json config,
    ReceiptPrintEvent event, {
    bool automatic = true,
    Future<void> Function(ReceiptData, int)? onPrinted,
  }) => _enqueue(bills, config, event, automatic, onPrinted);

  Future<void> reprint(
    ReceiptData bill,
    Json config,
    ReceiptPrintEvent event, {
    Future<void> Function(ReceiptData, int)? onPrinted,
  }) => _enqueue([bill], config, event, false, onPrinted,
      reprintReference: displaySaleReference(bill.id, bill.sale['document_number']));

  Future<void> _enqueue(
    List<ReceiptData> bills, Json config, ReceiptPrintEvent event, bool automatic,
    Future<void> Function(ReceiptData, int)? onPrinted, {String? reprintReference}
  ) {
    // Prevent concurrent jobs and selection dialogs from interleaving.
    final job = _queue
        .then((_) => _print(bills, config, event, automatic, onPrinted, reprintReference))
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
    String? reprintReference,
  ) async {
    if (bills.isEmpty) return;
    final raw = config['pos_receipt'];
    if (raw is Map && ReceiptAssets.needsExtraction(raw)) {
      config = {
        ...config,
        'pos_receipt': await assets.extractLegacy(config, jsonObject(raw)),
      };
    }
    final choices = PosReceiptSettings.templates(config);
    var settings = choices.first;
    if (choices.length > 1 || reprintReference != null) {
      final context = Get.key.currentState?.overlay?.context;
      if (context == null || !context.mounted) {
        throw const FormatException('receipt_settings_failed');
      }
      final selected = await chooseReceiptTemplate(context, choices,
        confirmation: reprintReference == null ? null :
            'receipt_reprint_confirm'.trParams({'number': reprintReference}),
        confirmationTitle: 'receipt_reprint'.tr,
        confirmationAction: 'receipt_reprint'.tr,
      );
      if (selected == null) return;
      settings = selected;
    }
    config = {...config, 'pos_receipt': settings.toJson()};
    final template = settings.buildTemplate(reprint: reprintReference != null);
    final scope = config['_printer_scope'] as String?;
    if (scope == null) throw const FormatException('printer_not_assigned');
    final printers = await mappings.receiptTargets(
      scope,
      jsonRows(config['_printer_directory']),
    );
    if (printers.isEmpty) throw const FormatException('printer_not_assigned');
    final logo = settings.showLogo
        ? await receiptLogo(config, cache: assets)
        : null;
    ui.Image? qr;
    final failures = <String>{};
    try {
      if (event == ReceiptPrintEvent.requestBill)
        qr = await receiptBankQr(config, cache: assets);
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
              bankQr: qr,
              outputPath: output,
              automatic: automatic,
            );
            if (sent) printedCopies += template.copies(event);
          } catch (error, stack) {
            final reason = switch (error) {
              FormatException(:final message) => message.tr,
              FlutterError(:final message) => message.split('\n').first,
              PlatformException(:final message, :final code) =>
                code.startsWith('printer_sunmi_') ? code.tr : message ?? code,
              SocketException(:final message) => message,
              _ => error.runtimeType.toString(),
            };
            failures.add('${printer.name} ($reason)');
            debugPrint(
              'Receipt delivery failed for ${printer.name}: $error\n$stack',
            );
          }
        }
        if (printedCopies > 0 && onPrinted != null) {
          await onPrinted(bill, printedCopies);
        }
      }
    } finally {
      logo?.dispose();
      qr?.dispose();
    }
    if (failures.isNotEmpty) {
      throw FormatException(
        '${'printer_delivery_failed'.tr}: ${failures.join(', ')}',
      );
    }
  }
}
