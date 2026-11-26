import 'dart:io';
import 'dart:ui' as ui;

import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_fixture.dart';
import 'support/receipt_html_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  for (final dpi in [203, 600]) {
    test('supplied YAML matches HTML layout defaults at $dpi DPI', () async {
      final geometry = PrinterGeometry(
        dpi: dpi,
        widthDots: (80 * dpi / 25.4).floor(),
      );
      final logo = await receiptTestLogo();
      final receipt = await ReceiptRenderer().render(
        data: htmlReceiptData(),
        layout: htmlReceiptLayout(),
        printer: geometry,
        logo: logo,
      );
      addTearDown(() {
        receipt.dispose();
        logo.dispose();
      });
      final records = receipt.records;
      ReceiptPaintRecord row(String text) =>
          records.singleWhere((r) => r.text == text);
      final texts = records.map((r) => r.text).toList();
      expect(texts, isNot(contains('INVOICE')));
      expect(texts, isNot(contains('RECEIPT')));
      expect(
        texts,
        containsAll([
          '2.50',
          '5.00',
          '0.00',
          'Subtotal \$5.00',
          'Tax \$0.50',
          'Total \$5.50',
          '24 Nov · 14:30',
        ]),
      );
      expect(texts.join(), isNot(contains('Normal')));
      expect(texts, contains('C01 កាហ្វេទឹកដោះគោ\n+ Oat milk\n✎ Less ice'));
      expect(texts, contains('T02 តែបៃតង\n· Large'));
      final contentWidth = geometry.widthDots - geometry.mm(4);
      expect(row('Bill INV-1042').bounds.left, closeTo(geometry.mm(2), .01));
      expect(
        row('ហាងកាហ្វេអង្គរ').bounds.left,
        closeTo(
          geometry.mm(2) +
              (contentWidth - geometry.points(3)) / 4 +
              geometry.points(3),
          .01,
        ),
      );
      expect(row('ហាងកាហ្វេអង្គរ').bounds.top, closeTo(geometry.mm(2), .01));
      expect(
        row('Angkor Café').bounds.top,
        closeTo(row('ហាងកាហ្វេអង្គរ').bounds.bottom, .01),
      );
      expect(row('Qty').bounds.width, closeTo(contentWidth * .1, .01));
      expect(row('Price').bounds.width, closeTo(contentWidth * .15, .01));
      expect(row('Amount').bounds.width, closeTo(contentWidth * .2, .01));
      // Header labels stay on one line with HTML-compatible Latin font metrics.
      expect(row('Qty').bounds.height, closeTo(geometry.points(10) * 1.375, 2));
      expect(
        row('C01 កាហ្វេទឹកដោះគោ\n+ Oat milk\n✎ Less ice').bounds.height,
        closeTo(geometry.points(10) * 1.375 * 3, 3),
      );
      expect(
        row('Subtotal \$5.00').bounds.bottom,
        closeTo(row('Tax \$0.50').bounds.top, .01),
      );
      final output = await Directory('build/receipt-html-preview')
          .create(recursive: true);
      await File('${output.path}/flutter-$dpi.png')
          .writeAsBytes(await receipt.png());
      if (dpi == 203) {
        final logoPicture = await logo.toByteData(
          format: ui.ImageByteFormat.png,
        );
        await File('${output.path}/logo.png')
            .writeAsBytes(logoPicture!.buffer.asUint8List());
      }
    });
  }
}
