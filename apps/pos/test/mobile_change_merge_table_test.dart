import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/sale/widgets/select_table_number_widget.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_bills_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as fixture;

void main() {
  setUpAll(tz.initializeTimeZones);
  for (final (size, platform) in [
    (const Size(390, 844), TargetPlatform.android),
    (const Size(844, 390), TargetPlatform.android),
    (const Size(390, 844), TargetPlatform.windows),
    (const Size(1200, 800), TargetPlatform.windows),
  ]) {
    testWidgets('change and merge table presentation at $size', (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      await fixture.prepare(db);
      final snapshot = fixture.snapshot('morning');
      snapshot['context']['capabilities']['table_bill_changes'] = true;
      snapshot['tables'] = [
        ...snapshot['tables'],
        {
          'id': 'second',
          'label': 'A2',
          'status': 'occupied',
          'pending_sales': [
            {
              'id': 'other_bill',
              'status': 'submitted',
              'total_minor': 900,
              'customer_name': 'Walk-in',
            },
          ],
        },
      ];
      final register = RegisterController(db)
        ..snapshot.value = snapshot
        ..installation.value = await db.installation()
        ..operator.value = await db.operatorById('owner');
      SaleBinding(register).dependencies();
      final controller = Get.find<SaleController>();
      controller.service.tableId.value = 'table';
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
      final phone = size.shortestSide < 600;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData(platform: platform),
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => controller.changeMergeTable(context),
                child: const Text('Change table'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Change table'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectTableNumberWidget), findsOneWidget);
      expect(find.byType(Dialog), phone ? findsNothing : findsOneWidget);
      if (phone) {
        final page = find
            .ancestor(of: find.byType(AppBar), matching: find.byType(Scaffold))
            .first;
        expect(tester.getSize(page), size);
      }
      await tester.tap(find.text('A2').first);
      await tester.pumpAndSettle();
      expect(find.byType(TableBillsDialog), findsOneWidget);
      expect(find.byType(AlertDialog), phone ? findsNothing : findsOneWidget);
      if (phone) {
        expect(find.byIcon(Icons.close), findsNothing);
        await tester.tap(find.byType(BackButton));
      } else {
        await tester.tap(find.text('Cancel'));
      }
      await tester.pumpAndSettle();
      expect(controller.openingTable.value, isFalse);
      expect(controller.service.tableId.value, 'table');
      expect(controller.service.hasTableMove, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
