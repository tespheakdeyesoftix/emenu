import 'dart:io';
import 'dart:typed_data';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/printing/receipt_assets.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/printing/receipt_fields.dart';
import 'package:emenu_pos/features/printing/receipt_print_service.dart';
import 'package:emenu_pos/features/printing/receipt_printing.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/printing/receipt_template.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_fixture.dart';

class RecordingPrinter implements ReceiptPrinter {
  final jobs =
      <({int copies, String title, List<ReceiptPaintRecord> records})>[];
  bool fail = false;
  @override
  Future<List<String>> printers() async => ['Test'];
  @override
  Future<PrinterGeometry> geometry(
    ReceiptPrinterSettings settings,
    int paperMm,
  ) async => const PrinterGeometry(dpi: 203, widthDots: 576);
  @override
  Future<void> send(
    ReceiptPrinterSettings settings,
    RenderedReceipt raster, {
    required int paperMm,
    required int dpi,
    required int copies,
    required String title,
    String? outputPath,
  }) async {
    jobs.add((copies: copies, title: title, records: raster.records));
    if (fail) throw StateError('Spool failed');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  testWidgets(
    'multiple active receipts show a dialog before accessing a printer',
    (tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: const Scaffold(),
        ),
      );
      final printing = ReceiptPrinting.instance.printBatch(
        [receiptData()],
        {
          'receipt_designs': {
            'templates': [
              receiptTemplate().data,
              {
                ...receiptTemplate().data,
                'id': 'english',
                'name': 'English receipt',
                'is_default': false,
              },
              {
                ...receiptTemplate().data,
                'id': 'disabled',
                'name': 'Disabled receipt',
                'enabled': false,
              },
            ],
          },
        },
        ReceiptPrintEvent.requestBill,
      );
      await tester.pumpAndSettle();
      expect(find.text('Khmer receipt'), findsOneWidget);
      expect(find.text('English receipt'), findsOneWidget);
      expect(find.text('Disabled receipt'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await printing; // No printer channel or settings-file access after cancellation.
      expect(find.byType(SimpleDialog), findsNothing);
      Get.reset();
    },
  );
  test(
    'ESC/POS geometry respects both template width and physical print head',
    () async {
      final printer = WindowsReceiptPrinter();
      const settings = ReceiptPrinterSettings(
        name: 'Thermal',
        escPos: true,
        widthDots: 576,
      );
      expect((await printer.geometry(settings, 80)).widthDots, 576);
      expect((await printer.geometry(settings, 58)).widthDots, 463);
    },
  );
  test('active/default selection, multiple-choice and cancellation', () async {
    var prompts = 0;
    Future<ReceiptTemplate?> choose(List<ReceiptTemplate> options) async {
      prompts++;
      return options.last;
    }

    Json config(List<Json> templates) => {
      'receipt_designs': {'templates': templates},
    };
    final main = receiptTemplate().data;
    expect(await selectReceiptTemplate(config([]), choose), isNull);
    expect(
      await selectReceiptTemplate(
        config([
          {...main, 'enabled': false},
        ]),
        choose,
      ),
      isNull,
    );
    expect(
      await selectReceiptTemplate(
        config([
          {...main, 'is_default': false},
        ]),
        choose,
      ),
      isNull,
    );
    expect((await selectReceiptTemplate(config([main]), choose))?.id, 'khmer');
    expect(prompts, 0);
    final multiple = config([
      main,
      {...main, 'id': 'english', 'is_default': false},
      {...main, 'type': 'label'},
    ]);
    expect((await selectReceiptTemplate(multiple, choose))?.id, 'english');
    expect(prompts, 1);
    expect(await selectReceiptTemplate(multiple, (_) async => null), isNull);
  });
  test('copy fallback and event counts are validated', () {
    expect(receiptTemplate().copies(ReceiptPrintEvent.requestBill), 1);
    expect(receiptTemplate().copies(ReceiptPrintEvent.closeSale), 2);
    expect(
      ReceiptTemplate({'print_copies': 3}).copies(ReceiptPrintEvent.closeSale),
      3,
    );
    expect(ReceiptTemplate({}).copies(ReceiptPrintEvent.closeSale), 1);
    for (final count in [null, 0, 11, 1.5, '2']) {
      expect(
        () =>
            ReceiptTemplate({'request_bill_copies': count})
                .copies(ReceiptPrintEvent.requestBill),
        throwsFormatException,
      );
    }
  });
  test('English fallback paints visible ink at the right edge', () async {
    final raster = await ReceiptRenderer().render(
      data: receiptData(),
      layout: {
        'version': 1,
        'blocks': [
          {'text': 'RECEIPT', 'align': 'right', 'bold': true},
        ],
      },
      printer: const PrinterGeometry(dpi: 203, widthDots: 576),
    );
    final band = (await raster.bands(rows: 256).toList()).single;
    var first = 576, last = 0, ink = 0;
    for (var y = 0; y < band.height; y++) {
      for (var x = 0; x < band.width; x++) {
        if (band.rgba[(y * band.width + x) * 4] < 100) {
          ink++;
          if (x < first) first = x;
          if (x > last) last = x;
        }
      }
    }
    expect(ink, greaterThan(200));
    expect(first, greaterThan(350));
    expect(last, greaterThan(550));
    raster.dispose();
  });
  test('raw conditions precede formatting; amounts use recorded rate', () {
    final fields = ReceiptFields(receiptData(tax: 0), receiptLayout());
    expect(
      fields.visible({
        'when': {'field': 'sale.tax_minor', 'operator': '>', 'value': 0},
      }, {}),
      false,
    );
    expect(fields.visible({'when_present': 'sale.tax_minor'}, {}), false);
    for (final op in ['==', '>=', '<=']) {
      expect(
        fields.visible({
          'when': {'field': 'sale.tax_minor', 'operator': op, 'value': 0},
        }, {}),
        true,
      );
    }
    expect(
      fields.visible({
        'when': {'field': 'sale.status', 'operator': '!=', 'value': 'paid'},
      }, {}),
      true,
    );
    expect(fields.money(200000, 'USD', r'$#,##0.00'), r'$2,000.00');
    expect(fields.money(525, 'USD', 'KHR'), '21,000 ៛');
    expect(fields.money(21000, 'KHR', 'USD'), r'$5.25');
    expect(fields.money(525, 'USD', '#,##0.##'), '5.25');
    expect(fields.money(500, 'USD', '#,##0.##'), '5');
    final fractionalRate = ReceiptFields(
      ReceiptData({
        ...receiptData().value,
        'sale': {...receiptData().sale, 'secondary_exchange_rate': '4100.5'},
      }),
      receiptLayout(),
    );
    expect(fractionalRate.money(1, 'USD', '#,##0.00 ៛'), '41.01 ៛');
    expect(
      fields.date('2026-11-25T07:30:00Z', 'DD MMM YYYY HH:mm [local]'),
      '25 Nov 2026 14:30 local',
    );
    expect(
      receiptLogoUrl({
        'assets': {'print_logo_url': 'primary'},
        'receipt_designs': {
          'business': {'logo_url': 'fallback'},
        },
      }),
      'primary',
    );
    expect(
      receiptLogoUrl({
        'receipt_designs': {
          'business': {'logo_url': 'fallback'},
        },
      }),
      'fallback',
    );
  });

  for (final paper in [58, 80]) {
    for (final dpi in [203, 300]) {
      for (final status in ['bill_requested', 'paid']) {
        test(
          'renders $paper mm $dpi DPI $status with shaped Khmer and physical sizes',
          () async {
            final logo = await receiptTestLogo();
            addTearDown(logo.dispose);
            final layout = receiptLayout(
              paper: paper,
              font: paper == 58 ? 'Battambang' : 'Noto Sans Khmer',
            );
            final width = ((paper - 8) * dpi / 25.4).round();
            final raster = await ReceiptRenderer().render(
              data: receiptData(status: status),
              layout: layout,
              printer: PrinterGeometry(dpi: dpi, widthDots: width),
              logo: logo,
            );
            addTearDown(raster.dispose);
            final texts = raster.records.map((r) => r.text).toList();
            expect(
              texts.where((t) => t == 'INVOICE').length,
              status == 'bill_requested' ? 1 : 0,
            );
            expect(
              texts.where((t) => t == 'RECEIPT').length,
              status == 'paid' ? 1 : 0,
            );
            expect(texts.join(), contains('កាហ្វេទឹកដោះគោ'));
            expect(texts.join(), contains('សូមអរគុណ!'));
            expect(texts.join(), isNot(contains('Normal')));
            expect(texts.join(), contains('FREE'));
            final business = raster.records.firstWhere(
              (r) => r.text == 'ហាងកាហ្វេអង្គរ',
            );
            expect(business.sizePt, 15);
            expect(business.bold, true);
            expect(business.bounds.height, closeTo(15 * dpi / 72 * 1.375, 2));
            expect(
              raster.records.firstWhere((r) => r.text == 'Regular').bold,
              false,
            );
            expect(
              raster.records.firstWhere((r) => r.text == r'$5.25').sizePt,
              14,
            );
            for (final record in raster.records) {
              expect(record.bounds.right, lessThanOrEqualTo(width + .1));
              expect(record.bounds.bottom, lessThan(raster.height));
            }
            final dir = await Directory('build/receipt-previews')
                .create(recursive: true);
            await File('${dir.path}/$paper-$dpi-$status.png')
                .writeAsBytes(await raster.png());
            final bands = await raster.bands(rows: 127).toList();
            expect(bands.fold<int>(0, (n, b) => n + b.height), raster.height);
            final whole = (await raster.bands(rows: 4096).toList());
            final combined = BytesBuilder();
            final reference = BytesBuilder();
            for (final b in bands) {
              combined.add(b.rgba);
            }
            for (final b in whole) {
              reference.add(b.rgba);
            }
            expect(
              combined.takeBytes(),
              reference.takeBytes(),
              reason: 'Every scanline survives band boundaries',
            );
          },
        );
      }
    }
  }
  test(
    'hidden blocks consume no space and KHR format ends with riel',
    () async {
      final layout = receiptLayout()..['currency_format'] = 'KHR';
      final data = receiptData(tax: 0, discount: 0);
      const geometry = PrinterGeometry(dpi: 203, widthDots: 576);
      final hidden = await ReceiptRenderer().render(
        data: data,
        layout: layout,
        printer: geometry,
      );
      final removed = await ReceiptRenderer().render(
        data: data,
        layout: {
          ...layout,
          'blocks': jsonRows(layout['blocks'])
              .where((b) => !b.containsKey('when'))
              .toList(),
        },
        printer: geometry,
      );
      // The removed INVOICE block is the only visible block removed by this filter.
      final heading = hidden.records.singleWhere((r) => r.text == 'INVOICE');
      expect(
        hidden.height - removed.height,
        closeTo(heading.bounds.height, 1),
      );
      expect(hidden.records.map((r) => r.text).join(), contains('20,000 ៛'));
      expect(
        hidden.records.any(
          (r) => r.text.startsWith('Tax ') || r.text.startsWith('Discount '),
        ),
        false,
      );
      await File('build/receipt-previews/80-203-khr.png')
          .writeAsBytes(await hidden.png());
      hidden.dispose();
      removed.dispose();
    },
  );
  test(
    'ESC/POS bands and copies have exact framing without driver multiplication',
    () {
      final pixels = Uint8List.fromList([0, 0, 0, 255, 255, 255, 255, 255]);
      final bands = [
        ReceiptRasterBand(0, 2, 1, pixels),
        ReceiptRasterBand(1, 2, 1, pixels),
      ];
      final copy = <int>[
        27,
        64,
        27,
        97,
        0,
        29,
        118,
        48,
        0,
        1,
        0,
        1,
        0,
        128,
        29,
        118,
        48,
        0,
        1,
        0,
        1,
        0,
        128,
        27,
        100,
        3,
        29,
        86,
        1,
      ];
      expect(encodeEscPos(bands, copies: 2), [...copy, ...copy]);
      expect(() => encodeEscPos([bands.last], copies: 1), throwsArgumentError);
    },
  );
  test(
    'successful actions print once; failed spool is not replayed automatically',
    () async {
      final printer = RecordingPrinter();
      final service = ReceiptPrintService(printer: printer);
      const settings = ReceiptPrinterSettings(name: 'Test');
      Future<bool> print(
        ReceiptData data,
        ReceiptPrintEvent event, {
        bool automatic = true,
      }) => service.print(
        data: data,
        template: receiptTemplate(),
        event: event,
        settings: settings,
        automatic: automatic,
      );
      expect(await print(receiptData(), ReceiptPrintEvent.requestBill), true);
      expect(await print(receiptData(), ReceiptPrintEvent.requestBill), false);
      expect(
        await print(receiptData(status: 'paid'), ReceiptPrintEvent.closeSale),
        true,
      );
      expect(printer.jobs.map((j) => j.copies), [1, 2]);
      await expectLater(
        print(receiptData(), ReceiptPrintEvent.closeSale),
        throwsFormatException,
      );
      printer.fail = true;
      final next = ReceiptData({
        ...receiptData().value,
        'sale': {...receiptData().sale, 'revision': 3},
      });
      await expectLater(
        print(next, ReceiptPrintEvent.requestBill),
        throwsStateError,
      );
      expect(await print(next, ReceiptPrintEvent.requestBill), false);
      printer.fail = false;
      expect(
        await print(next, ReceiptPrintEvent.requestBill, automatic: false),
        true,
      );
      expect(printer.jobs.length, 4);
    },
  );
}
