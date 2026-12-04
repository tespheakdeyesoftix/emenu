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
    required PrinterGeometry geometry,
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
  test('POS bill and paid receipt group matching items in first-seen order', () async {
    const mods = [
      {'id': 'milk', 'label': 'Milk'},
      {'id': 'ice', 'label': 'Ice'},
    ];
    final coffee = <String, dynamic>{
      'product_name': 'Coffee', 'unit': 'cup', 'portion_name': 'Small',
      'quantity': 1.25, 'unit_price_minor': 201, 'discount_bps': 1000,
      'discount_minor': 25, 'total_minor': 226, 'modifiers': mods, 'note': 'Hot',
    };
    for (final event in ReceiptPrintEvent.values) {
      final sample = PosReceiptSettings.sample({}, event);
      final receipt = ReceiptData({
        ...sample.value,
        'products': [
          coffee,
          {...coffee, 'product_name': 'Tea'},
          {...coffee, 'modifiers': mods.reversed.toList(), 'quantity': 0.5,
            'discount_minor': 10, 'total_minor': 91, 'note': 'Cold'},
          {...coffee, 'unit': 'bottle'},
          {...coffee, 'portion_name': 'Large'},
          {...coffee, 'unit_price_minor': 301},
          {...coffee, 'discount_bps': 2000},
          {...coffee, 'discount_bps': null},
          {...coffee, 'discount_bps': null, 'discount_minor': 26},
          {...coffee, 'is_free': true},
          {...coffee, 'modifiers': [mods.first]},
        ],
      });
      final layout = PosReceiptSettings().template.layout;
      final rows = ReceiptFields(receipt, layout).groupedProducts();
      expect(rows, hasLength(10));
      expect(rows.map((row) => row['line_number']), List.generate(10, (i) => i + 1));
      expect(rows[1]['product_name'], 'Tea');
      expect(rows.first['quantity'], 1.75);
      expect(rows.first['discount_minor'], 35);
      expect(rows.first['total_minor'], 317);
      expect(rows.first['note'], '1.25 × Hot\n0.5 × Cold');
      expect(receipt.value['products'], hasLength(11));
      final image = await ReceiptRenderer().render(data: receipt, layout: layout,
        printer: const PrinterGeometry(dpi: 203, widthDots: 576));
      try {
        expect(image.records.map((r) => r.text), containsAll(['1.75', '3.17', '10%']));
      } finally {
        image.dispose();
      }
    }
  });
  test('grand total dividers frame the visible currency rows independently', () {
    for (final secondary in [false, true]) {
      for (final top in [false, true]) {
        for (final bottom in [false, true]) {
          final saved = PosReceiptSettings(showSecondaryTotal: secondary,
            totalDividerTop: top, totalDividerBottom: bottom).toJson();
          final settings = PosReceiptSettings.fromConfig({'pos_receipt': saved});
          final blocks = jsonRows(settings.template.layout['blocks']);
          final main = blocks.indexWhere((row) => row['summary_amount'] == 'sale.payable');
          expect(blocks[main - 1]['divider'] == true, top);
          if (secondary) expect(blocks[main + 1]['summary_amount'], 'summary.secondary_total');
          final end = main + (secondary ? 2 : 1);
          expect(blocks[end]['divider'] == true, bottom);
          expect(blocks[end + (bottom ? 1 : 0)]['each'], 'payments');
        }
      }
    }
  });
  test('receipt variants render their saved product language with legacy fallback', () async {
    final config = {'pos_receipt': {
      ...const PosReceiptSettings(templateName:'Receipt KH', productLanguage:'km').toJson(),
      'variants': [const PosReceiptSettings(templateName:'Receipt EN', productLanguage:'en').toJson()],
    }};
    for (final variant in PosReceiptSettings.templates(config)) {
      for (final event in ReceiptPrintEvent.values) {
        final data = PosReceiptSettings.sample({}, event);
        final olderItem = data.value['products'][1] as Map;
        olderItem.remove('name_en');
        olderItem.remove('name_km');
        final image = await ReceiptRenderer().render(data: data, layout: variant.template.layout,
          printer: const PrinterGeometry(dpi:203, widthDots:576));
        addTearDown(image.dispose);
        expect(image.records.firstWhere((row) => row.text.startsWith('C01 ')).text,
          contains(variant.productLanguage == 'km' ? 'កាហ្វេទឹកដោះគោ' : 'Milk coffee'));
        expect(image.records.firstWhere((row) => row.text.startsWith('B02 ')).text, contains('Butter croissant'));
      }
    }
  });
  test('receipt number code is centered below the paid footer only', () async {
    expect(PosReceiptSettings.fromConfig({}).receiptNumberCode, ReceiptNumberCode.none);
    const number = 'INV-202611-000003';
    for (final paper in [58, 80]) {
      final printer = PrinterGeometry(dpi: 203, widthDots: paper == 58 ? 384 : 576);
      for (final event in ReceiptPrintEvent.values) {
        final data = PosReceiptSettings.sample({}, event);
        data.value['bill']['number'] = number;
        Uint8List? baseline;
        for (final code in ReceiptNumberCode.values) {
          final settings = PosReceiptSettings.fromConfig({
            'pos_receipt': PosReceiptSettings(paperMm: paper, receiptNumberCode: code).toJson(),
          });
          expect(settings.receiptNumberCode, code);
          final raster = await ReceiptRenderer().render(
            data: data, layout: settings.template.layout, printer: printer,
          );
          try {
            final png = await raster.png();
            if (code == ReceiptNumberCode.none) baseline = png;
            if (event == ReceiptPrintEvent.requestBill) {
              expect(png, orderedEquals(baseline!));
            } else if (code != ReceiptNumberCode.none) {
              final band = await raster.bands(rows: raster.height).single;
              final footer = raster.records.last;
              expect(footer.text, settings.footer);
              var left = raster.width, right = -1;
              for (var y = footer.bounds.bottom.ceil(); y < raster.height; y++) {
                for (var x = 0; x < raster.width; x++) {
                  if (band.rgba[(y * raster.width + x) * 4] == 0) {
                    if (x < left) left = x;
                    if (x > right) right = x;
                  }
                }
              }
              expect(right - left, greaterThan(32));
              expect(left, closeTo(raster.width - right - 1, 1));
            }
            final output = Platform.environment['RECEIPT_CODE_TEST_OUTPUT'];
            if (output != null) {
              await Directory(output).create(recursive: true);
              await File('$output/$paper-${event.name}-${code.name}.png').writeAsBytes(png);
            }
          } finally {
            raster.dispose();
          }
        }
      }
    }
  });
  test('older profiles keep their product discount label and omit unused rows', () {
    final settings = PosReceiptSettings.fromConfig({
      'pos_receipt': {
        'template_id': 'pos_receipt',
        'summary_labels': {'discount': 'Item savings'},
      },
    });
    final product = settings.summaryLabel(ReceiptSummaryLabel.discount);
    final bill = settings.summaryLabel(ReceiptSummaryLabel.billDiscount);
    expect(product, 'Item savings');
    expect(bill, 'Bill Discount');
    final data = PosReceiptSettings.sample({}, ReceiptPrintEvent.requestBill);
    final sale = data.value['sale'] as Map;
    sale['discount_minor'] = sale['bill_discount_amount_minor'];
    expect(data.discountLines(productLabel: product, billLabel: bill),
        [{'label': 'Bill Discount', 'amount_minor': 25}]);
    sale['bill_discount_amount_minor'] = 0;
    expect(data.discountLines(productLabel: product, billLabel: bill),
        [{'label': 'Item savings', 'amount_minor': 25}]);
    sale['discount_minor'] = 0;
    expect(data.discountLines(productLabel: product, billLabel: bill), isEmpty);
  });
  test('discounts print in the form applied to the bill and each item', () async {
    for (final event in ReceiptPrintEvent.values) {
      for (final paper in [58, 80]) {
        final data = PosReceiptSettings.sample({}, event);
        final sale = data.value['sale'] as Map;
        final products = data.value['products'] as List;
        products.first['discount_bps'] = 800;
        products.first['discount_minor'] = 44;
        products[1]['discount_minor'] = 50;
        sale['bill_discount'] = {'percent_bps': 1250};
        sale['bill_discount_amount_minor'] = 88;
        sale['discount_minor'] = 182;
        final receipt = await ReceiptRenderer().render(
          data: data,
          layout: PosReceiptSettings(
            paperMm: paper,
            summaryLabels: const {
              ReceiptSummaryLabel.discount: 'Item savings',
              ReceiptSummaryLabel.billDiscount: 'Bill savings',
            },
          ).template.layout,
          printer: PrinterGeometry(dpi: 203, widthDots: paper == 58 ? 384 : 576),
        );
        try {
          final text = receipt.records.map((record) => record.text).toList();
          expect(text, containsAllInOrder(['8%', '0.50', 'Item savings', r'$0.94',
            'Bill savings (12.5%)', r'$0.88']));
          expect(text, isNot(contains('0.44')));
        } finally {
          receipt.dispose();
        }
        sale.remove('bill_discount_amount_minor');
        sale['bill_discount'] = {'amount_minor': 88};
        expect(data.discountLines(productLabel: 'Items', billLabel: 'Bill'), [
          {'label': 'Items', 'amount_minor': 94},
          {'label': 'Bill', 'amount_minor': 88},
        ]);
      }
    }
  });
  test('summary uses saved labels, currency precision and the bill exchange rate', () async {
    for (final event in ReceiptPrintEvent.values) {
      for (final primary in ['USD', 'KHR']) {
        final usd = primary == 'USD';
        final data = PosReceiptSettings.sample({
          'business': {
            'currency': primary,
            'secondary_exchange_rate': usd ? '4000' : '0.00025',
            'currency_precision': {'USD': 2, 'KHR': 1},
          },
        }, event);
        data.value['business']['secondary_exchange_rate'] = '10';
        final secondary = usd ? 'KHR' : 'USD';
        final converted = usd ? '33,000.0 ៛' : r'$8.25';
        for (final (total, rate, quoteSecondary) in [
          (true, true, true), (true, false, true), (false, true, false),
          (false, false, true),
        ]) {
          final settings = PosReceiptSettings.fromConfig({'pos_receipt':
            PosReceiptSettings(showSecondaryTotal: total, showExchangeRate: rate,
              rateInSecondaryCurrency: quoteSecondary, showBillNote: true,
              summaryLabels: {ReceiptSummaryLabel.total: 'Amount due',
                ReceiptSummaryLabel.subtotal: 'Before tax',
                ReceiptSummaryLabel.discount: 'Savings',
                ReceiptSummaryLabel.exchangeRate: 'Rate',
                if (rate) ReceiptSummaryLabel.secondaryTotal: 'Equivalent',
                ReceiptSummaryLabel.payment: 'Paid by'}).toJson()});
          final receipt = await ReceiptRenderer().render(data: data, layout: settings.template.layout,
            printer: const PrinterGeometry(dpi: 203, widthDots: 384));
          try {
            final lines = receipt.records.map((r) => r.text).toList();
            expect(lines, containsAllInOrder(['Before tax', 'Savings', 'VAT - 8%', 'Local tax - 2%', 'Amount due']));
            final main = lines.indexOf('Amount due');
            final afterMain = lines.sublist(main + 2);
            if (total) {
              expect(afterMain.take(2), [rate ? 'Equivalent' : 'Total ($secondary)', converted]);
            } else {
              expect(afterMain, isNot(contains(rate ? 'Equivalent' : 'Total ($secondary)')));
            }
            if (event == ReceiptPrintEvent.closeSale) expect(afterMain, contains('Paid by · Cash'));
            if (rate) {
              expect(afterMain.sublist(afterMain.indexOf('Birthday table') - 2,
                afterMain.indexOf('Birthday table')), ['Rate', '1 USD = 4,000 KHR']);
            } else {
              expect(afterMain, isNot(contains('Rate')));
            }
          } finally {
            receipt.dispose();
          }
        }
      }
    }
    final sample = PosReceiptSettings.sample({}, ReceiptPrintEvent.requestBill);
    sample.value['sale']['currency'] = 'KHR';
    sample.value['sale']['secondary_exchange_rate'] = '2.483238142537869e-4';
    final scientific = ReceiptFields(sample, {});
    expect(scientific.format('summary.rate_in_main'), '1 USD = 4,027 KHR');
    expect(scientific.format('sale.secondary_exchange_rate'), '1 USD = 4,027 KHR');
    expect(scientific.money(4027, 'KHR', 'USD'), r'$1.00');
    sample.value['sale']['currency'] = 'USD';
    sample.value['sale']['payable_minor'] = 0;
    expect(ReceiptFields(sample, {}).format('summary.secondary_total'), '0 ៛');
    for (final invalid in [null, '0', 'invalid']) {
      sample.value['sale']['secondary_exchange_rate'] = invalid;
      final fields = ReceiptFields(sample, {});
      expect(fields.format('summary.secondary_total'), isEmpty);
      expect(fields.format('summary.rate_in_secondary'), isEmpty);
    }
  });
  test('uploaded logo is resized proportionally and available from the saved profile offline', () async {
    final dir = await Directory.systemTemp.createTemp('receipt-logo');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/logo.png');
    await file.writeAsBytes(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAYAAAABgCAYAAAAU9KWJAAAAp0lEQVR4nO3BAQEAAAjDoPUvrUEOVF0AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAMefcQBAAK6mEQAAAAASUVORK5CYII='));
    final png = await resizeToPng(file.path, maxEdge: 192);
    final assets = ReceiptAssets(directory: () async => dir);
    final scope = {'_api_origin':'https://bakery.test','_business_id':'bakery'};
    const url='/media/receipt-logo';
    await assets.store(scope,url,png);
    final config = {'pos_receipt':PosReceiptSettings(logoUrl: url).toJson(), 'receipt_logo_url':'https://example.invalid/business-logo'};
    expect(PosReceiptSettings.fromConfig(config).logoUrl, url);
    final logo = (await assets.image(scope,PosReceiptSettings.fromConfig(config).logoUrl))!;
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
        titles: {ReceiptItemColumn.description: 'Menu item'},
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
    expect(result.items.titles[ReceiptItemColumn.description], 'Menu item');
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
    expect(labels, containsAll(['កាហ្វេទឹកដោះគោ - Large\ndiscount: \$0.25', 'Butter croissant', 'Tea', '0.00', 'Qty', 'Price', 'Amount', 'Product Discount', 'Bill Discount', r'$8.25']));
    expect(labels, isNot(contains('No')));
    expect(labels, isNot(contains('Disc.')));
    expect(labels, isNot(contains('0.25')));
    double width(RenderedReceipt r) => r.records.singleWhere((e) => e.text == 'បរិយាយ').bounds.width;
    expect(width(changed), greaterThan(width(original)));
    final freeOnly = await render(const ReceiptItemSettings(hiddenDetails: {ReceiptItemDetail.free}));
    expect(freeOnly.records.map((r) => r.text), containsAll(['T01 Tea', 'C01 កាហ្វេទឹកដោះគោ - Large\nAdd Oat milk\n· Less ice', 'No', 'Disc.']));
  });
  test('hidden discount column prints the saved item discount after the note', () async {
    for (final event in ReceiptPrintEvent.values) {
      for (final (paper, currency, label, amount) in [
        (58, 'USD', 'discount', r'$25.00'),
        (80, 'KHR', 'បញ្ចុះតម្លៃ', '100,000 ៛'),
      ]) {
        final sample = PosReceiptSettings.sample({'business': {'currency': currency}}, event);
        final products = sample.value['products'] as List;
        final savedAmount = currency == 'USD' ? 2500 : 100000;
        products.first['discount_bps'] = 5000;
        products.first['discount_minor'] = savedAmount;
        products[1]['discount_minor'] = savedAmount;
        final settings = PosReceiptSettings(
          paperMm: paper,
          items: ReceiptItemSettings(
            hiddenColumns: const {ReceiptItemColumn.discount},
            titles: {if (currency == 'KHR') ReceiptItemColumn.discount: label},
          ),
        );
        final raster = await ReceiptRenderer().render(
          data: sample, layout: settings.template.layout,
          printer: PrinterGeometry(dpi: 203, widthDots: paper == 58 ? 384 : 576),
        );
        addTearDown(raster.dispose);
        final text = raster.records.map((record) => record.text);
        expect(text, containsAll([
          'C01 កាហ្វេទឹកដោះគោ - Large\nAdd Oat milk\n· Less ice\n$label(50%): $amount',
          'B02 Butter croissant\n$label: $amount',
          'T01 Tea - FREE',
        ]));
        final longLabel = List.filled(4, label).join(' ');
        final longer = await ReceiptRenderer().render(
          data: sample,
          layout: PosReceiptSettings(
            paperMm: paper,
            items: ReceiptItemSettings(
              hiddenColumns: const {ReceiptItemColumn.discount},
              titles: {ReceiptItemColumn.discount: longLabel},
            ),
          ).template.layout,
          printer: PrinterGeometry(dpi: 203, widthDots: paper == 58 ? 384 : 576),
        );
        addTearDown(longer.dispose);
        for (final prefix in ['C01 ', 'B02 ']) {
          double height(RenderedReceipt receipt) => receipt.records
              .singleWhere((row) => row.text.startsWith(prefix)).bounds.height;
          expect(height(longer), closeTo(height(raster), 1));
        }
      }
    }
  });
  test('saved tax rates, recorded amounts and free product names print on both paper widths', () async {
    for (final paper in [58, 80]) {
      final sample = PosReceiptSettings.sample({}, ReceiptPrintEvent.requestBill);
      sample.value['sale']['tax_rule']['tax_2_rate'] = 2.5;
      sample.value['products'].last['note'] = 'Iced';
      final settings = PosReceiptSettings(paperMm: paper,
          items: const ReceiptItemSettings(titles: {ReceiptItemColumn.number: '#', ReceiptItemColumn.amount: 'Net'}));
      final raster = await ReceiptRenderer().render(data: sample, layout: settings.template.layout,
          printer: PrinterGeometry(dpi: 203, widthDots: paper == 58 ? 384 : 576));
      addTearDown(raster.dispose);
      final texts = raster.records.map((r) => r.text).toList();
      expect(texts, containsAll(['#', 'Net', 'T01 Tea - FREE\n· Iced']));
      expect(texts.sublist(texts.indexOf('VAT - 8%'), texts.indexOf('Local tax - 2.5%') + 2),
          ['VAT - 8%', r'$0.60', 'Local tax - 2.5%', r'$0.15']);
      expect(texts, isNot(contains('Tax')));
      sample.value['sale']['tax_minor'] = 0;
      sample.value['sale']['tax_rule'] = {'tax_mode': 'disabled'};
      sample.value['sale']['tax_1_amount'] = sample.value['sale']['tax_2_amount'] = 0;
      expect(sample.taxLines, isEmpty);
      sample.value['sale']['tax_rule'] = null;
      sample.value['sale']['tax_minor'] = 75;
      sample.value['sale']['tax_rate_bps'] = 1000;
      expect(sample.taxLines, [{'label': 'Tax - 10%', 'amount_minor': 75}]);
    }
  });
  test('the business name switch hides custom and fallback receipt names', () async {
    for (final (names, expected) in [
      (const <String, String>{}, ['Registered bakery']),
      (
        const {'business_name_km': 'ហាងនំប៉័ង', 'business_name_en': 'Bread House'},
        ['ហាងនំប៉័ង', 'Bread House'],
      ),
    ]) {
      final saved = {
        'template_id': 'pos_receipt',
        'logo_position': 'left',
        'address': '12 Main Street',
        ...names,
      };
      final shown = PosReceiptSettings.fromConfig({'pos_receipt': saved});
      final hidden = PosReceiptSettings.fromConfig({
        'pos_receipt': {...saved, 'show_business_name': false},
      });
      expect(shown.showBusinessName, isTrue);
      expect(hidden.toJson()['show_business_name'], isFalse);
      expect(hidden.nameKm, shown.nameKm);
      expect(hidden.nameEn, shown.nameEn);
      final logo = jsonRows(hidden.template.layout['blocks']).first;
      expect(logo['logo_mm'], isNotNull);
      expect(logo['beside'], isNull);
      for (final event in ReceiptPrintEvent.values) {
        final sample = PosReceiptSettings.sample({
          'business': {'name': 'Registered bakery'},
        }, event);
        for (final settings in [shown, hidden]) {
          final raster = await ReceiptRenderer().render(
            data: sample,
            layout: settings.template.layout,
            printer: const PrinterGeometry(dpi: 203, widthDots: 576),
          );
          try {
            final text = raster.records.map((record) => record.text);
            expect(text, contains('12 Main Street'));
            for (final name in expected) {
              expect(
                text,
                settings.showBusinessName ? contains(name) : isNot(contains(name)),
              );
            }
          } finally {
            raster.dispose();
          }
        }
      }
    }
  });

  test('only the requested invoice prints the centered bank QR below the note', () async {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAECAYAAACzzX7wAAAAFUlEQVR4nGNkYGD4z4AHMOGTpI4CAIIUAQeqcFo1AAAAAElFTkSuQmCC';
    for (final paper in [58, 80]) {
      final printer = PrinterGeometry(dpi: 203, widthDots: paper == 58 ? 384 : 576);
      final invoice = PosReceiptSettings.sample({}, ReceiptPrintEvent.requestBill);
      final paid = PosReceiptSettings.sample({}, ReceiptPrintEvent.closeSale);
      Future<RenderedReceipt> render(ReceiptData data, PosReceiptSettings settings) async {
        final stored = PosReceiptSettings.fromConfig({'pos_receipt': settings.toJson()});
        final qr = stored.bankQrUrl == null ? null : await decodeReceiptBytes(base64Decode(png));
        final raster = await ReceiptRenderer().render(data: data, layout: stored.template.layout, printer: printer,bankQr:qr);
        qr?.dispose();
        addTearDown(raster.dispose);
        return raster;
      }
      final base = await render(invoice, PosReceiptSettings(paperMm: paper));
      final configured = PosReceiptSettings(paperMm: paper, summaryMarginPercent: 35,
          showBillNote: true, bankQrUrl: '/media/qr', bankQrWidthMm: 24, bankQrHeightMm: 8);
      final changed = await render(invoice, configured);
      ReceiptPaintRecord at(RenderedReceipt r, String s) => r.records.firstWhere((v) => v.text == s);
      expect(base.records.any((r) => r.text == 'Birthday table'), isFalse);
      expect(at(changed, 'Subtotal').bounds.left - at(base, 'Subtotal').bounds.left,
          closeTo((printer.widthDots - printer.mm(4)) * .35, .01));
      expect(at(changed, r'$8.00').bounds.right, closeTo(at(base, r'$8.00').bounds.right, .01));
      final note = at(changed, 'Birthday table').bounds;
      expect(note.top, greaterThanOrEqualTo(at(changed, 'សរុប / Total').bounds.bottom));
      expect(note.left, at(base, 'Subtotal').bounds.left);
      // The fixture is a solid black 2:1 image. At the 8 mm height limit it is 16 mm wide.
      final y = (note.bottom + printer.mm(7)).round();
      final band = await changed.bands().firstWhere((b) => b.top <= y && y < b.top + b.height);
      final dark = [for (int x = 0; x < band.width; x++)
        if (band.rgba[((y-band.top)*band.width+x)*4] < 64) x];
      expect(dark.length, closeTo(printer.mm(16), 2));
      expect((dark.first + dark.last + 1) / 2, closeTo(printer.widthDots/2, 1));
      final paidWithQr = await render(paid, configured);
      final paidWithoutQr = await render(paid, PosReceiptSettings(
          paperMm: paper, summaryMarginPercent: 35, showBillNote: true));
      expect(await paidWithQr.png(), orderedEquals(await paidWithoutQr.png()));
    }
  });
  test('compact product rows draw dividers only between complete items', () async {
    for (final paper in [58, 80]) {
      final printer = PrinterGeometry(dpi: 203, widthDots: paper == 58 ? 384 : 576);
      for (final event in ReceiptPrintEvent.values) {
        final data = PosReceiptSettings.sample({}, event);
        for (final enabled in [false, true]) {
          final settings = PosReceiptSettings(paperMm: paper,
            items: ReceiptItemSettings(itemDivider: enabled));
          final stored = PosReceiptSettings.fromConfig({'pos_receipt': settings.toJson()});
          final receipt = await ReceiptRenderer().render(data: data,
              layout: stored.template.layout, printer: printer);
          try {
            final image = await receipt.bands(rows: receipt.height).single;
            final descriptions = [
              for (final code in ['C01', 'B02', 'T01'])
                receipt.records.singleWhere((r) => r.text.startsWith('$code ')).bounds,
            ];
            for (var i = 0; i < descriptions.length; i++) {
              final bottom = descriptions[i].bottom;
              final y = (bottom + printer.points(1)).floor();
              // A solid rule crosses the blank margin inside the table.
              final x = printer.mm(2).ceil() + 1;
              expect(image.rgba[(y * image.width + x) * 4] < 150,
                  enabled && i < descriptions.length - 1);
              if (i + 1 < descriptions.length) {
                expect(descriptions[i + 1].top - bottom, closeTo(printer.points(2), .01));
              }
            }
          } finally {
            receipt.dispose();
          }
        }
      }
    }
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
          logoWidthMm: placement == 'top' ? 8 : 60,
          logoHeightMm: placement == 'top' ? 60 : 10,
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
          if (placement == 'left') {
            // The square logo hits the 10 mm height limit, then a 2 mm gap.
            expect(km.bounds.left - address.bounds.left,
                closeTo(12 * 203 / 25.4, 0.01));
          }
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
            'C01 កាហ្វេទឹកដោះគោ - Large\nAdd Oat milk\n· Less ice',
            'B02 Butter croissant',
            'T01 Tea - FREE',
            'No',
            'Disc.',
            '0.25',
            'Product Discount',
            'Bill Discount',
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
