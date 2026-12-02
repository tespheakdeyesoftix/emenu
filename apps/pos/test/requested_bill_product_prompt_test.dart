import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/customers/customer_binding.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_customer.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/widgets/catalog_product_grid.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/shared/note_dialog_widget.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  testWidgets('customer actions explain a requested bill before editing', (tester) async {
    final register = (await tester.runAsync(() async {
      final register = await ReceiptTestRegister.create((_, _, _) async {});
      register.addSampleSale();
      expect(await register.sales.printBill(), isTrue);
      register.sales.resumeBill(await register.requestedBill());
      await register.sales.flushCart();
      return register;
    }))!;
    SaleBinding(register).dependencies();
    CustomerBinding(register).dependencies();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      Get.reset();
      await tester.runAsync(register.database.close);
    });
    await tester.pumpWidget(GetMaterialApp(
      translations: PosTranslations(),
      locale: const Locale('en'),
      home: const Scaffold(body: CartCustomer()),
    ));
    for (final action in ['Add customer', 'Scan customer code']) {
      await tester.tap(find.byTooltip(action));
      await tester.pumpAndSettle();
      expect(find.text('Cancel Print Bill'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(register.sales.billRequested, isTrue);
    }
  });

  for (final action in ['cancel', 'unlock', 'changed bill']) {
    testWidgets('requested-bill product prompt: $action', (tester) async {
      final register = (await tester.runAsync(() async {
        final register = await ReceiptTestRegister.create((_, _, _) async {});
        register.addSampleSale();
        expect(await register.sales.printBill(), isTrue);
        register.sales.resumeBill(await register.requestedBill());
        await register.sales.flushCart();
        return register;
      }))!;
      SaleBinding(register).dependencies();
      final controller = Get.find<SaleController>();
      final service = register.sales;
      final quantity = service.cart.fold<num>(
        0,
        (sum, item) => sum + item.quantity,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await tester.runAsync(service.flushCart);
        Get.reset();
        await tester.runAsync(register.database.close);
      });
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(body: CatalogProductGrid()),
        ),
      );
      await tester.pumpAndSettle();
      expect(service.billRequested, isTrue);
      final product = find.byKey(const ValueKey('catalog-product-coffee'));
      await tester.tap(product);
      await tester.pumpAndSettle();
      expect(find.text('requested_bill_edit_message'.tr), findsOneWidget);
      expect(find.text('Cancel Print Bill'), findsOneWidget);
      // Further calls while the prompt is open cannot stack another prompt.
      await controller.addProduct(
        tester.element(find.byType(CatalogProductGrid)),
        jsonRows(register.snapshot.value!['catalog']['products']).first,
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        service.cart.fold<num>(0, (sum, item) => sum + item.quantity),
        quantity,
      );
      if (action == 'cancel') {
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(service.billRequested, isTrue);
        expect(find.byType(NoteDialogWidget), findsNothing);
        // Cancel also resets the prompt guard for the next product tap.
        await tester.tap(product);
        await tester.pumpAndSettle();
        expect(find.text('requested_bill_edit_message'.tr), findsOneWidget);
        await tester.tap(find.text('Cancel'));
      } else if (action == 'changed bill') {
        await tester.runAsync(() async {
          service.clearCart();
          await service.flushCart();
        });
        await tester.tap(find.text('Cancel Print Bill'));
        await tester.pumpAndSettle();
        expect(find.byType(NoteDialogWidget), findsNothing);
        expect(
          (await tester.runAsync(register.requestedBill))!.payload,
          contains('bill_requested'),
        );
      } else {
        await tester.tap(find.text('Cancel Print Bill'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NoteDialogWidget), findsOneWidget);
        expect(service.billRequested, isTrue);
        final confirm = find.widgetWithText(FilledButton, 'Confirm');
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.enterText(
            find.byType(TextField),
          'Customer added another item',
        );
        await tester.pump();
        await tester.tap(confirm);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
        for (var attempt = 0; attempt < 20 && service.billRequested; attempt++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump();
        }
        expect(register.errors, isEmpty);
        expect(service.billRequested, isFalse);
        expect(service.cartEditable, isTrue);
        expect(
          service.cart.fold<num>(0, (sum, item) => sum + item.quantity),
          quantity,
        );
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
