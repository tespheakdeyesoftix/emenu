import 'dart:ui' as ui;

import 'receipt_data.dart';
import 'receipt_printer.dart';
import 'receipt_renderer.dart';
import 'receipt_template.dart';

/// Called only from the completion of a user action, never a widget build/sync.
class ReceiptPrintService {
  ReceiptPrintService({required this.printer, ReceiptRenderer? renderer})
    : renderer = renderer ?? ReceiptRenderer();
  final ReceiptPrinter printer;
  final ReceiptRenderer renderer;
  final _attempted = <String>{};

  Future<bool> print({
    required ReceiptData data,
    required ReceiptTemplate template,
    required ReceiptPrintEvent event,
    required ReceiptPrinterSettings settings,
    ui.Image? logo,
    ui.Image? bankQr,
    String? outputPath,
    bool automatic = true,
  }) async {
    data.validateEvent(event);
    final copies = template.copies(event);
    final key = '${data.jobKey}|${settings.identity}';
    if (automatic && _attempted.contains(key)) {
      return false;
    }
    // A spool failure may be partial. Do not automatically resend the same action.
    // A deliberate reprint is allowed via automatic:false.
    final layout = template.layout;
    final paper = (layout['paper_mm'] as num).round();
    final geometry = await printer.geometry(settings, paper);
    final printData = ReceiptData({
      ...data.value,
      'printer': {'name': settings.name},
    });
    final raster = await renderer.render(
      data: printData,
      layout: layout,
      printer: geometry,
      logo: logo,
      bankQr: bankQr,
    );
    try {
      if (automatic && !_attempted.add(key)) return false;
      await printer.send(
        settings,
        raster,
        paperMm: paper,
        geometry: geometry,
        copies: copies,
        title: 'ePOS ${data.id} ${data.status}',
        outputPath: outputPath,
      );
      return true;
    } finally {
      raster.dispose();
    }
  }
}
