import 'dart:io';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/printing/kitchen_dispatcher.dart';
import 'package:emenu_pos/features/printing/kitchen_order_store.dart';
import 'package:emenu_pos/features/printing/printer_mapping_store.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/printing/templates/kitchen_order.dart';
import 'package:emenu_pos/features/printing/templates/label_sticker.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/settings/setting_services.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as fixture;
import 'receipt_printing_test.dart' show RecordingPrinter;

class _PaperOutPrinter extends RecordingPrinter {
  bool outOfPaper = true;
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
    if (outOfPaper && jobs.length == 1)
      throw const FormatException('Paper out');
    await super.send(
      settings,
      raster,
      paperMm: paperMm,
      geometry: geometry,
      copies: copies,
      title: title,
      outputPath: outputPath,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  test('sample and queued order send identical label bytes after changing stock', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    final register = RegisterController(db);
    register.installation.value = await db.installation();
    final snapshot = fixture.snapshot('morning');
    snapshot['tables'].add({'id': 'second_table', 'label': 'A2', 'status': 'available'});
    final logical = {'id': 'cup', 'printer_type': 'Label Printer', 'printer_name': 'Cups'};
    snapshot['context']['printers'] = [logical];
    snapshot['catalog']['products'] = [{...fixture.coffee, 'label_printers': [logical]}];
    register.snapshot.value = snapshot;
    await db.saveSnapshot(fixture.profileId, snapshot);
    final dir = await Directory.systemTemp.createTemp('label-stock-');
    addTearDown(() => dir.delete(recursive: true));
    final mappings = PrinterMappingStore(directory: () async => dir);
    final service = SettingService(register, mappings: mappings);
    final store = KitchenOrderStore(db);
    final scope = service.scope;
    const device = ReceiptPrinterSettings(name: 'Test XP', escPos: true, labelHeightMm: 40);
    await mappings.save(scope, 'cup', [device]);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final sizes = <(int, int)>[];
    final outputs = <Uint8List>[];
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (call) async {
      final args = call.arguments as Map;
      if (call.method == 'geometry') {
        final width = args['paperMm'] as int, height = args['labelHeightMm'] as int;
        sizes.add((width, height));
        return {'dpi': 203, 'widthDots': width * 8 - 32, 'heightDots': height * 8,
          'hardwareLeftDots': 16, 'labelTspl': true};
      }
      expect(call.method, 'labelTspl');
      outputs.add(args['bytes'] as Uint8List);
      return outputs.length;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, null));
    final authority = RegisterAuthority(db, now: () => fixture.overnight);
    final dispatcher = KitchenDispatcher(db, mappings: mappings);
    await store.saveSticker(scope, LabelSticker({'width': 50, 'height': 40}));
    for (final size in [(30, 10), (37, 23)]) {
      await authority.execute(commandId: 'stock_${size.$1}', operatorId: 'owner',
        action: RegisterAction.hold, body: {...fixture.order(),
          'table_id': size.$1 == 30 ? 'table' : 'second_table',
          'table_status': 'occupied', 'submit_order': true});
      final job = await db.select(db.kitchenPrintJobs).getSingle();
      await dispatcher.deliver(job);
      final label = LabelSticker({'width': size.$1, 'height': size.$2, 'margin_top_mm': 1});
      await store.saveSticker(scope, label);
      final batch = jsonObjectFromString(job.payload);
      await service.printTicketSample(expectedScope: scope, printerType: 'Label Printer',
        widthMm: size.$1, heightMm: size.$2, render: (geometry, _, _) =>
          label.render(label.pages(jsonRows(batch['items'])).single, batch['bill_id'], geometry,
            saleNumber: batch['document_number'], tableNumber: batch['table']));
      await dispatcher.deliver(await db.select(db.kitchenPrintJobs).getSingle());
      expect(sizes, [size, size]);
      expect(outputs, hasLength(2));
      expect(outputs.last, orderedEquals(outputs.first));
      expect(latin1.decode(outputs.last), startsWith('SIZE ${size.$1} mm,${size.$2} mm\r\n'));
      sizes.clear();
      outputs.clear();
    }
  });

  test('sticker sale and table switches independently control the header', () async {
    const id = 'possale_12345678-1234-4567-89ab-123456abcdef';
    const geometry = PrinterGeometry(dpi: 203, widthDots: 240);
    const page = KitchenPage([{'description': 'Coffee', 'quantity': 1}], '1/1');
    for (final (settings, number, table, header) in [
      (<String, dynamic>{}, null, 'A01', '#56ABCDEF'),
      ({'show_table_number': true}, 'INV-0042', 'A01', 'INV-0042 · A01'),
      ({'show_table_number': true}, 'INV-0042', null, 'INV-0042'),
      ({'show_sale_reference': false, 'show_table_number': true}, 'INV-0042', 'A01', 'A01'),
      ({'show_sale_reference': false}, 'INV-0042', 'A01', null),
    ]) {
      final sticker = LabelSticker(LabelSticker(settings).toJson());
      final raster = await sticker.render(page, id, geometry, saleNumber: number, tableNumber: table);
      try {
        expect(raster.records.map((r) => r.text).where((s) => s.isNotEmpty),
          [header ?? 'Coffee', '1/1', if (header != null) 'Coffee']);
        final first = raster.records.first;
        final counter = raster.records.singleWhere((r) => r.text == '1/1');
        expect(counter.bounds.top, lessThan(first.bounds.bottom));
        expect(first.bounds.top, lessThan(counter.bounds.bottom));
        expect(counter.bounds.left, greaterThanOrEqualTo(first.bounds.right));
      } finally {
        raster.dispose();
      }
    }
  });

  test('sticker margins use physical label edges on printers with hard margins', () async {
    for (final (width, height) in [(30, 20), (50, 40)]) {
      // Exactly 10 dots/mm makes the printable rectangle easy to check.
      final geometry = PrinterGeometry(
        dpi: 254,
        widthDots: width * 10 - 30,
        maxHeightDots: height * 10 - 20,
        hardwareLeftDots: 20,
        hardwareTopDots: 10,
      );
      final paper = LabelSticker({
        'width': width, 'height': height, 'margin_left_mm': 2.5,
        'margin_top_mm': 2, 'margin_right_mm': 3, 'margin_bottom_mm': 4,
      });
      final raster = await paper.render(
        KitchenPage([{'description': 'Coffee', 'quantity': 1}], '1/2'),
        null, geometry,
      );
      try {
        expect(raster.width, geometry.widthDots);
        expect(raster.height, geometry.maxHeightDots);
        final name = raster.records.singleWhere((r) => r.text == 'Coffee');
        final count = raster.records.singleWhere((r) => r.text == '1/2');
        expect(name.bounds.left + geometry.hardwareLeftDots, closeTo(25, 0.01));
        expect(name.bounds.top + geometry.hardwareTopDots, closeTo(20, 0.01));
        expect(count.bounds.right + geometry.hardwareLeftDots, closeTo(width * 10 - 30, 0.01));
      } finally {
        raster.dispose();
      }
    }
  });

  test('37 × 23 mm sticker leaves five millimetres above the first printed pixel', () async {
    const geometry = PrinterGeometry(dpi: 203, widthDots: 296);
    final sticker = LabelSticker({'width': 37, 'height': 23});
    final raster = await sticker.render(
      KitchenPage([{'description': 'I2 Hot Latte', 'quantity': 1}], '2/2'),
      'sample01', geometry,
    );
    try {
      final band = await raster.bands(rows: 256).first;
      final firstInk = band.rgba.indexWhere((value) => value < 128);
      expect(firstInk, greaterThanOrEqualTo(0));
      final firstRow = firstInk ~/ (band.width * 4);
      expect(firstRow, greaterThanOrEqualTo(geometry.mm(5).round()));
      expect(raster.height, geometry.mm(23).round());
    } finally {
      raster.dispose();
    }
  });

  test('saved sticker margins keep every line inside the four edges', () async {
    const geometry = PrinterGeometry(dpi: 203, widthDots: 296, leftMarginDots: 3);
    final sticker = LabelSticker(LabelSticker({
      'width': 37, 'height': 23, 'margin_top_mm': 4.5, 'margin_bottom_mm': 3,
      'margin_left_mm': 1, 'margin_right_mm': 5,
    }).toJson());
    final page = KitchenPage([{'description': 'Coffee\nLarge\nLess ice', 'quantity': 1}], '1/2');
    final raster = await sticker.render(page, 'sample01', geometry);
    try {
      expect(raster.width, geometry.widthDots);
      expect(raster.height, geometry.mm(23).round());
      for (final r in raster.records) {
        expect(r.bounds.left, greaterThanOrEqualTo(3 + geometry.mm(1).round()));
        expect(r.bounds.top, greaterThanOrEqualTo(geometry.mm(4.5).round()));
        expect(r.bounds.right, lessThanOrEqualTo(raster.width - geometry.mm(5).round() + 0.001));
        expect(r.bounds.bottom, lessThanOrEqualTo(raster.height - geometry.mm(3).round()));
      }
    } finally {
      raster.dispose();
    }
  });

  test('20 × 10 mm label keeps the full order inside the printable area', () async {
    final sticker = LabelSticker({'width': 20, 'height': 10, 'font_size_pt': 24});
    final description = [
      'កាហ្វេទឹកកក - Large',
      'Add oat milk and caramel',
      'Less ice',
      '0123456789' * 12,
    ].join('\n');
    for (final dpi in [96, 203, 300]) {
      final width = (20 * dpi / 25.4).floor() - 4;
      final height = (10 * dpi / 25.4).floor() - 4;
      final label = await sticker.render(
        KitchenPage([{'description': description, 'quantity': 0.5}], '1234/1234'),
        null,
        PrinterGeometry(dpi: dpi, widthDots: width, maxHeightDots: height),
      );
      try {
        final lines = description.split('\n');
        expect(label.records.map((r) => r.text), containsAll([lines.first, lines.skip(1).join('\n'), '1234/1234', '× 0.5']));
        final name = label.records.singleWhere((r) => r.text == lines.first);
        final counter = label.records.singleWhere((r) => r.text == '1234/1234');
        expect(counter.bounds.top, lessThan(name.bounds.bottom));
        expect(name.bounds.top, lessThan(counter.bounds.bottom));
        expect(counter.bounds.left, greaterThanOrEqualTo(name.bounds.right));
        expect(label.height, height);
        for (final record in label.records) {
          expect(record.bounds.left, greaterThanOrEqualTo(0));
          expect(record.bounds.right, lessThanOrEqualTo(width + 0.001));
          expect(record.bounds.bottom, lessThanOrEqualTo(height));
        }
        expect(await label.png(), isNotEmpty);
      } finally {
        label.dispose();
      }
    }
  });

  test('short stickers reflow without shrinking the printable width', () async {
    const geometry = PrinterGeometry(dpi: 203, widthDots: 296);
    final sticker = LabelSticker({'width': 37, 'height': 23, 'font_size_pt': 16});
    final line = sticker.item(const CartLine(
      {'name': 'Coffee', 'name_km': 'កាហ្វេទឹកកក'},
      portion: {'label': 'Large'}, note: 'Less ice\nExtra milk', isFree: true,
    ));
    final image = await sticker.render(sticker.pages([line]).first, 'sample01', geometry);
    try {
      final sequence = image.records.singleWhere((r) => r.text == '1/1');
      expect(sequence.sizePt, lessThan(16));
      expect(sequence.bounds.right, closeTo(image.width - geometry.mm(2), 1));
      expect(image.height, geometry.mm(23).round());
      expect(image.records.every((r) => r.bounds.bottom <= image.height), isTrue);
    } finally {
      image.dispose();
    }
  });

  test('stickers use the saved product code visibility and font size', () async {
    const coffee = CartLine({'code': 'C01', 'name': 'Coffee'});
    final original = LabelSticker({});
    expect(original.item(coffee)['description'], 'Coffee');
    expect(original.fontSize, 10);
    final settings = LabelSticker({'code': true, 'font_size_pt': 16});
    final saved = LabelSticker(settings.toJson());
    final page = saved.pages([saved.item(coffee)]).single;
    final raster = await saved.render(page, 'sale', const PrinterGeometry(dpi: 203, widthDots: 399));
    try {
      expect(raster.records.map((r) => r.text), contains('C01 Coffee'));
      expect(raster.records.map((r) => r.sizePt), everyElement(16));
    } finally {
      raster.dispose();
    }
  });

  test('offline submission prints one fixed-size sticker per new unit once', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    final scope = PrinterMappingStore.scope('https://pos.example.test', 'store', fixture.profileId);
    final store = KitchenOrderStore(db);
    final label = LabelSticker({'language':'en','width':47,'height':23,'show_table_number':true});
    final snapshot = fixture.snapshot('morning');
    final logical = {'id':'cup','printer_type':'Label Printer','printer_name':'Cups','group_item_by':'Quantity'};
    snapshot['context']['printers'] = [logical];
    snapshot['catalog']['products'] = [{...fixture.coffee,'label_printers':[logical]}];
    await db.saveSnapshot(fixture.profileId,snapshot);
    final dir = await Directory.systemTemp.createTemp('label-map-');
    addTearDown(()=>dir.delete(recursive:true));
    final mappings = PrinterMappingStore(directory: () async => dir);
    await mappings.save(scope,'cup',[const ReceiptPrinterSettings(name:'Physical cup printer')]);
    await store.saveSticker(scope, label);
    final authority = RegisterAuthority(db, now: () => fixture.overnight);
    for (var i=0; i<2; i++) {
      await authority.execute(commandId:'label_order',operatorId:'owner',action:RegisterAction.hold,
        body:{...fixture.order(quantity:3),'table_status':'occupied','submit_order':true});
    }
    final job = await db.select(db.kitchenPrintJobs).getSingle();
    final recorder = RecordingPrinter();
    final dispatcher = KitchenDispatcher(db, mappings:mappings, printer:recorder);
    await dispatcher.deliver(job);
    await dispatcher.deliver(await db.select(db.kitchenPrintJobs).getSingle());
    expect(recorder.jobs.length,3);
    for (final (index, page) in recorder.jobs.indexed) {
      expect(page.records.map((r)=>r.text),containsAll(['Coffee','${index+1}/3']));
      expect(page.records.first.text, endsWith(' · A1'));
    }
    final sample = label.item(const CartLine({'name':'Coffee'},portion:{'label':'Large'},
      modifiers:[{'label':'Milk','prefix':'Add'}],note:'Less ice'));
    final pages = label.pages([sample,{...sample,'quantity':2}]).toList();
    expect(pages.map((p)=>p.sequence), ['1/1','1/2','2/2']);
    final raster = await label.render(pages.first, 'sale', const PrinterGeometry(dpi:203,widthDots:399));
    try {
      expect(raster.height,(23*203/25.4).round());
      const free = CartLine({'name':'Coffee'},isFree:true);
      expect(label.item(free)['description'],contains('FREE'));
      expect(LabelSticker({...label.toJson(),'free':false}).item(free)['description'],isNot(contains('FREE')));
      expect(raster.records.map((r)=>r.text).join(' '), contains('Less ice'));
      expect(await raster.png(),isNotEmpty);
    } finally { raster.dispose(); }
  });

  test('saved kitchen date formats render in the business timezone', () async {
    expect(KitchenOrderTemplate.fromJson({}).dateFormat,
        KitchenOrderTemplate.defaultDateFormat);
    for (final format in KitchenOrderTemplate.dateFormats.entries) {
      final template = KitchenOrderTemplate.fromJson(
        KitchenOrderTemplate(dateFormat: format.key).toJson(),
      );
      final image = await ReceiptRenderer().render(
        data: template.sample(
          submittedAt: DateTime.utc(2026, 11, 27, 11, 9),
          profile: 'Bakery',
          cashier: 'Dara',
          timezone: 'Asia/Phnom_Penh',
        ),
        layout: template.layout,
        printer: const PrinterGeometry(dpi: 203, widthDots: 576),
      );
      try {
        expect(image.records.map((r) => r.text), contains('${format.value} · Dara'));
      } finally {
        image.dispose();
      }
    }
  });

  test('KOT reprint header is localized and hidden on regular tickets', () async {
    final batch = {
      'bill_id': 'possale_12345678-1234-4567-89ab-123456abcdef',
      'reprint': true,
      'timezone': 'Asia/Phnom_Penh',
      'date': DateTime.utc(2026, 11, 27, 11, 9).toIso8601String(),
      'profile': 'Bakery',
      'submitter': 'Cashier',
      'table': 'A01',
    };
    const page = KitchenPage([
      {'description': 'Coffee', 'quantity': 1},
    ]);
    for (final (language, heading) in [
      ('km', '***បោះពុម្ភម្តងទៀត***'),
      ('en', '***RE PRINT***'),
    ]) {
      final template = KitchenOrderTemplate(language: language);
      final raster = await ReceiptRenderer().render(
        data: template.ticket(batch, page, 'Kitchen'),
        layout: template.layout,
        printer: const PrinterGeometry(dpi: 203, widthDots: 576),
      );
      try {
        expect(raster.records.first.text, heading);
        expect(raster.records.first.bold, isTrue);
      } finally {
        raster.dispose();
      }
    }

    final template = KitchenOrderTemplate();
    final regularBatch = {...batch}..remove('reprint');
    final raster = await ReceiptRenderer().render(
      data: template.ticket(regularBatch, page, 'Kitchen'),
      layout: template.layout,
      printer: const PrinterGeometry(dpi: 203, widthDots: 576),
    );
    try {
      expect(raster.records.first.text, template.title);
    } finally {
      raster.dispose();
    }
  });

  test('saved void label and strikethrough apply only to deleted items', () async {
    final original = KitchenOrderTemplate.fromJson({});
    expect(original.voidLabel, 'VOID');
    expect(original.strikeDeletedItems, isFalse);
    const product = {'name': 'Tea'};
    for (final deleted in [false, true]) {
      final images = <List<int>>[];
      for (final strike in [false, true]) {
        final template = KitchenOrderTemplate.fromJson(KitchenOrderTemplate(
          voidLabel: 'Cancelled',
          strikeDeletedItems: strike,
        ).toJson());
        final row = template.item(CartLine(product, order: {
          'status': deleted ? 'void' : 'submitted',
        }));
        final ticket = template.ticket({'bill_id': 'sample'}, KitchenPage([row]), 'Kitchen');
        final image = await ReceiptRenderer().render(
          data: ticket,
          layout: template.layout,
          printer: const PrinterGeometry(dpi: 203, widthDots: 576),
        );
        try {
          expect(image.records.map((r) => r.text), contains(deleted ? 'Cancelled Tea' : 'Tea'));
          images.add(await image.png());
        } finally {
          image.dispose();
        }
      }
      expect(images.last, deleted ? isNot(orderedEquals(images.first)) : orderedEquals(images.first));
    }
  });

  test(
    'sample ticket renders the current template and product language',
    () async {
      expect(KitchenOrderTemplate.fromJson({}).showTitle, isTrue);
      for (final english in [true, false]) {
        final settings = KitchenOrderTemplate.fromJson(
          KitchenOrderTemplate(
            title: 'Captain Order',
            showTitle: english,
            language: english ? 'en' : 'km',
            actualPrinter: english,
            fields: {
              KitchenField.printer,
              if (english) ...{
                KitchenField.note,
                KitchenField.date,
                KitchenField.submitter,
              },
            },
          ).toJson(),
        );
        expect(settings.title, 'Captain Order');
        final image = await ReceiptRenderer().render(
          data: settings.sample(
            submittedAt: DateTime.utc(2026, 11, 27),
            profile: 'Bakery',
            cashier: 'Cashier',
            stationName: 'Hidden station',
            timezone: 'UTC',
          ),
          layout: settings.layout,
          printer: const PrinterGeometry(dpi: 203, widthDots: 576),
        );
        try {
          final text = image.records.map((r) => r.text).join('\n');
          expect(
            image.records.first.text,
            english ? 'Captain Order' : '#56ABCDEF',
          );
          expect(text.contains('Captain Order'), english);
          expect(text, contains('#56ABCDEF'));
          expect(text, contains(english ? 'Iced coffee' : 'កាហ្វេទឹកកក'));
          expect(text, contains(english ? 'Grill station' : 'Kitchen Printer'));
          expect(text.contains('Less ice'), english);
          expect(text, isNot(contains('Hidden station')));
          if (english) {
            expect(image.records.last.text, '27/11/2026 00:00 · Cashier');
          } else {
            expect(text, isNot(contains('Cashier')));
          }
          expect(await image.png(), isNotEmpty);
        } finally {
          image.dispose();
        }
      }
    },
  );

  test(
    'worker resumes after printer failure without repeating accepted tickets',
    () async {
      final dir = await Directory.systemTemp.createTemp('kot-retry-');
      addTearDown(() => dir.delete(recursive: true));
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final mappings = PrinterMappingStore(directory: () async => dir);
      await mappings.save('scope', 'bar', [
        const ReceiptPrinterSettings(name: 'Test'),
      ]);
      final store = KitchenOrderStore(db);
      final recorder = _PaperOutPrinter();
      final worker = KitchenDispatcher(
        db,
        mappings: mappings,
        printer: recorder,
      );
      addTearDown(worker.close);
      await db
          .into(db.kitchenPrintJobs)
          .insert(
            KitchenPrintJobsCompanion.insert(
              scope: 'scope',
              printerId: 'bar',
              payload: jsonEncode({
                'settings': KitchenOrderTemplate().toJson(),
                'bill_id': 'sale',
                'date': '2026-11-27T08:42:00Z',
                'grouping': 'Quantity',
                'printer_name': 'Bar',
                'items': [
                  {'description': 'Tea', 'quantity': 3},
                ],
              }),
            ),
          );
      await worker.start((_) {});
      final failed =
          (await store
                  .failedJobs('scope')
                  .firstWhere((rows) => rows.isNotEmpty)
                  .timeout(const Duration(seconds: 10)))
              .single;
      expect(failed.printed, 1);
      recorder.outOfPaper = false;
      await store.retry('scope', failed.id);
      await db
          .select(db.kitchenPrintJobs)
          .watch()
          .firstWhere((rows) => rows.isEmpty)
          .timeout(const Duration(seconds: 10));
      expect(recorder.jobs, hasLength(3));
      for (final (i, job) in recorder.jobs.indexed) {
        expect(job.records.map((r) => r.text), contains('${i + 1} / 3'));
      }
    },
  );

  test(
    'offline submit routes deltas once, renders and cuts each assigned device',
    () async {
      final dir = await Directory.systemTemp.createTemp('kot-test-');
      addTearDown(() => dir.delete(recursive: true));
      final db = RegisterDatabase(
        NativeDatabase(File('${dir.path}/register.db')),
      );
      addTearDown(db.close);
      await fixture.prepare(db);
      await db.saveStationName(' Front counter ');
      final snapshot = fixture.snapshot('morning');
      final kitchen = {
        'id': 'k',
        'printer_name': 'Kitchen',
        'printer_type': 'KOT Printer',
        'group_item_by': 'Order',
      };
      final bar = {
        ...kitchen,
        'id': 'b',
        'printer_name': 'Bar',
        'group_item_by': 'Quantity',
      };
      final product = {
        ...fixture.coffee,
        'name_km': 'កាហ្វេ',
        'allow_send_to_kitchen': true,
        'printers': [kitchen, bar],
      };
      snapshot['catalog']['products'] = [
        product,
        {
          ...fixture.coffee,
          'id': 'skip',
          'allow_send_to_kitchen': false,
          'printers': [kitchen],
        },
      ];
      snapshot['context']['profile']['name'] = 'Bakery';
      snapshot['context']['printers'] = [kitchen, bar];
      await db.saveSnapshot(fixture.profileId, snapshot);
      final scope = PrinterMappingStore.scope(
        'https://pos.example.test',
        'store',
        fixture.profileId,
      );
      final mappings = PrinterMappingStore(directory: () async => dir);
      await mappings.save(scope, 'k', [
        const ReceiptPrinterSettings(name: 'k1', alias: 'Grill'),
        const ReceiptPrinterSettings(name: 'k2', alias: 'Pass'),
      ]);
      await mappings.save(scope, 'b', [
        const ReceiptPrinterSettings(name: 'b1', alias: 'Drinks'),
      ]);
      await KitchenOrderStore(db).save(
        scope,
        KitchenOrderTemplate(
          title: 'Captain Order',
          showTitle: false,
          actualPrinter: true,
        ),
      );
      final authority = RegisterAuthority(db, now: () => fixture.overnight);
      Future<Json> send(String command, Json body) => authority.execute(
        commandId: command,
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: body,
      );
      final first = {
        ...fixture.order(quantity: 5),
        'table_status': 'occupied',
        'submit_order': true,
      };
      await send('kitchen_first', first);
      await db.saveStationName('Counter two');
      await send('kitchen_first', first);
      final jobs = await db.select(db.kitchenPrintJobs).get();
      expect(jobs, hasLength(2));
      final queuedSettings = jsonObject(
        jsonObjectFromString(jobs.first.payload)['settings'],
      );
      expect(queuedSettings['title'], 'Captain Order');
      expect(queuedSettings['show_title'], isFalse);
      final recorder = RecordingPrinter();
      final dispatcher = KitchenDispatcher(
        db,
        mappings: mappings,
        printer: recorder,
      );
      for (final job in jobs) {
        await dispatcher.deliver(job);
      }
      final targets = await db.select(db.kitchenPrintJobs).get();
      expect(targets, hasLength(3));
      for (final target in targets) {
        await dispatcher.deliver(target);
      }
      expect(recorder.jobs, hasLength(7));
      final last = recorder.jobs.last.records.map((r) => r.text).toList();
      expect(last.last, 'Front counter');
      expect(last, isNot(contains('Captain Order')));
      expect(
        last,
        containsAll([
          'Drinks',
          'Bakery',
          'កាហ្វេ',
          '1',
          '5 / 5',
        ]),
      );
      expect(last.any((s) => s.contains('owner')), isTrue);
      final held = (await db.heldBill(fixture.profileId, 'kitchen_first'))!;
      final original = CartLine.billLines(jsonObjectFromString(held.payload))
          .single;
      final added = CartLine(product, order: {'status': 'new'});
      final skip = CartLine(
        {...product, 'id': 'skip'},
        order: {'status': 'new'},
      );
      final next = {
        ...fixture.order(billId: held.id, revision: held.revision),
        'cart_line_edits_version': 1,
        'table_status': 'occupied',
        'submit_order': true,
        'quote': [added.quote(fixture.config), skip.quote(fixture.config)],
        'total_minor': 220,
        'voided_lines': [
          {
            'line_key': original.order['line_key'],
            'source_line_key': original.order['line_key'],
            'quantity': 5,
            'product_id': 'coffee',
            'void_reason': 'Cancelled',
          },
        ],
      };
      await db
          .into(db.storeDevices)
          .insert(
            StoreDevicesCompanion.insert(
              id: 'tablet',
              name: 'Tablet',
              credentialHash: 'device',
              pairedAt: fixture.overnight,
            ),
          );
      await db
          .into(db.storeStaffGrants)
          .insert(
            StoreStaffGrantsCompanion.insert(
              deviceId: 'tablet',
              operatorId: 'owner',
              displayName: 'Owner',
              role: 'owner',
              credentialHash: 'staff',
            ),
          );
      await authority.executePaired(
        commandId: 'kitchen_next',
        credentialHash: 'staff',
        action: RegisterAction.hold,
        body: {...next, 'station_name': 'Patio tablet'},
      );
      final updates = await db.select(db.kitchenPrintJobs).get();
      expect(updates, hasLength(2));
      expect(
        updates.every(
          (job) =>
              jsonObjectFromString(job.payload)['station_name'] ==
              'Patio tablet',
        ),
        isTrue,
      );
      final items = jsonRows(
        jsonObjectFromString(updates.first.payload)['items'],
      );
      expect(items.map((i) => i['quantity']), [1, 5]);
      expect(items.last['description'], contains('VOID'));
      expect(items.last['description'], contains('Cancelled'));
      final updated = (await db.heldBill(fixture.profileId, 'kitchen_first'))!;
      await send('kitchen_unchanged', {
        ...next,
        'bill_revision': updated.revision,
        'quote': CartLine.billLines(jsonObjectFromString(updated.payload))
            .map((l) => l.quote(fixture.config))
            .toList(),
        'voided_lines': [],
      });
      expect(await db.select(db.kitchenPrintJobs).get(), hasLength(2));
    },
  );

  test('modifier prefixes use the option word then the section heading', () {
    const line = CartLine({
      'name': 'Eggs',
      'modifier_groups': [
        {'id': 'add', 'label_en': 'Add', 'label_km': 'ថែម'},
      ],
    }, modifiers: [
      {'group_id': 'add', 'prefix': 'Extra', 'label_en': 'Cheese'},
      {'group_id': 'add', 'prefix': '', 'label_en': 'Egg', 'label_km': 'ស៊ុត'},
      {'label_en': 'Toast'},
    ]);
    expect(KitchenOrderTemplate(language: 'en').item(line)['description'],
        'Eggs\nExtra Cheese\nAdd Egg\nToast');
    expect(KitchenOrderTemplate(language: 'km').item(line)['description'],
        contains('ថែម ស៊ុត'));
  });
  test('description options, line and fractional quantity grouping', () {
    final line = CartLine(
      {'name': 'Bread', 'name_en': 'Roll', 'name_km': 'នំ', 'code': 'B1'},
      portion: {'label': 'Large'},
      modifiers: [
        {'label': 'Cheese', 'prefix': 'Extra'},
      ],
      isFree: true,
      note: 'Toast',
      quantity: 2.5,
    );
    final full = KitchenOrderTemplate(language: 'en').item(line);
    expect(full['description'], 'B1 Roll - Large – FREE\nExtra Cheese\nToast');
    for (final label in [' Normal ', 'uNiT', '']) {
      expect(KitchenOrderTemplate().item(
        CartLine({'name': 'Bread'}, portion: {'label': label}),
      )['description'], 'Bread');
    }
    expect(KitchenOrderTemplate(fields: {}).item(line)['description'], 'នំ');
    expect(kitchenPages('Line Item', [full, full]).length, 2);
    expect(
      kitchenPages('Quantity', [
        full,
      ]).map((page) => page.items.single['quantity']),
      [1, 1, 0.5],
    );
  });
}
