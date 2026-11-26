import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import 'receipt_assets.dart';
import 'receipt_data.dart';
import 'receipt_print_service.dart';
import 'receipt_printer.dart';
import 'receipt_template.dart';

typedef PrintReceipts = Future<void> Function(
  List<ReceiptData> bills,
  Json config,
  ReceiptPrintEvent event,
);

/// Device-local configuration; templates remain in the existing context cache.
class ReceiptPrinting {
  ReceiptPrinting._();
  static final instance = ReceiptPrinting._();
  final service = ReceiptPrintService(printer: WindowsReceiptPrinter());
  Future<void> _queue = Future.value();

  Future<File> get _settingsFile async =>
      File('${(await receiptDirectory()).path}/printer.json');

  Future<ReceiptPrinterSettings?> settings() async {
    final file = await _settingsFile;
    return await file.exists()
        ? ReceiptPrinterSettings.fromJson(
            jsonObject(jsonDecode(await file.readAsString())),
          )
        : null;
  }

  Future<ReceiptPrinterSettings?> configure() async {
    final names = await service.printer.printers();
    if (names.isEmpty) throw const FormatException('receipt_no_printers');
    final selected = await Get.dialog<ReceiptPrinterSettings>(
      _PrinterDialog(names: names, initial: await settings()),
    );
    if (selected != null) {
      await (await _settingsFile).writeAsString(
        jsonEncode(selected.toJson()),
        flush: true,
      );
    }
    return selected;
  }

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
    if (!automatic && ReceiptTemplate.active(config).isEmpty) {
      throw const FormatException('receipt_no_template');
    }
    final template = await selectReceiptTemplate(
      config,
      (templates) => Get.dialog<ReceiptTemplate>(
        SimpleDialog(
          title: Text('receipt_select_template'.tr),
          children: [
            for (final template in templates)
              SimpleDialogOption(
                onPressed: () => Get.back(result: template),
                child: ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(template.name),
                  subtitle: template.isDefault
                      ? Text('receipt_default'.tr)
                      : null,
                ),
              ),
            TextButton(onPressed: Get.back<void>, child: Text('cancel'.tr)),
          ],
        ),
      ),
      automatic: automatic,
    );
    if (template == null) return;
    final printer = await settings() ?? await configure();
    if (printer == null) return;
    final logo = await receiptLogo(config);
    Object? failure;
    try {
      for (final bill in bills) {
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
          if (sent && onPrinted != null) {
            await onPrinted(bill, template.copies(event));
          }
        } catch (error) {
          failure ??= error;
        }
      }
    } finally {
      logo?.dispose();
    }
    if (failure != null) throw failure;
  }
}

class _PrinterDialog extends StatefulWidget {
  const _PrinterDialog({required this.names, this.initial});
  final List<String> names;
  final ReceiptPrinterSettings? initial;
  @override
  State<_PrinterDialog> createState() => _PrinterDialogState();
}

class _PrinterDialogState extends State<_PrinterDialog> {
  late String name = widget.names.contains(widget.initial?.name)
      ? widget.initial!.name
      : widget.names.first;
  late bool raw = widget.initial?.escPos ?? false;
  late final dpi = TextEditingController(text: '${widget.initial?.dpi ?? 203}');
  late final width = TextEditingController(
    text: '${widget.initial?.widthDots ?? 576}',
  );
  late final margin = TextEditingController(
    text: '${widget.initial?.leftMarginDots ?? 0}',
  );
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    dpi.dispose();
    width.dispose();
    margin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('receipt_printer'.tr),
    content: SizedBox(
      width: 440,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: name,
                isExpanded: true,
                items: [
                  for (final value in widget.names)
                    DropdownMenuItem(value: value, child: Text(value)),
                ],
                onChanged: (value) => setState(() => name = value!),
                decoration: InputDecoration(labelText: 'receipt_printer'.tr),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: raw,
                title: Text('receipt_escpos'.tr),
                subtitle: Text('receipt_escpos_hint'.tr),
                onChanged: (value) => setState(() => raw = value),
              ),
              if (raw) ...[
                _number(dpi, 'receipt_dpi'.tr, 72, 1200),
                _number(width, 'receipt_width_dots'.tr, 128, 5000),
                _number(margin, 'receipt_margin_dots'.tr, 0, 1000),
              ],
              if (name == 'Microsoft Print to PDF')
                Text('receipt_pdf_saved'.tr),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate()) return;
          Navigator.pop(
            context,
            ReceiptPrinterSettings(
              name: name,
              escPos: raw,
              dpi: int.parse(dpi.text),
              widthDots: int.parse(width.text),
              leftMarginDots: raw ? int.parse(margin.text) : 0,
            ),
          );
        },
        child: Text('save'.tr),
      ),
    ],
  );
  Widget _number(
    TextEditingController controller,
    String label,
    int min,
    int max,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
      validator: (text) {
        final value = int.tryParse(text ?? '');
        return value == null || value < min || value > max ? '$min–$max' : null;
      },
    ),
  );
}
