import 'dart:io';

import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/shifts/shift_report_printing.dart';
import 'package:emenu_pos/features/shifts/thermal_report_paper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _PdfOutput extends WindowsReceiptPrinter {
  _PdfOutput(this.file);
  final File file;

  @override
  Future<void> send(
    ReceiptPrinterSettings settings,
    RenderedReceipt raster, {
    required int paperMm,
    required PrinterGeometry geometry,
    required int copies,
    required String title,
    String? outputPath,
  }) => super.send(
    settings,
    raster,
    paperMm: paperMm,
    geometry: geometry,
    copies: copies,
    title: title,
    outputPath: file.path,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Windows sends one roll to the PDF spooler and rejects its interactive port for unattended printing',
    (_) async {
      const printer = ReceiptPrinterSettings(name: 'Microsoft Print to PDF');
      expect(
        await WindowsReceiptPrinter.channel.invokeMethod<bool>(
          'silentReportPrinter',
          {'name': printer.name},
        ),
        isFalse,
      );
      final directory = await Directory.systemTemp.createTemp(
        'epos-shift-report',
      );
      try {
        final file = File('${directory.path}/shift.pdf');
        await ShiftReportPrinting(printer: _PdfOutput(file)).printThermal(
          ThermalReportPage.paginate([
            const TicketLine.title('TEST SHIFT SUMMARY'),
            const TicketLine('Test total', '12.50'),
          ]),
          'ePOS shift report test',
          printer,
        );
        final bytes = await file.readAsBytes();
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        expect(
          RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(bytes)),
          hasLength(1),
        );
      } finally {
        await directory.delete(recursive: true);
      }
    },
    skip: !Platform.isWindows,
  );

}
