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
      const grid = ReceiptBillInfo([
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
      ]);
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
      const grid = ReceiptBillInfo([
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
      ]);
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
        expect(a.bounds.top, b.bounds.top);
        expect(
          ReceiptFields(
            sample,
            layout,
          ).billCellValue(const BillInfoCell(BillInfoField.number), {}),
          'SAMPLE · POS-PRINT-TEST',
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
      final position = find.byKey(const ValueKey('bill_cell_0_1'));
      await tester.tap(position);
      await tester.pumpAndSettle();
      await choose('Field', 'Bill date');
      await tester.enterText(find.byType(TextField), 'Issued');
      await choose('Value format', '12-hour time · 2:30 PM');
      await choose('Label alignment', 'Center');
      await choose('Value alignment', 'Right');
      await tester.tap(find.text('Place label above value'));
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(grid.cells[0][1]?.label, 'Issued');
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
      expect(grid.cells[0][1]?.label, 'Issued');
      expect(grid.cells[1][0]?.field, BillInfoField.date);
    },
  );
}
