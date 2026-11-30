import 'package:emenu_pos/features/printing/receipt_bill_info.dart';
import 'package:emenu_pos/features/printing/receipt_fields.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/printing/receipt_template.dart';
import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:emenu_pos/features/settings/widgets/receipt_bill_info_editor.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  test('sale type and delivery company render as optional bill fields', () async {
    const settings = PosReceiptSettings(billInfo: ReceiptBillInfo([
      [BillInfoCell(BillInfoField.saleType, label: 'Type')],
      [BillInfoCell(BillInfoField.deliveryCompany, label: 'Courier')],
    ]));
    final layout = PosReceiptSettings.fromConfig({'pos_receipt': settings.toJson()}).template.layout;
    for (final event in ReceiptPrintEvent.values) {
      final sample = PosReceiptSettings.sample({}, event);
      for (final delivery in [true, false]) {
        if (!delivery) {
          sample.value['sale']['sale_type_name'] = 'Dine In';
          sample.value['sale']['delivery_company_name'] = null;
        }
        final raster = await ReceiptRenderer().render(data: sample, layout: layout,
          printer: const PrinterGeometry(dpi: 203, widthDots: 384));
        try {
          final texts = raster.records.map((record) => record.text);
          expect(texts, contains(delivery ? 'Type Delivery' : 'Type Dine In'));
          expect(texts.where((line) => line.startsWith('Courier')), delivery ? ['Courier Own Delivery'] : isEmpty);
        } finally {
          raster.dispose();
        }
      }
    }
  });

  test('narrow bill cells fit Khmer labels and complete bill numbers on one line', () async {
    const label = 'លេខវិក្កយបត្រ';
    const number = 'INV-202611-000003-POS-PRINT-TEST';
    for (final paper in [58, 80]) {
      final printer = PrinterGeometry(dpi: 203, widthDots: paper == 58 ? 384 : 576);
      for (final mode in ['shared', 'inline', 'split', 'stacked', 'unlabeled']) {
        final grid = ReceiptBillInfo([
          [const BillInfoCell(BillInfoField.table), BillInfoCell(BillInfoField.number,
            label: mode == 'unlabeled' ? '' : label,
            stacked: mode == 'stacked',
            valueAlign: mode == 'split' ? BillInfoAlign.right : BillInfoAlign.left)],
          [null, const BillInfoCell(BillInfoField.cashier, label: 'Staff')],
        ], [40, 20, 30], mode == 'shared');
        final sample = PosReceiptSettings.sample({}, ReceiptPrintEvent.requestBill);
        sample.value['bill']['number'] = number;
        final receipt = await ReceiptRenderer().render(data: sample,
          layout: PosReceiptSettings(paperMm: paper, billInfo: grid).template.layout, printer: printer);
        try {
          final value = receipt.records.singleWhere((r) => r.text.contains(number));
          final normal = receipt.records.singleWhere((r) => r.text == 'A01');
          expect(value.sizePt, lessThan(normal.sizePt));
          // Compare heights at the same scale to detect soft wrapping.
          expect(value.bounds.height / value.sizePt, closeTo(normal.bounds.height / normal.sizePt, .25));
          expect(value.bounds.right, closeTo(printer.widthDots - printer.mm(2), .01));
          if (mode == 'split' || mode == 'shared') {
            final caption = receipt.records.singleWhere((r) => r.text == label);
            expect(caption.bounds.right, lessThan(value.bounds.left));
            expect(caption.bounds.height / caption.sizePt, closeTo(normal.bounds.height / normal.sizePt, .25));
          }
          final next = receipt.records.firstWhere((r) => r.text.contains('Staff'));
          expect(next.bounds.top, greaterThanOrEqualTo(value.bounds.bottom - .01));
        } finally {
          receipt.dispose();
        }
      }
    }
  });

  test('time in and paid time out use the business timezone across midnight', () async {
    const grid = ReceiptBillInfo([
      [BillInfoCell(BillInfoField.timeIn, label: 'In')],
      [BillInfoCell(BillInfoField.timeOut, label: 'Out', format: BillValueFormat.dateTime)],
    ]);
    for (final event in ReceiptPrintEvent.values) {
      final sample = PosReceiptSettings.sample({'business': {'timezone': 'Asia/Phnom_Penh'}}, event);
      final bill = sample.value['bill'];
      bill['time_in'] = '2026-11-26T16:55:00Z';
      if (event == ReceiptPrintEvent.closeSale) {
        bill['time_out'] = '2026-11-26T17:20:00Z';
      }
      final settings = PosReceiptSettings.fromConfig({'pos_receipt': const PosReceiptSettings(billInfo: grid).toJson()});
      final receipt = await ReceiptRenderer().render(data: sample, layout: settings.template.layout,
          printer: const PrinterGeometry(dpi: 203, widthDots: 384));
      try {
        final texts = receipt.records.map((record) => record.text);
        expect(texts, contains('In 23:55'));
        expect(texts.where((text) => text.startsWith('Out ')), event == ReceiptPrintEvent.closeSale
            ? ['Out 27/11/2026 00:20'] : isEmpty);
      } finally {
        receipt.dispose();
      }
    }
  });

  test(
    'titles and shared label widths round-trip and render for both events',
    () async {
      const grid = ReceiptBillInfo(
        [
          [BillInfoCell(BillInfoField.table, label: 'T')],
          [
            BillInfoCell(
              BillInfoField.cashier,
              label: 'Served by',
              valueAlign: BillInfoAlign.right,
            ),
          ],
          [BillInfoCell(BillInfoField.number)],
        ],
        [30, 30, 30],
        true,
      );
      for (final paper in [58, 80]) {
        for (final event in ReceiptPrintEvent.values) {
          final settings = PosReceiptSettings(
            paperMm: paper,
            billInfo: grid,
            paidTitle: 'បង្កាន់ដៃ · RECEIPT',
            titleFont: ReceiptTableFont.battambang,
            titleSizePt: 16,
          );
          final saved = PosReceiptSettings.fromConfig({
            'pos_receipt': settings.toJson(),
          });
          expect(saved.billInfo.equalLabelWidths, isTrue);
          final raster = await ReceiptRenderer().render(
            data: PosReceiptSettings.sample({}, event),
            layout: saved.template.layout,
            printer: PrinterGeometry(
              dpi: 203,
              widthDots: paper == 58 ? 384 : 576,
            ),
          );
          try {
            final records = raster.records;
            final title = records.singleWhere(
              (r) =>
                  r.text ==
                  (event == ReceiptPrintEvent.requestBill
                      ? 'ពង្រាង · DRAFT'
                      : 'បង្កាន់ដៃ · RECEIPT'),
            );
            expect(title.font, 'Battambang');
            expect(title.sizePt, 16);
            final start = records
                .singleWhere((r) => r.text == 'A01')
                .bounds
                .left;
            expect(
              records.singleWhere((r) => r.text == (event == ReceiptPrintEvent.requestBill ? 'Dara' : 'Sokha')).bounds.left,
              start,
            );
            expect(
              records
                  .singleWhere((r) => r.text.contains('POS-PRINT-TEST'))
                  .bounds
                  .left,
              start,
            );
            expect(
              records.singleWhere((r) => r.text == 'Served by').bounds.right,
              lessThan(start),
            );
          } finally {
            raster.dispose();
          }
        }
      }
    },
  );

  test(
    'bill grid round-trips, keeps empty cells, and defaults older profiles',
    () {
      const old = ReceiptBillInfo();
      expect(ReceiptBillInfo.fromJson(null).toJson(), old.toJson());
      expect(
        ReceiptBillInfo.fromJson({
          'cells': [[], []],
        }).toJson(),
        old.toJson(),
      );
      const grid = ReceiptBillInfo(
        [
          [
            null,
            BillInfoCell(
              BillInfoField.date,
              label: 'Issued',
              stacked: true,
              labelAlign: BillInfoAlign.right,
              valueAlign: BillInfoAlign.center,
              format: BillValueFormat.time12,
            ),
          ],
          [
            BillInfoCell(
              BillInfoField.total,
              format: BillValueFormat.currencyCode,
            ),
            null,
          ],
        ],
        [45, 15, 30],
      );
      const receipt = PosReceiptSettings(billInfo: grid);
      expect(
        PosReceiptSettings.fromConfig({'pos_receipt': receipt.toJson()})
            .billInfo
            .toJson(),
        grid.toJson(),
      );
    },
  );

  test('bill cells format dates in local time, amounts in the sale currency, and print literal labels', () async {
    for (final width in [58, 80]) {
      final currency = width == 58 ? 'USD' : 'KHR';
      final sample = PosReceiptSettings.sample({
        'business': {
          'currency': currency,
          'timezone': 'Asia/Phnom_Penh',
          'currency_precision': {'USD': 3, 'KHR': 0},
        },
      }, ReceiptPrintEvent.closeSale);
      sample.value['bill']['date'] = '2026-11-26T20:05:00Z';
      sample.value['sale']['guest_cover'] = 1200;
      sample.value['sale']['tip_minor'] = 0;
      sample.value['sale'].remove('note');
      const grid = ReceiptBillInfo(
        [
          [
            BillInfoCell(
              BillInfoField.date,
              label: '{{bill.number}}',
              stacked: true,
              format: BillValueFormat.isoDate,
            ),
            BillInfoCell(
              BillInfoField.date,
              format: BillValueFormat.time12,
              valueAlign: BillInfoAlign.right,
            ),
          ],
          [
            BillInfoCell(
              BillInfoField.tip,
              label: 'Tip',
              format: BillValueFormat.amountOnly,
            ),
            BillInfoCell(BillInfoField.note, label: 'Missing note'),
          ],
          [
            BillInfoCell(BillInfoField.guests, format: BillValueFormat.grouped),
            BillInfoCell(
              BillInfoField.total,
              format: BillValueFormat.currencyCode,
            ),
          ],
        ],
        [45, 15, 30],
      );
      final layout = PosReceiptSettings(
        billInfo: grid,
        paperMm: width,
      ).template.layout;
      final image = await ReceiptRenderer().render(
        data: sample,
        layout: layout,
        printer: PrinterGeometry(dpi: 203, widthDots: width == 58 ? 384 : 576),
      );
      try {
        final labels = image.records.map((r) => r.text);
        expect(
          labels,
          containsAll([
            '{{bill.number}}',
            '2026-11-27',
            '3:05 AM',
            '1,200',
            currency == 'USD' ? 'Tip 0.000' : 'Tip 0',
            currency == 'USD' ? 'USD 8.250' : 'KHR 33,000',
          ]),
        );
        expect(labels, isNot(contains('Missing note')));
        final a = image.records.singleWhere((r) => r.text == '{{bill.number}}');
        final b = image.records.singleWhere((r) => r.text == '3:05 AM');
        expect(a.bounds.right, lessThan(b.bounds.left));
        expect(a.bounds.width / b.bounds.width, closeTo(3, 0.001));
        expect(a.bounds.top, b.bounds.top);
        expect(
          ReceiptFields(
            sample,
            layout,
          ).billCellValue(const BillInfoCell(BillInfoField.number), {}),
          'SAMPLE-POS-PRINT-TEST',
        );
      } finally {
        image.dispose();
      }
    }
  });

  testWidgets(
    'edit a cell, cancel a draft, and resize without moving saved cells',
    (tester) async {
      var grid = const ReceiptBillInfo();
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (_, setState) => ReceiptBillInfoEditor(
                  value: grid,
                  onChanged: (next) => setState(() => grid = next),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Bill information'));
      await tester.pumpAndSettle();
      Future<void> choose(String label, String option) async {
        final control = find.ancestor(
          of: find.text(label),
          matching: find.byType(InputDecorator),
        );
        await tester.ensureVisible(control);
        await tester.tap(control);
        await tester.pumpAndSettle();
        final item = find.text(option).last;
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await choose('Columns', '2');
      await tester.tap(find.text('Equal label widths'));
      await tester.pumpAndSettle();
      expect(grid.equalLabelWidths, isTrue);
      final position = find.byKey(const ValueKey('bill_cell_0_1'));
      await tester.tap(position);
      await tester.pumpAndSettle();
      await choose('Field', 'Time out');
      await tester.enterText(find.byType(TextField), 'Issued');
      await choose('Value format', '12-hour time · 2:30 PM');
      await choose('Label alignment', 'Center');
      await choose('Value alignment', 'Right');
      await tester.tap(find.text('Place label above value'));
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(grid.cells[0][1]?.label, 'Issued');
      expect(grid.cells[0][1]?.field, BillInfoField.timeOut);
      expect(grid.cells[0][1]?.format, BillValueFormat.time12);
      expect(grid.cells[0][1]?.stacked, isTrue);
      expect(grid.cells[0][1]?.labelAlign, BillInfoAlign.center);
      expect(grid.cells[0][1]?.valueAlign, BillInfoAlign.right);
      await tester.tap(position);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Discard');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await choose('Columns', '1');
      await choose('Rows', '2');
      await choose('Columns', '2');
      expect(grid.cells.length, 2);
      expect(grid.equalLabelWidths, isTrue);
      expect(grid.cells[0][1]?.label, 'Issued');
      expect(grid.cells[1][0]?.field, BillInfoField.date);
    },
  );

  for (final platform in [TargetPlatform.windows, TargetPlatform.android]) {
    testWidgets(
      'drag bill cells and resize shared columns on ${platform.name}',
      (tester) async {
        const first = BillInfoCell(BillInfoField.number);
        const second = BillInfoCell(
          BillInfoField.date,
          label: 'Issued',
          valueAlign: BillInfoAlign.right,
          format: BillValueFormat.time12,
        );
        var grid = const ReceiptBillInfo([
          [first, null],
          [null, second],
        ]);
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData(platform: platform),
            locale: const Locale('en'),
            translations: PosTranslations(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: StatefulBuilder(
                  builder: (_, setState) => ReceiptBillInfoEditor(
                    value: grid,
                    onChanged: (v) => setState(() => grid = v),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Bill information'));
        await tester.pumpAndSettle();
        Finder cell(int r, int c) => find.byKey(ValueKey('bill_cell_${r}_$c'));
        Future<void> drag(Finder from, Finder to) async {
          final start = tester.getCenter(from), end = tester.getCenter(to);
          final gesture = await tester.startGesture(start);
          if (platform == TargetPlatform.android) {
            await tester.pump(const Duration(milliseconds: 650));
          }
          await gesture.moveTo(start + (end - start) * .45);
          await tester.pump();
          await gesture.moveTo(end);
          await tester.pump();
          await gesture.up();
          await tester.pumpAndSettle();
        }

        await drag(cell(1, 1), cell(0, 0));
        expect(grid.cells[0][0], same(second));
        expect(grid.cells[1][1], same(first));
        await drag(cell(0, 0), cell(0, 1));
        expect(grid.cells[0][0], isNull);
        expect(grid.cells[0][1], same(second));
        final slider = find.byKey(const ValueKey('bill_width_0'));
        await tester.tapAt(tester.getTopRight(slider) - const Offset(25, -20));
        await tester.pumpAndSettle();
        expect(grid.columnWidths[0], greaterThan(grid.columnWidths[1]));
        expect(
          tester.getSize(cell(0, 0)).width,
          greaterThan(tester.getSize(cell(0, 1)).width),
        );
        expect(
          grid.blocks.every(
            (row) => (row['widths'] as List).first == grid.columnWidths.first,
          ),
          isTrue,
        );
      },
    );
  }
}
