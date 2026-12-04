import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/customers/customer_controller.dart';
import 'package:emenu_pos/features/customers/customer_service.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/settings/setting_controller.dart';
import 'package:emenu_pos/features/settings/widgets/printer_setting.dart';
import 'package:emenu_pos/features/settings/widgets/discover_printer_dialog_widget.dart';
import 'package:emenu_pos/features/settings/widgets/pos_receipt_setting.dart';
import 'package:emenu_pos/features/settings/widgets/kitchen_order_setting.dart';
import 'package:emenu_pos/features/settings/widgets/label_sticker_setting.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/shared/detail_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as fixture;
import 'printer_settings_test.dart' as printers;

class _Customers extends CustomerService {
  _Customers(super.register);
  @override
  bool get canWrite => true;
  @override
  Future<List<Json>> groups() async => [];
}

void main() {
  setUpAll(tz.initializeTimeZones);
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('settings and customer pages fill the phone at $size', (
      tester,
    ) async {
      await tester.runAsync(ReceiptFonts.load);
      final db = RegisterDatabase(NativeDatabase.memory());
      await fixture.prepare(db);
      final register = RegisterController(db)
        ..snapshot.value = fixture.snapshot('morning')
        ..installation.value = await db.installation()
        ..operator.value = await db.operatorById('owner');
      SaleBinding(register).dependencies();
      final settings = SettingController(
        printers.TestSettings(register, mappings: printers.MemoryMappings()),
      );
      final customers = CustomerController(_Customers(register));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        Get.reset();
        await tester.runAsync(db.close);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final pages = <String, WidgetBuilder>{
        'printer': (_) => PrinterSetting(controller: settings),
        'assign': (_) =>
            DiscoverPrinterDialogWidget(discovery: printers.FakeDiscovery()),
        'receipt': (_) => PosReceiptSetting(controller: settings),
        'kitchen': (_) => KitchenOrderSetting(controller: settings),
        'label': (_) => LabelStickerSetting(controller: settings),
      };
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          locale: const Locale('en'),
          translations: PosTranslations(),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: Wrap(
                children: [
                  for (final page in pages.entries)
                    TextButton(
                      onPressed: () => showDetailDialog(context, page.value),
                      child: Text(page.key),
                    ),
                  TextButton(
                    onPressed: () =>
                        Get.find<SaleController>().openScreenSettings(),
                    child: const Text('sale settings'),
                  ),
                  TextButton(
                    onPressed: () => customers.edit(context),
                    child: const Text('customer'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      for (final name in [...pages.keys, 'sale settings', 'customer']) {
        await tester.tap(find.text(name));
        await tester.pump();
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        });
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(AppBar), findsOneWidget, reason: name);
        expect(find.byType(Dialog), findsNothing, reason: name);
        final page = find
            .ancestor(of: find.byType(AppBar), matching: find.byType(Scaffold))
            .first;
        expect(tester.getSize(page), size, reason: name);
        expect(tester.takeException(), isNull, reason: name);
        if (name == 'kitchen') {
          final toggle = find.widgetWithText(
            SwitchListTile,
            'Show ticket title',
          );
          final title = find.widgetWithText(TextFormField, 'Ticket title');
          expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
          await Scrollable.ensureVisible(
            tester.element(toggle),
            alignment: .5,
          );
          await tester.pump();
          await tester.tap(toggle);
          await tester.pump();
          expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
          expect(tester.widget<TextFormField>(title).enabled, isFalse);
          expect(find.text('Kitchen Order'), findsOneWidget);
        }
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsNothing, reason: name);
      }
    });
  }
}
