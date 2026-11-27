import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:emenu_pos/core/pos_api.dart';

import 'dart:io';
import 'dart:convert';
import 'package:emenu_pos/core/image_resize.dart';
import 'dart:typed_data';

import 'package:emenu_pos/features/printing/receipt_assets.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/printing/receipt_fields.dart';
import 'package:emenu_pos/features/printing/receipt_print_service.dart';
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
  test('uploaded logo is resized proportionally and available from the saved profile offline', () async {
    final dir = await Directory.systemTemp.createTemp('receipt-logo');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/logo.png');
    await file.writeAsBytes(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAYAAAABgCAYAAAAU9KWJAAAAp0lEQVR4nO3BAQEAAAjDoPUvrUEOVF0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAMefcQBAAK6mEQAAAAASUVORK5CYII='));
    final png = base64Encode(await resizeToPng(file.path, maxEdge: 192));
    final config = {'pos_receipt':PosReceiptSettings(logoPng: png).toJson(), 'receipt_logo_url':'https://example.invalid/business-logo'};
    expect(PosReceiptSettings.fromConfig(config).logoPng, png);
    final logo = (await receiptLogo(config))!;
    addTearDown(logo.dispose);
    expect((logo.width, logo.height), (192,48));
  });
  test('built-in receipt ignores legacy layouts and round-trips profile preferences', () {
    final legacy = {
      'receipt_designs': {
        'templates': [receiptTemplate().data],
      },
    };
    expect(PosReceiptSettings.fromConfig(legacy).paperMm, 80);
    const preferred = PosReceiptSettings(
      paperMm: 58,
      headerFont: 'kh_muol',
      paidCopies: 3,
      items: ReceiptItemSettings(
        widths: {ReceiptItemColumn.description: 48},
        headerBackground: true, headerBorderTop: false, headerBorderBottom: false,
        headerFont: ReceiptTableFont.khMuol, itemFont: ReceiptTableFont.battambang,
        headerSizePt: 10, itemSizePt: 8,
        hiddenColumns: {ReceiptItemColumn.number},
        hiddenDetails: {ReceiptItemDetail.note},
      ),
    );
    final result = PosReceiptSettings.fromConfig({
      ...legacy,
      'pos_receipt': preferred.toJson(),
    });
    expect(result.toJson(), preferred.toJson());
    expect(result.template.copies(ReceiptPrintEvent.closeSale), 3);
    expect(result.template.layout['paper_mm'], 58);
  });
  test('item widths and visibility apply independently to printed rows', () async {
    final sample = PosReceiptSettings.sample({}, ReceiptPrintEvent.requestBill);
    Future<RenderedReceipt> render(ReceiptItemSettings items) async {
      final image = await ReceiptRenderer().render(
        data: sample,
        layout: PosReceiptSettings(items: items).template.layout,
        printer: const PrinterGeometry(dpi: 203, widthDots: 576),
      );
      addTearDown(image.dispose);
      return image;
    }
    final original = await render(const ReceiptItemSettings());
    final changed = await render(const ReceiptItemSettings(
      widths: {ReceiptItemColumn.description: 54},
      hiddenColumns: {ReceiptItemColumn.number, ReceiptItemColumn.discount},
      hiddenDetails: {ReceiptItemDetail.code, ReceiptItemDetail.modifiers, ReceiptItemDetail.note, ReceiptItemDetail.free},
    ));
    final labels = changed.records.map((r) => r.text);
    expect(labels, containsAll(['កាហ្វេទឹកដោះគោ\n· Large', 'Butter croissant', 'Tea', '0.00', 'Qty', 'Price', 'Amount', 'Discount', r'$8.25']));
    expect(labels, isNot(contains('No')));
    expect(labels, isNot(contains('Disc.')));
    expect(labels, isNot(contains('0.50')));
    double width(RenderedReceipt r) => r.records.singleWhere((e) => e.text == 'បរិយាយ').bounds.width;
    expect(width(changed), greaterThan(width(original)));
    final freeOnly = await render(const ReceiptItemSettings(hiddenDetails: {ReceiptItemDetail.free}));
    expect(freeOnly.records.map((r) => r.text), containsAll(['T01 Tea', 'C01 កាហ្វេទឹកដោះគោ\n· Large\n+ Oat milk\n· Less ice', 'No', 'Disc.']));
  });
  test('table fonts, background and each header border follow the saved choices', () async {
    const printer = PrinterGeometry(dpi: 203, widthDots: 576);
    final data = PosReceiptSettings.sample({}, ReceiptPrintEvent.requestBill);
    for (final background in [true, false]) {
      for (final borders in [(true, false), (false, true)]) {
        final layout = PosReceiptSettings(items: ReceiptItemSettings(
          headerBackground: background,
          headerBorderTop: borders.$1, headerBorderBottom: borders.$2,
          headerFont: ReceiptTableFont.khMuol, itemFont: ReceiptTableFont.battambang,
          headerSizePt: 11, itemSizePt: 9,
        )).template.layout;
        final blocks = jsonRows(layout['blocks']);
        final table = blocks.indexWhere((block) => block.containsKey('items'));
        expect(blocks[table - 1]['divider'] == true, borders.$1);
        final raster = await ReceiptRenderer().render(data: data, layout: layout, printer: printer);
        try {
          final heading = raster.records.singleWhere((r) => r.text == 'បរិយាយ');
          final item = raster.records.firstWhere((r) => r.text.startsWith('C01 '));
          expect((heading.font, heading.sizePt), ('Kh Muol', 11.0));
          expect((item.font, item.sizePt), ('Battambang', 9.0));
          final band = await raster.bands(rows: raster.height).single;
          // The gap before Description stays clear of glyphs for every font.
          final x = (heading.bounds.left - printer.points(.75)).round();
          bool dark(int y) => band.rgba[4 * (y * raster.width + x)] < 128;
          expect(dark(heading.bounds.center.dy.round()), background);
          // Body cells begin three points below the header's bottom edge.
          final edge = (item.bounds.top - printer.points(3)).floor();
          if (background) {
            expect(dark(edge - 2), !borders.$2); // White gap before the border.
          } else {
            expect(dark(edge), borders.$2);
          }
        } finally {
          raster.dispose();
        }
      }
    }
  });
  test('legacy receipt headings are retained in their matching name field', () {
    PosReceiptSettings read(String heading) => PosReceiptSettings.fromConfig({
      'pos_receipt': {'template_id': 'pos_receipt', 'heading': heading},
    });
    expect(read('ហាងនំប៉័ង').nameKm, 'ហាងនំប៉័ង');
    expect(read('Bread House').nameEn, 'Bread House');
  });
  test('receipt names, logo and contact details share the correct header area at each width', () async {
    final logo = await receiptTestLogo();
    addTearDown(logo.dispose);
    for (final paper in [58, 80]) {
      for (final placement in ['top', 'left', 'hidden', 'missing']) {
        final settings = PosReceiptSettings(
          paperMm: paper,
          nameKm: 'ហាងនំប៉័ង',
          nameEn: 'Bread House',
          headerFont: 'kh_muol',
          khmerSizePt: 19,
          showLogo: placement != 'hidden',
          logoPosition: placement == 'top' ? 'top' : 'left',
          address: '12 Main Street\nPhnom Penh',
          phone: '012 345 678',
          vatin: 'K001-123',
        );
        expect(
          PosReceiptSettings.fromConfig({'pos_receipt': settings.toJson()})
              .toJson(),
          settings.toJson(),
        );
        final raster = await ReceiptRenderer().render(
          data: PosReceiptSettings.sample({}, ReceiptPrintEvent.requestBill),
          layout: settings.template.layout,
          printer: PrinterGeometry(
            dpi: 203,
            widthDots: paper == 58 ? 384 : 576,
          ),
          logo: placement == 'missing' ? null : logo,
        );
        try {
          final [km, en, address, phone, vat] = raster.records.take(5).toList();
          expect(
            [km.text, en.text, address.text, phone.text, vat.text],
            [
              'ហាងនំប៉័ង',
              'Bread House',
              '12 Main Street\nPhnom Penh',
              'Tel: 012 345 678',
              'VATIN: K001-123',
            ],
          );
          expect(km.font, 'Kh Muol');
          expect(km.sizePt, 19);
          expect(en.font, 'Noto Sans Khmer');
          expect(en.bounds.top, greaterThanOrEqualTo(km.bounds.bottom));
          expect(address.bounds.top, greaterThanOrEqualTo(en.bounds.bottom));
          expect([
            phone.bounds.left,
            vat.bounds.left,
          ], everyElement(address.bounds.left));
          expect(en.bounds.left, km.bounds.left);
          expect(
            km.bounds.left,
            placement == 'left'
                ? greaterThan(address.bounds.left)
                : equals(address.bounds.left),
          );
          expect(
            km.bounds.top,
            placement == 'top' ? greaterThan(50) : lessThan(20),
          );
        } finally {
          raster.dispose();
        }
      }
    }
  });
  for (final paper in [58, 80]) {
    for (final event in ReceiptPrintEvent.values) {
      test('classic receipt renders $paper mm ${event.name}', () async {
        final settings = PosReceiptSettings(
          paperMm: paper,
          headerFont: 'kh_muol',
          nameKm: 'ហាងនំប៉័ង',
          footer: 'អរគុណ!',
        );
        final sample = PosReceiptSettings.sample({}, event);
        final width = paper == 58 ? 384 : 576;
        final raster = await ReceiptRenderer().render(
          data: sample,
          layout: settings.template.layout,
          printer: PrinterGeometry(dpi: 203, widthDots: width),
        );
        addTearDown(raster.dispose);
        final texts = raster.records.map((r) => r.text).toList();
        expect(
          texts,
          containsAll([
            'ហាងនំប៉័ង',
            'C01 កាហ្វេទឹកដោះគោ\n· Large\n+ Oat milk\n· Less ice',
            'B02 Butter croissant',
            'T01 Tea\nFree',
            'No',
            'Disc.',
            '0.50',
            'Price',
            r'$8.25',
            'អរគុណ!',
          ]),
        );
        expect(texts.contains('Cash'), event == ReceiptPrintEvent.closeSale);
        expect(raster.records.first.font, 'Kh Muol');
        expect(
          raster.records.every(
            (r) => r.bounds.right <= width + .01 && r.bounds.left >= 0,
          ),
          isTrue,
        );
        final qty = raster.records.singleWhere((r) => r.text == 'Qty');
        final amount = raster.records.singleWhere((r) => r.text == (paper == 58 ? 'Amt' : 'Amount'));
        expect(qty.bounds.top, amount.bounds.top);
        expect(qty.bounds.height, closeTo(amount.bounds.height, 1));
        final preview = await raster.png();
        expect(preview, isNotEmpty);
        final dir = await Directory('build/receipt-previews')
            .create(recursive: true);
        await File('${dir.path}/classic-$paper-${event.name}.png')
            .writeAsBytes(preview);
      });
    }
  }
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
      isNull,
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
      expect(hidden.height - removed.height, closeTo(heading.bounds.height, 1));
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
