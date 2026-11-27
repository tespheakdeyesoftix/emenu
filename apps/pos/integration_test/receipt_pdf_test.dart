import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:emenu_pos/features/printing/receipt_print_service.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_template.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:printing/printing.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import '../test/support/receipt_fixture.dart';
import '../test/support/receipt_html_fixture.dart';
import '../test/support/receipt_register_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  testWidgets('Request Bill and Close Sale through Microsoft Print to PDF', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('Receipt print validation'))),
    );
    final output = await Directory(
      '${Directory.current.path}/build/receipt-pdf',
    ).create(recursive: true);
    final printer = WindowsReceiptPrinter();
    expect(await printer.printers(), contains('Microsoft Print to PDF'));
    const settings = ReceiptPrinterSettings(name: 'Microsoft Print to PDF');
    final service = ReceiptPrintService(printer: printer);
    final logo = await receiptTestLogo();
    final events = <ReceiptPrintEvent>[];
    ReceiptData? settled;
    final register = await ReceiptTestRegister.create((
      bills,
      config,
      event,
    ) async {
      final template = PosReceiptSettings.fromConfig(config).template;
      for (final bill in bills) {
        if (event == ReceiptPrintEvent.closeSale) settled = bill;
        await service.print(
          data: bill,
          template: template,
          event: event,
          settings: settings,
          logo: logo,
          outputPath: '${output.path}/${event.name}.pdf',
        );
      }
      events.add(event);
    });
    try {
      register.addSampleSale();
      final total = register.sales.cartTotal;
      expect(
        await register.sales.printBill(),
        true,
        reason: '${register.errors}',
      );
      expect(register.errors, isEmpty);
      register.sales.resumeBill(await register.requestedBill());
      expect(
        await register.sales.checkout([
          {
            'payment_type_id': 'cash',
            'currency': 'USD',
            'amount_minor': total,
            'entry_type': 'tender',
          },
        ]),
        isNotNull,
        reason: '${register.errors}',
      );
      expect(register.errors, isEmpty);
      expect(events, [
        ReceiptPrintEvent.requestBill,
        ReceiptPrintEvent.closeSale,
      ]);
      await service.print(
        data: settled!,
        template: receiptTemplate(
          layout: receiptLayout()..['currency_format'] = 'KHR',
          closeCopies: 1,
        ),
        event: ReceiptPrintEvent.closeSale,
        settings: settings,
        logo: logo,
        automatic: false,
        outputPath: '${output.path}/closeSale-khr.pdf',
      );
      await service.print(
        data: htmlReceiptData(),
        template: receiptTemplate(layout: htmlReceiptLayout()),
        event: ReceiptPrintEvent.requestBill,
        settings: settings,
        logo: logo,
        outputPath: '${output.path}/yaml-design.pdf',
      );
      for (final entry in {
        'requestBill': 1,
        'closeSale': 2,
        'closeSale-khr': 1,
        'yaml-design': 1,
      }.entries) {
        final file = File('${output.path}/${entry.key}.pdf');
        // Windows spooler may complete the file shortly after EndDoc returns.
        for (
          var n = 0;
          n < 30 && (!await file.exists() || await file.length() == 0);
          n++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        expect(await file.exists(), true);
        final bytes = await file.readAsBytes();
        final pages = await Printing.raster(bytes, dpi: 144).toList();
        expect(pages.length, entry.value);
        if (pages.length == 2) expect(pages[0].pixels, pages[1].pixels);
        for (var i = 0; i < pages.length; i++) {
          // Composite transparent PDF pages on paper white for inspection.
          final source = await pages[i].toImage();
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder)
            ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
          canvas.drawImage(source, ui.Offset.zero, ui.Paint());
          final picture = recorder.endRecording();
          final image = await picture.toImage(pages[i].width, pages[i].height);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('${output.path}/${entry.key}-${i + 1}.png')
              .writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
          picture.dispose();
          source.dispose();
        }
        debugPrint('Verified ${file.path}: ${pages.length} pages');
      }
    } finally {
      logo.dispose();
      await register.database.close();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
