import 'dart:async';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/sell_view.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_footer.dart';
import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/shifts/widgets/open_shift_dialog_widget.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'payment_profile_test.dart' as payments;
import 'register_authority_test.dart' as fixture;
import 'support/receipt_register_fixture.dart';

void main() {
  timezones.initializeTimeZones();

  testWidgets('Submit, Pay and Quick Pay offer to open the cashier shift', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(Get.reset);
    final register = (await tester.runAsync(() async {
      final register = await ReceiptTestRegister.create((_, _, _) async {});
      register.addSampleSale();
      await register.sales.flushCart();
      register.online.value = true;
      return register;
    }))!;
    addTearDown(() => tester.runAsync(register.database.close));
    final context = register.snapshot.value!['context'];
    context['profile']['config']['cashier_shift_enabled'] = true;
    expect(register.sales.canStartSubmit, isTrue);
    expect(register.sales.canSubmit, isFalse);
    expect(await register.sales.submitOrder(), isFalse);
    SaleBinding(register).dependencies();
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: const Scaffold(body: SellView()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CartFooter));
    await tester.pumpAndSettle();
    final cart = find.byKey(const ValueKey('sale-cart-modal'));
    expect(cart, findsOneWidget);
    expect(find.text('receipt_summary'.tr), findsNothing);
    expect(find.text('cart_subtotal'.tr), findsNothing);
    final warning = find.text('shift_confirm_open_for_sale'.tr);
    final shiftDialog = find.byType(OpenShiftDialogWidget);
    final payDialog = find.byType(PaymentDialog);
    final total = register.sales.cartTotal;
    for (final action in [
      find.widgetWithText(FilledButton, 'Submit'),
      find.widgetWithText(FilledButton, 'Pay'),
      find.byTooltip('sale_quick_pay'.tr),
    ]) {
      expect(action.hitTestable(), findsOneWidget);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(warning, findsOneWidget);
      expect(shiftDialog, findsNothing);
      expect(payDialog, findsNothing);
      await tester.tap(find.text('cancel'.tr));
      await tester.pumpAndSettle();
      expect(cart, findsOneWidget);
      expect(register.sales.cartTotal, total);

      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'open_shift'.tr));
      await tester.pumpAndSettle();
      expect(shiftDialog, findsOneWidget);
      expect(
        find.ancestor(of: shiftDialog, matching: find.byType(BottomSheet)),
        findsOneWidget,
      );
      expect(warning, findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(cart, findsOneWidget);
      expect(register.sales.cartTotal, total);
      expect(register.heldBills, isEmpty);
    }

    context['cashier_shift'] = {'id': 'shift'};
    register.snapshot.refresh();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Pay'));
    await tester.pumpAndSettle();
    expect(payDialog, findsOneWidget);
    expect(warning, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Registers that only use working days receive the day-opening prompt.
    context['profile']['config']['cashier_shift_enabled'] = false;
    context['profile']['config']['working_day_enabled'] = true;
    register.snapshot.refresh();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Submit'));
    await tester.pumpAndSettle();
    expect(find.text('shift_confirm_open_day'.tr), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'open_day'.tr), findsOneWidget);
    await tester.tap(find.text('cancel'.tr));
    await tester.pumpAndSettle();
    expect(register.sales.cartTotal, total);

    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final quickPay in [false, true]) {
    testWidgets('paid cart closes while hardware is pending, quickPay=$quickPay', (
      tester,
    ) async {
      final drawer = Completer<bool>();
      final printer = Completer<void>();
      var drawerStarted = false;
      var printerStarted = false;
      var printerFinished = false;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(Get.reset);
      final register = (await tester.runAsync(() async {
        final register = await ReceiptTestRegister.create(
          (_, _, _) async {
            printerStarted = true;
            await printer.future;
            printerFinished = true;
          },
          openDrawer: (_) {
            drawerStarted = true;
            return drawer.future;
          },
        );
        register.snapshot.value!['context']['profile']['config']['default_payment_type_id'] = 'cash';
        register.addSampleSale();
        expect(await register.sales.holdCart(), isTrue);
        await register.requestedBill();
        register.tab.value = RegisterController.tablesTab;
        return register;
      }))!;
      await tester.pumpWidget(GetMaterialApp(
        theme: AppTheme.light,
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: RegisterShell(register),
      ));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await register.sales.openTable('table');
        await register.sales.flushCart();
      });
      await tester.pumpAndSettle();
      final cart = find.byKey(const ValueKey('sale-cart-modal'));
      expect(cart, findsOneWidget);

      if (quickPay) {
        await tester.tap(find.byTooltip('sale_quick_pay'.tr));
        await tester.pumpAndSettle();
        final dialog = find.byType(AlertDialog);
        Rect bounds<T extends Widget>() => tester.getRect(find.descendant(
          of: dialog, matching: find.byWidgetPredicate((widget) => widget is T)));
        final payPrint = bounds<FilledButton>();
        final payOnly = bounds<OutlinedButton>();
        final cancel = bounds<TextButton>();
        expect(payPrint.width, payOnly.width);
        expect(cancel.width, payOnly.width);
        expect(payPrint.bottom, lessThan(payOnly.top));
        expect(payOnly.bottom, lessThan(cancel.top));
        await tester.tap(find.text('payment_pay_and_print'.tr));
      } else {
        await tester.tap(find.widgetWithText(FilledButton, 'Pay'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'Cash USD (USD)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('payment_pay_and_print'.tr));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm'));
      }

      Future<void> waitFor(bool Function() ready) async {
        for (var attempt = 0; attempt < 40 && !ready(); attempt++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        }
        expect(ready(), isTrue);
        await tester.pumpAndSettle();
      }

      await waitFor(() => drawerStarted);
      expect(register.errors, isEmpty);
      expect(register.sales.cart, isEmpty);
      expect(cart, findsNothing);
      expect(printerStarted, isFalse);
      drawer.complete(true);
      await waitFor(() => printerStarted);
      expect(cart, findsNothing);
      expect(register.tab.value, RegisterController.tablesTab);
      printer.complete();
      await waitFor(() => printerFinished);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      var closed = false;
      final close = register.database.close().then((_) => closed = true);
      await waitFor(() => closed);
      await close;
    });
  }

  testWidgets('Pay opens above the full-screen mobile cart and returns to it', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(Get.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(358, 960);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await fixture.prepare(database);
    final snapshot = payments.snapshot(payments.methods);
    snapshot['context']['profile']['config']['table_mode'] = 'optional';
    final register = RegisterController(database)
      ..snapshot.value = snapshot
      ..installation.value = await database.installation()
      ..online.value = true
      ..operator.value = await database.operatorById('owner');
    SaleBinding(register).dependencies();
    register.sales.selectTable('table');
    final line = register.sales.add(const CartLine(fixture.coffee));
    Get.find<SaleController>().selectedLine.value = line;
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.light,
      locale: const Locale('en'),
      translations: PosTranslations(),
      home: const Scaffold(body: SellView()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CartFooter));
    await tester.pumpAndSettle();
    final cartModal = find.byKey(const ValueKey('sale-cart-modal'));
    expect(cartModal, findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.getSize(cartModal), const Size(358, 960));
    expect(register.sales.paymentBlocker, isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Pay'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentDialog), findsOneWidget);
    expect(tester.widget<PaymentDialog>(find.byType(PaymentDialog)).fullScreen, isTrue);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(cartModal, findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    expect(cartModal, findsOneWidget);
    expect(find.byType(CloseButton), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(cartModal, findsNothing);
    expect(register.sales.cart, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await register.sales.flushCart();
  });
}
