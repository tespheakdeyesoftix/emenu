import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:emenu_pos/features/printing/receipt_data.dart';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/printing/printer_mapping_store.dart';
import 'package:emenu_pos/features/printing/receipt_printing.dart';
import 'package:emenu_pos/features/printing/receipt_print_service.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/printing/receipt_template.dart';
import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:emenu_pos/features/settings/printer_discovery.dart';
import 'package:emenu_pos/features/settings/widgets/discover_printer_dialog_widget.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/settings/setting_controller.dart';
import 'package:emenu_pos/features/settings/setting_services.dart';
import 'package:emenu_pos/features/settings/setting_screen.dart';
import 'package:emenu_pos/features/settings/widgets/printer_setting.dart';
import 'package:emenu_pos/features/settings/widgets/pos_receipt_setting.dart';
import 'package:emenu_pos/ui/register_app.dart';

import 'support/receipt_fixture.dart';

const cashier = ReceiptPrinterSettings(name: 'Cashier USB');
const settingsOwner = RegisterOperator(id: 'owner', email: 'owner@example.test',
    displayName: 'Owner', role: 'owner', failedPins: 0, accessRevoked: false);
const office = ReceiptPrinterSettings(
  name: 'Office LAN',
  transport: 'network',
  host: '192.168.1.50',
);
const kitchen = ReceiptPrinterSettings(name: 'Kitchen');
const directory = <Json>[
  {'id': 'receipt', 'printer_type': 'Receipt Printer'},
  {'id': 'duplicate', 'printer_type': 'Receipt Printer'},
  {'id': 'kot', 'printer_type': 'KOT Printer'},
];

class TestPrinter implements ReceiptPrinter {
  final jobs = <(String, int)>[];
  String? fail;
  @override
  Future<List<String>> printers() async => [cashier.name];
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
    jobs.add((settings.name, copies));
    if (settings.name == fail) throw const SocketException('Offline');
  }
}

class RecordingReceiptService extends ReceiptPrintService {
  RecordingReceiptService() : super(printer: TestPrinter());
  final jobs = <(String, int)>[];

  @override
  Future<bool> print({required ReceiptData data, required ReceiptTemplate template,
    required ReceiptPrintEvent event, required ReceiptPrinterSettings settings,
    ui.Image? logo, ui.Image? bankQr, String? outputPath, bool automatic = true}) async {
    jobs.add((settings.name, template.copies(event)));
    return true;
  }
}

class FakeDiscovery extends PrinterDiscovery {
  @override
  Future<({List<DiscoveredPrinter> endpoints, List<String> nearby})> bluetooth() async => (
    endpoints: [const DiscoveredPrinter(ReceiptPrinterSettings(name: 'COM8', transport: 'serial'), 'Bluetooth serial port')],
    nearby: ['Pocket printer'],
  );
  @override
  Future<List<DiscoveredPrinter>> installed() async => [
    const DiscoveredPrinter(cashier, 'USB'),
    const DiscoveredPrinter(office, 'LAN'),
  ];
  @override
  Future<List<String>> localRanges() async => ['192.168.1'];
  @override
  Future<bool> probe(String host, int port) async =>
      host.endsWith('.50') && port == 9100;
}

class MemoryMappings extends PrinterMappingStore {
  final saved = <String, List<ReceiptPrinterSettings>>{
    'receipt': [cashier, office],
  };
  @override
  Future<Map<String, List<ReceiptPrinterSettings>>> read(String scope) async =>
      Map.of(saved);
  @override
  Future<void> save(
    String scope,
    String printerId,
    List<ReceiptPrinterSettings> devices,
  ) async {
    saved[printerId] = List.of(devices);
  }
}

class TestSettings extends SettingService {
  TestSettings(super.register, {super.mappings});
  @override
  String get scope => 'bakery';
  @override
  Future<void> refresh() async {}
}

class TestReceiptSettings extends TestSettings {
  TestReceiptSettings(super.register);
  PosReceiptSettings? saved;
  List<PosReceiptSettings> clones = [];
  @override
  Future<void> saveReceiptVariants(String scope, PosReceiptSettings primary, List<PosReceiptSettings> variants, {int? expectedVersion, Json? baseline,bool preferDraft=false}) async {
    saved = primary;
    clones = variants;
  }
  ReceiptPrintEvent? sampleEvent;
  String? sampleLogo;
  bool? sampleBusinessName;
  static const logo = '/media/test-logo';
  @override
  Future<String?> pickReceiptLogo(List<String> draft) async => logo;
  @override
  Future<String?> pickBankQr(List<String> draft) async => logo;
  @override
  Future<void> saveReceipt(String expectedScope, PosReceiptSettings settings) async {
    expect(expectedScope, 'bakery');
    saved = settings;
  }
  @override
  Future<void> printSample(String expectedScope, PosReceiptSettings settings, ReceiptPrintEvent event) async {
    sampleEvent = event;
    sampleLogo = settings.logoUrl;
    sampleBusinessName = settings.showBusinessName;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  tearDown(Get.reset);

  testWidgets('station card edits the local device name', (tester) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => db.saveStationName('Counter'));
    final register = RegisterController(db)..operator.value = settingsOwner;
    Get.put(SettingController(TestSettings(register)));
    await tester.pumpWidget(GetMaterialApp(
      locale: const Locale('en'), translations: PosTranslations(),
      home: const Scaffold(body: SettingScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Counter'), findsOneWidget);
    await tester.ensureVisible(find.text('Change device name'));
    await tester.tap(find.text('Change device name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Patio');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Patio'), findsOneWidget);
    expect(await db.stationName(), 'Patio');
  });
  test('receipt cache updates only the selected profile and retains other settings', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    for (final id in ['bakery', 'food-cart']) {
      await db.saveSnapshot(id, {
        'context': {'profile': {'id': id, 'config': {'table_mode': 'optional'}}},
        'tables': [], 'catalog': {'products': []},
      });
    }
    final settings = const PosReceiptSettings(paperMm: 58).toJson();
    await db.cacheReceiptSettings('bakery', settings);
    Future<Json> config(String id) async => jsonObject(
      jsonObjectFromString((await db.profileSnapshot(id))!.payload)['context']['profile']['config'],
    );
    expect(await config('bakery'), {'table_mode': 'optional', 'pos_receipt': settings});
    expect(await config('food-cart'), {'table_mode': 'optional'});
  });
  testWidgets('register opens the receipt editor, tests the draft, and saves the selected width', (tester) async {
    await tester.runAsync(ReceiptFonts.load);
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final register = RegisterController(db);
    register.operator.value = settingsOwner;
    register.snapshot.value = {'context': {
      'profile': {'id': 'bakery', 'name': 'Bakery', 'config': {}},
      'business': {'name': 'Bakery', 'currency': 'USD'},
    }};
    final service = TestReceiptSettings(register);
    Get.put(SettingController(service));
    await tester.pumpWidget(GetMaterialApp(locale: const Locale('en'), translations: PosTranslations(), home: const Scaffold(body: SettingScreen())));
    await tester.tap(find.text('POS receipt settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Classic thermal receipt'), findsOneWidget);
    final businessNameSwitch = find.widgetWithText(
      SwitchListTile,
      'Show business name',
    );
    expect(tester.widget<SwitchListTile>(businessNameSwitch).value, isTrue);
    await tester.tap(find.text('58 mm'));
    await tester.pump();
    for (final action in ['Upload logo', 'Remove uploaded logo', 'Upload logo']) {
      final button = find.text(action);
      await Scrollable.ensureVisible(tester.element(button), alignment: .5);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
    }
    expect(find.text('Replace logo'), findsOneWidget);
    final left = find.text('Left of names');
    await Scrollable.ensureVisible(tester.element(left), alignment: .5);
    await tester.pump();
    await tester.tap(left);
    await tester.pump();
    for (final (label, value) in [('Max logo width', '2 mm'), ('Max logo height', '3 mm')]) {
      final control = find.ancestor(of: find.text(label), matching: find.byType(InputDecorator));
      await Scrollable.ensureVisible(tester.element(control), alignment: .5);
      await tester.pump();
      await tester.tap(control);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final option = find.text(value).last;
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }
    final titles = find.text('Receipt titles');
    await Scrollable.ensureVisible(tester.element(titles), alignment: .5);
    await tester.tap(titles);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    for (final (label, value) in [('Requested bill title', 'Draft copy'), ('Paid receipt title', 'Customer receipt')]) {
      final field = find.widgetWithText(TextField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }
    final section = find.text('Product list');
    await Scrollable.ensureVisible(tester.element(section), alignment: .5);
    await tester.pump();
    await tester.tap(section);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    for (final label in ['Background', 'Top border', 'Bottom border', 'No.', 'Note']) {
      final chip = find.widgetWithText(FilterChip, label);
      await Scrollable.ensureVisible(tester.element(chip), alignment: .5);
      await tester.pump();
      await tester.tap(chip);
      await tester.pump();
      expect(tester.widget<FilterChip>(chip).selected, label == 'Background');
      final element = tester.element(chip);
      final colors = Theme.of(element).colorScheme;
      final states = label == 'Background' ? {WidgetState.selected} : <WidgetState>{};
      expect(ChipTheme.of(element).color!.resolve(states),
          states.isEmpty ? colors.surface : colors.primary);
      final chipLabel = tester.element(find.descendant(of: chip, matching: find.text(label)));
      expect(DefaultTextStyle.of(chipLabel).style.color,
          states.isEmpty ? colors.onSurface : colors.onPrimary);
    }
    final itemDivider = find.text('Show line between items');
    await Scrollable.ensureVisible(tester.element(itemDivider), alignment: .5);
    await tester.pump();
    await tester.tap(itemDivider);
    await tester.pump();
    for (final (label, value) in [('Header font', 'Kh Muol'), ('Item font', 'Battambang'),
      ('Header size', '11 pt'), ('Item size', '9 pt')]) {
      final control = find.ancestor(of: find.text(label), matching: find.byType(InputDecorator));
      await Scrollable.ensureVisible(tester.element(control), alignment: .5);
      await tester.pump();
      await tester.tap(control);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final option = find.text(value).last;
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }
    final slider = find.byKey(const ValueKey('receipt_width_description'));
    await Scrollable.ensureVisible(tester.element(slider), alignment: .5);
    await tester.pump();
    await tester.tapAt(tester.getTopLeft(slider) + Offset(tester.getSize(slider).width * .8, tester.getSize(slider).height / 2));
    await tester.pump(const Duration(milliseconds: 250));
    final headings = find.text('Column titles');
    await Scrollable.ensureVisible(tester.element(headings), alignment: .5);
    await tester.pump();
    await tester.tap(headings);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final heading = find.byKey(const ValueKey('receipt_title_description'));
    await tester.ensureVisible(heading);
    await tester.enterText(heading, 'Menu item');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final summary = find.text('Bill summary');
    await Scrollable.ensureVisible(tester.element(summary), alignment: .5);
    await tester.pump();
    await tester.tap(summary);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final summaryLabels = find.text('Summary labels');
    await tester.ensureVisible(summaryLabels);
    await tester.tap(summaryLabels);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final totalLabel = find.widgetWithText(TextField, 'Total payable');
    for (final (label, custom) in [('Item discount', 'Menu savings'), ('Bill discount', 'Order savings')]) {
      final field = find.widgetWithText(TextField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, custom);
    }
    await tester.ensureVisible(totalLabel);
    await tester.enterText(totalLabel, 'Grand total');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.ensureVisible(summaryLabels);
    await tester.tap(summaryLabels);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final secondaryLabel = find.widgetWithText(TextField, 'Second-currency grand total label');
    await tester.ensureVisible(secondaryLabel);
    await tester.enterText(secondaryLabel, 'សរុបជារៀល');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 350));
    for (final action in ['Show grand total in second currency',
      'Show exchange rate on the last summary row',
      'Show bill note below summary', 'Upload bank QR code', 'Remove QR code', 'Upload bank QR code']) {
      final button = find.text(action);
      await Scrollable.ensureVisible(tester.element(button), alignment: .5);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
    }
    for (final (label, value) in [
      ('Business name in Khmer','ហាងនំប៉័ង'), ('Business name in English','Bread House'),
      ('Address','12 Main Street'), ('Phone number','012 345 678'), ('VAT identification number','K001-123'),
    ]) {
      final field = find.widgetWithText(TextField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 350));
    await Scrollable.ensureVisible(
      tester.element(businessNameSwitch),
      alignment: .5,
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(businessNameSwitch);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(businessNameSwitch).value, isFalse);
    await tester.tap(find.text('Paid receipt'));
    await tester.pump();
    await tester.tap(find.text('Print sample'));
    await tester.pump();
    expect(service.sampleEvent, ReceiptPrintEvent.closeSale);
    expect(service.sampleBusinessName, isFalse);
    expect(service.saved, isNull);
    final duplicate = find.byTooltip('Duplicate receipt template');
    await Scrollable.ensureVisible(tester.element(duplicate));
    await tester.pump();
    await tester.tap(duplicate);
    await tester.pump();
    await tester.pump(const Duration(milliseconds:350));
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Receipt EN');
    await tester.pump();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:350));
    await Scrollable.ensureVisible(tester.element(section), alignment: .5);
    await tester.tap(section);
    await tester.pump();
    await tester.pump(const Duration(milliseconds:350));
    await Scrollable.ensureVisible(tester.element(find.text('Sale product name')), alignment: .5);
    await tester.tap(find.text('Sale product name'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:350));
    await tester.tap(find.text('English').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds:350));
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(service.clones.single.templateName, 'Receipt EN');
    expect(service.clones.single.productLanguage, 'en');
    expect(service.clones.single.footer, service.saved!.footer);
    expect(service.clones.single.logoUrl, service.saved!.logoUrl);
    expect(service.clones.single.showBusinessName, isFalse);
    expect(service.saved!.productLanguage, 'default');
    expect(service.saved?.paperMm, 58);
    expect(service.saved?.logoUrl, TestReceiptSettings.logo);
    expect(service.saved?.nameKm, 'ហាងនំប៉័ង');
    expect(service.saved?.nameEn, 'Bread House');
    expect(service.saved?.showBusinessName, isFalse);
    expect(service.saved?.logoPosition, 'left');
    expect(service.saved?.showBillNote, isTrue);
    expect(service.saved?.showSecondaryTotal, isTrue);
    expect(service.saved?.summaryLabel(ReceiptSummaryLabel.total), 'Grand total');
    expect(service.saved?.summaryLabel(ReceiptSummaryLabel.discount), 'Menu savings');
    expect(service.saved?.summaryLabel(ReceiptSummaryLabel.billDiscount), 'Order savings');
    expect(service.saved?.summaryLabel(ReceiptSummaryLabel.secondaryTotal), 'សរុបជារៀល');
    expect(service.saved?.showExchangeRate, isTrue);
    expect(service.saved?.bankQrUrl, TestReceiptSettings.logo);
    expect(service.saved?.items.titles[ReceiptItemColumn.description], 'Menu item');
    expect(service.saved?.draftTitle, 'Draft copy');
    expect(service.saved?.paidTitle, 'Customer receipt');
    expect(service.saved?.logoWidthMm, 2);
    expect(service.saved?.logoHeightMm, 3);
    expect(service.saved?.address, '12 Main Street');
    expect(service.saved?.phone, '012 345 678');
    expect(service.saved?.vatin, 'K001-123');
    expect(service.saved?.items.hiddenColumns, {ReceiptItemColumn.number});
    expect(service.saved?.items.hiddenDetails, {ReceiptItemDetail.note});
    expect(service.saved?.items.headerBackground, isTrue);
    expect(service.saved?.items.headerBorderTop, isFalse);
    expect(service.saved?.items.headerBorderBottom, isFalse);
    expect(service.saved?.items.itemDivider, isTrue);
    expect(service.saved?.items.headerFont, ReceiptTableFont.khMuol);
    expect(service.saved?.items.itemFont, ReceiptTableFont.battambang);
    expect(service.saved?.items.headerSizePt, 11);
    expect(service.saved?.items.itemSizePt, 9);
    expect(service.saved!.items.width(ReceiptItemColumn.description), greaterThan(35));
    expect(tester.takeException(), isNull);
  });
  testWidgets('cashier receipt preview can sample a draft logo without saving', (tester) async {
    await tester.runAsync(ReceiptFonts.load);
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final register = RegisterController(db);
    register.operator.value = const RegisterOperator(id:'cashier', email:'cashier@example.test',
      displayName:'Cashier', role:'editor', failedPins:0, accessRevoked:false);
    register.snapshot.value = {'context': {
      'profile': {'id':'bakery','name':'Bakery','config':{}},
      'business': {'name':'Bakery','currency':'USD'},
    }};
    final service = TestReceiptSettings(register);
    final controller = Get.put(SettingController(service));
    await tester.pumpWidget(GetMaterialApp(locale:const Locale('en'), translations:PosTranslations(),
      home:Scaffold(body:PosReceiptSetting(controller: controller))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds:350));
    Future<void> tapLogoAction(String label) async {
      final button = find.text(label);
      await Scrollable.ensureVisible(tester.element(button), alignment:.5);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
    }
    await tapLogoAction('Upload logo');
    await tapLogoAction('Replace logo');
    await tester.tap(find.text('Print sample'));
    await tester.pump();
    expect(service.sampleLogo, TestReceiptSettings.logo);
    await tapLogoAction('Remove uploaded logo');
    expect(find.text('Upload logo'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Save')).onPressed, isNull);
    expect(service.saved, isNull);
  });

  Future<PrinterMappingStore> store() async {
    final temp = await Directory.systemTemp.createTemp('pos-printer-test-');
    addTearDown(() => temp.delete(recursive: true));
    return PrinterMappingStore(directory: () async => temp);
  }

  test('mappings persist, isolate profiles and serialize writes without losing devices', () async {
    final mappings = await store();
    await Future.wait([
      mappings.save('bakery', 'receipt', [cashier, office, cashier]),
      mappings.save('bakery', 'kot', [kitchen]),
      mappings.save('food-cart', 'receipt', [kitchen]),
    ]);
    final reopened = PrinterMappingStore(directory: mappings.directory);
    expect((await reopened.read('bakery'))['receipt'], hasLength(2));
    expect(
      (await reopened.receiptTargets(
        'bakery',
        directory,
      )).map((row) => row.name),
      [cashier.name, office.name],
    );
    expect(
      (await reopened.receiptTargets('food-cart', directory)).single.name,
      kitchen.name,
    );
    await reopened.save('bakery', 'receipt', [office]);
    expect(
      (await reopened.receiptTargets('bakery', directory)).single.name,
      office.name,
    );
    expect((await reopened.read('bakery'))['kot']!.single.name, kitchen.name);
    expect(await reopened.receiptTargets('bakery', []), isEmpty);
  });

  for (final failed in [false, true]) {
    test(
      'receipt fan-out, copies, duplicate protection and partial failure ($failed)',
      () async {
        final mappings = await store();
        await mappings.save('bakery', 'receipt', [cashier, office]);
        await mappings.save('bakery', 'duplicate', [cashier]);
        await mappings.save('bakery', 'kot', [kitchen]);
        final printer = TestPrinter()..fail = failed ? cashier.name : null;
        final printing = ReceiptPrinting(
          service: ReceiptPrintService(printer: printer),
          mappings: mappings,
        );
        final config = <String, dynamic>{
          '_printer_scope': 'bakery',
          '_printer_directory': directory,
          'pos_receipt': {
            'template_id': 'pos_receipt',
            'close_sale_copies': 2,
          },
        };
        var auditCopies = 0;
        Future<void> send() => printing.printBatch(
          [receiptData()],
          config,
          ReceiptPrintEvent.requestBill,
          onPrinted: (_, copies) async => auditCopies += copies,
        );
        if (failed) {
          await expectLater(send(), throwsA(isA<FormatException>().having(
            (error) => error.message, 'printer and reason', contains('Cashier USB (Offline)'),
          )));
        } else {
          await send();
        }
        expect(printer.jobs, [(cashier.name, 1), (office.name, 1)]);
        expect(auditCopies, failed ? 1 : 2);
        await send();
        expect(
          printer.jobs,
          hasLength(2),
        ); // No automatic reprint after a partial spool failure.
        printer.fail = null;
        await printing.printBatch(
          [receiptData()],
          config,
          ReceiptPrintEvent.requestBill,
          automatic: false,
        );
        expect(printer.jobs, hasLength(4));
        await printing.printBatch(
          [receiptData(status: 'paid')],
          config,
          ReceiptPrintEvent.closeSale,
        );
        expect(printer.jobs.skip(4), [(cashier.name, 2), (office.name, 2)]);
      },
    );
  }

  testWidgets('request bill can cancel printing or send the selected template to both printers', (tester) async {
    final printer = RecordingReceiptService();
    final printing = ReceiptPrinting(service: printer, mappings: MemoryMappings());
    final config = {
      '_printer_scope': 'bakery', '_printer_directory': directory,
      'pos_receipt': {...const PosReceiptSettings(templateName: 'Receipt KH').toJson(),
        'variants': [const PosReceiptSettings(templateName: 'Receipt EN', requestCopies: 2).toJson()]},
    };
    await tester.pumpWidget(GetMaterialApp(locale: const Locale('en'), translations: PosTranslations(),
      home: const Scaffold(body: SizedBox())));
    await tester.pumpAndSettle();
    Future<void> send() => printing.printBatch([receiptData()], config, ReceiptPrintEvent.requestBill);
    final cancelled = send();
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await cancelled;
    expect(printer.jobs, isEmpty);
    final sent = send();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Card, 'Receipt KH'), findsOneWidget);
    await tester.tap(find.widgetWithText(Card, 'Receipt EN'));
    await tester.pumpAndSettle();
    await sent;
    expect(printer.jobs, [(cashier.name, 2), (office.name, 2)]);
  });

  test('unassigned receipts fail clearly and never fall back to a different profile', () async {
    final mappings = await store();
    await mappings.save('other', 'receipt', [cashier]);
    final printer = TestPrinter();
    final printing = ReceiptPrinting(
      service: ReceiptPrintService(printer: printer),
      mappings: mappings,
    );
    await expectLater(
      printing.printBatch(
        [receiptData()],
        {
          '_printer_scope': 'bakery',
          '_printer_directory': directory,
          'pos_receipt': {
            'template_id': 'pos_receipt',
            'close_sale_copies': 2,
          },
        },
        ReceiptPrintEvent.requestBill,
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'printer_not_assigned',
        ),
      ),
    );
    expect(printer.jobs, isEmpty);
  });

  test('drawer pulse targets one assigned receipt device without a paper job', () async {
    final mappings = await store();
    const raw = ReceiptPrinterSettings(name: 'Counter', transport: 'bluetooth', host: '00:11:22:33:44:55');
    await mappings.save('bakery', 'receipt', [raw]);
    await mappings.save('bakery', 'duplicate', [raw]);
    await mappings.save('bakery', 'kot', [kitchen]);
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (call) async {
      calls.add(call);
      return 5;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, null));
    final printing = ReceiptPrinting(mappings: mappings);
    expect(await printing.openCashDrawer({'_printer_scope': 'other', '_printer_directory': directory}), false);
    expect(await printing.openCashDrawer({'_printer_scope': 'bakery', '_printer_directory': directory}), true);
    expect(calls.single.method, 'bluetoothPrint');
    expect(calls.single.arguments['address'], raw.host);
    expect(calls.single.arguments['bytes'], [27, 112, 0, 25, 250]);
  });

  test('Windows driver drawer uses a separate RAW job only on a supported queue', () async {
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (call) async {
      calls.add(call);
      if (call.method == 'drawerOption') return call.arguments['name'] == cashier.name ? 'Option1' : '';
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, null));
    final printer = WindowsReceiptPrinter();
    expect(await printer.openCashDrawer(const ReceiptPrinterSettings(name: 'PDF')), false);
    expect(await printer.openCashDrawer(cashier), true);
    expect(calls.map((call) => call.method), ['drawerOption', 'drawerOption', 'raw']);
    expect(calls.last.arguments['bytes'], [27, 112, 0, 25, 250]);
  }, skip: !Platform.isWindows);

  test('older Windows runner can discover and assign its installed USB queue', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = WindowsReceiptPrinter.channel;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'devices') {
        throw PlatformException(code: 'PRINT_FAILED', message: 'Unsupported print operation');
      }
      expect(call.method, 'printers');
      return ['XP-80C (copy 1)', 'Microsoft Print to PDF'];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final devices = await PrinterDiscovery().installed();
    final usb = devices.singleWhere((d) => d.settings.name == 'XP-80C (copy 1)');
    final mappings = await store();
    await mappings.save('bakery', 'receipt', [usb.settings]);
    final assigned = (await mappings.receiptTargets('bakery', directory)).single;
    expect(assigned.name, 'XP-80C (copy 1)');
    expect(assigned.transport, 'windows');
  });

  test('network discovery probes only thermal ports and reports discovered endpoints', () async {
    final found = <DiscoveredPrinter>[];
    var complete = 0;
    await FakeDiscovery().scan('192.168.1', found.add, (done, total) {
      complete = done;
      expect(total, 762);
    });
    expect(complete, 762);
    expect(found.single.settings.host, '192.168.1.50');
    expect(found.single.settings.port, 9100);
  });

  testWidgets(
    'bottom rail opens settings and printer cards allow removing one assignment',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1150, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final register = RegisterController(db);
      register.operator.value = settingsOwner;
      register.snapshot.value = {
        'context': {
          'profile': {
            'id': 'bakery',
            'name': 'Bakery',
            'config': {'table_mode': 'disabled', 'tax_mode': 'disabled'},
          },
          'business': {'id': 'business', 'name': 'Bakery', 'timezone': 'Asia/Phnom_Penh',
            'currency': 'USD', 'secondary_exchange_rate': '4000'},
          'printers': [
            {
              'id': 'receipt',
              'printer_name': 'Receipts',
              'printer_type': 'Receipt Printer',
            },
            {
              'id': 'kot',
              'printer_name': 'Kitchen',
              'printer_type': 'KOT Printer',
            },
          ],
        },
        'catalog': {'products': []},
        'tables': [],
        'customers': [],
      };
      final memory = MemoryMappings();
      Get.put<SettingService>(TestSettings(register, mappings: memory));
      Get.put(SettingController(Get.find<SettingService>()));
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingScreen), findsOneWidget);
      expect(find.text('Kitchen order ticket'), findsOneWidget);
      await tester.tap(find.text('Printer settings'));
      await tester.pumpAndSettle();
      expect(find.byType(PrinterSetting), findsOneWidget);
      expect(find.text('Cashier USB'), findsOneWidget);
      expect(find.text('Office LAN'), findsOneWidget);
      expect(find.text('Assign printers'), findsNWidgets(2));
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (call) async {
        calls.add(call);
        if (call.method == 'drawerOption') return '';
        throw PlatformException(code: 'PRINT_FAILED', message: 'Queue offline');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, null));
      await tester.tap(find.descendant(
        of: find.widgetWithText(ListTile, cashier.name),
        matching: find.widgetWithText(TextButton, 'Test print'),
      ));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'geometry');
      expect(calls.single.arguments['name'], cashier.name);
      expect(find.text('Could not send the test print to Cashier USB.\nQueue offline'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Printer alias').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Front counter');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Front counter'), findsOneWidget);
      expect(memory.saved['receipt']!.first.name, cashier.name);
      await tester.tap(find.byTooltip('Remove').first);
      await tester.pumpAndSettle();
      expect(find.text('Cashier USB'), findsNothing);
      expect(find.text('Office LAN'), findsOneWidget);
      expect(memory.saved['receipt']!.single.name, office.name);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'test print sends one short page to the selected Windows driver',
    () async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (call) async {
        calls.add(call);
        if (call.method == 'geometry') return {'dpi': 203, 'widthDots': 384};
        if (call.method == 'drawerOption') return 'Option1';
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, null));
      await WindowsReceiptPrinter().printTest(cashier);
      expect(calls.map((call) => call.method), ['geometry', if (Platform.isWindows) 'drawerOption', 'raster']);
      final job = calls.last.arguments as Map;
      expect(job['name'], cashier.name);
      expect(job['copies'], 1);
      expect(job['title'], 'ePOS printer test');
      expect(job['height'], inInclusiveRange(10, 110));
      final bands = job['bands'] as List;
      expect((bands.single['rgba'] as Uint8List).any((byte) => byte == 0), isTrue);
    },
  );

  test(
    'TCP printer sends ESC/POS raster and copies to a real socket',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final received = Completer<List<int>>();
      server.listen((client) {
        final bytes = <int>[];
        client.listen(
          bytes.addAll,
          onDone: () {
            client.destroy();
            received.complete(bytes);
          },
        );
      });
      final printer = WindowsReceiptPrinter();
      final settings = ReceiptPrinterSettings(
        name: 'Fixture TCP',
        transport: 'network',
        host: '127.0.0.1',
        port: server.port,
      );
      final raster = await ReceiptRenderer().render(
        data: receiptData(),
        layout: receiptTemplate().layout,
        printer: await printer.geometry(settings, 80),
      );
      addTearDown(raster.dispose);
      final expected = encodeEscPos(
        await raster.bands(rows: 256).toList(),
        copies: 2,
      );
      await printer.send(
        settings,
        raster,
        paperMm: 80,
        geometry: await printer.geometry(settings, 80),
        copies: 2,
        title: 'Test',
      );
      expect(
        await received.future.timeout(const Duration(seconds: 5)),
        expected,
      );
    },
  );

  testWidgets('Bluetooth discovery assigns a serial printer and keeps existing mappings', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<ReceiptPrinterSettings>? saved;
    await tester.pumpWidget(GetMaterialApp(
      locale: const Locale('en'), translations: PosTranslations(),
      home: Builder(builder: (context) => TextButton(onPressed: () async {
        saved = await showDialog<List<ReceiptPrinterSettings>>(context: context,
          builder: (_) => DiscoverPrinterDialogWidget(initial: const [cashier], discovery: FakeDiscovery()));
      }, child: const Text('Open'))),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find Bluetooth printers'));
    await tester.pumpAndSettle();
    expect(find.text(cashier.name), findsNothing);
    expect(find.text('Pocket printer'), findsOneWidget);
    expect(find.widgetWithText(CheckboxListTile, 'Pocket printer'), findsNothing);
    await tester.tap(find.text('COM8'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save (2)'));
    await tester.pumpAndSettle();
    expect(saved!.map((p) => p.identity), [cashier.identity, 'serial:com8']);
  }, skip: !Platform.isWindows);

  for (final size in [const Size(1100, 850), const Size(420, 760)]) {
    testWidgets('discovery supports multiple devices at $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      List<ReceiptPrinterSettings>? chosen;
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  chosen = await showDialog<List<ReceiptPrinterSettings>>(
                    context: context,
                    builder: (_) =>
                        DiscoverPrinterDialogWidget(discovery: FakeDiscovery()),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      for (final name in [cashier.name, office.name]) {
        await tester.scrollUntilVisible(
          find.text(name),
          160,
          scrollable: find
              .descendant(
                of: find.byType(DiscoverPrinterDialogWidget),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Save (2)'));
      await tester.pumpAndSettle();
      expect(chosen!.map((row) => row.name), [cashier.name, office.name]);
      expect(tester.takeException(), isNull);
    });
  }
}
