import 'dart:convert';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/sell_view.dart';
import 'package:emenu_pos/features/sales/sale/widgets/product_catalog.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_cart_screen.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_footer.dart';
import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/features/sales/table/order_desk.dart';
import 'package:emenu_pos/features/sales/table/table_plan_view.dart';
import 'package:emenu_pos/features/sales/sale/widgets/confirm_exit_sale_dialog_widget.dart';
import 'package:emenu_pos/features/shifts/widgets/open_shift_dialog_widget.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/shared/forms/search_input_field.dart';
import 'package:emenu_pos/shared/register_app_bar.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  testWidgets(
    'open shift overlays Table Plan and Sell without moving their layout',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final register = (await tester.runAsync(
        () => ReceiptTestRegister.create((_, _, _) async {}),
      ))!;
      addTearDown(() async {
        Get.reset();
        await tester.runAsync(register.database.close);
      });
      register.online.value = true;
      final context = register.snapshot.value!['context'] as Json;
      context['profile']['config']['cashier_shift_enabled'] = true;
      register.tab.value = RegisterController.tablesTab;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();

      final dock = find.widgetWithText(FilledButton, 'open_shift'.tr);
      expect(dock.hitTestable(), findsOneWidget);
      final tablePlanStyle = tester.widget<FilledButton>(dock).style!;
      expect(tablePlanStyle.backgroundColor!.resolve({}), AppColors.warning);
      expect(tablePlanStyle.shape!.resolve({}), isA<StadiumBorder>());

      final appBar = find.byType(RegisterAppBar);
      final tabs = find.byType(OrderDeskTabs);
      final shiftForm = find.byType(OpenShiftDialogWidget);
      final shiftSheet = find.ancestor(
        of: shiftForm,
        matching: find.byType(BottomSheet),
      );
      for (final width in [390.0, 1440.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();
        final barRect = tester.getRect(appBar);
        final tabsRect = tester.getRect(tabs);
        final dockRect = tester.getRect(dock);
        expect(dock.hitTestable(), findsOneWidget);
        expect(dockRect.center.dx, closeTo(barRect.center.dx, 1));
        if (width == 1440) expect(dockRect.overlaps(tabsRect), isTrue);

        await tester.tap(dock);
        await tester.pumpAndSettle();
        expect(shiftForm, findsOneWidget);
        if (width == 390) {
          expect(shiftSheet, findsOneWidget);
          expect(tester.getRect(shiftSheet).bottom, closeTo(900, 1));
        } else {
          expect(find.byType(AlertDialog), findsOneWidget);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        context['cashier_shift'] = {'id': 'shift'};
        register.snapshot.refresh();
        await tester.pumpAndSettle();
        expect(dock, findsNothing);
        expect(tester.getRect(appBar), barRect);
        expect(tester.getRect(tabs), tabsRect);

        context.remove('cashier_shift');
        register.snapshot.refresh();
        await tester.pumpAndSettle();
      }
      tester.view.physicalSize = const Size(390, 900);
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await register.sales.openTable('table');
        await register.sales.flushCart();
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('table-sale-stack')), findsOneWidget);
      expect(dock.hitTestable(), findsOneWidget);
      expect(tester.widget<FilledButton>(dock).style, tablePlanStyle);
      final search = find.byTooltip('Search');
      expect(
        find.byTooltip('back_to_table_plan'.tr).hitTestable(),
        findsOneWidget,
      );
      final catalog = find.byType(ProductCatalog);
      final catalogRect = tester.getRect(catalog);
      final searchRect = tester.getRect(search);
      expect(tester.getRect(dock).overlaps(tester.getRect(appBar)), isTrue);
      await tester.tap(dock);
      await tester.pumpAndSettle();
      expect(shiftSheet, findsOneWidget);
      final note = find.widgetWithText(TextField, 'shift_optional_note'.tr);
      await tester.ensureVisible(note);
      await tester.enterText(note, 'Opening drawer');
      tester.view.viewInsets = const FakeViewPadding(bottom: 500);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'save'.tr);
      expect(save.hitTestable(), findsOneWidget);
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(400));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      context['cashier_shift'] = {'id': 'shift'};
      register.snapshot.refresh();
      await tester.pumpAndSettle();
      expect(dock, findsNothing);
      expect(tester.getRect(catalog), catalogRect);
      expect(tester.getRect(search), searchRect);
      expect(search.hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TablePlanView), findsOneWidget);
      expect(dock, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  for (final (destination, action) in [
    ('Vacant B1', 'discard'),
    ('Patio A12', 'discard'),
    ('Vacant B1', 'use'),
    ('Patio A12', 'closed'),
    ('Vacant B1', 'changed again'),
    ('Vacant B1', 'legacy'),
    ('Patio A12', 'existing'),
    ('Patio A12', 'pending bill'),
    ('Patio A12', 'new'),
  ]) {
    testWidgets('table card recovers a changed bill at $destination with $action', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(action == 'existing' ? 1440 : 390, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final register = (await tester.runAsync(() async {
        final register = await ReceiptTestRegister.create((_, _, _) async {});
        (register.snapshot.value!['context']['capabilities'] as Map)['additional_table_bills'] = true;
        register.snapshot.value = {
          ...register.snapshot.value!,
          'tables': [
            ...register.tables,
            {'id': 'vacant', 'label': 'Vacant B1', 'status': 'available'},
          ],
        };
        await register.database.saveSnapshot('front', register.snapshot.value!);
        register.addSampleSale();
        expect(await register.sales.holdCart(), isTrue);
        final old = await register.requestedBill();
        register.sales.resumeBill(old);
        register.sales.selectCustomer('local-edit');
        if (action != 'discard') {
          final iced = register.sales.cart.last.product;
          register.sales.add(CartLine(iced, quantity: 2));
          register.sales.add(CartLine(iced, note: 'Less ice'));
        }
        await register.sales.flushCart();
        await register.sales.loadCart(register.operator.value!);
        // A second station updates the bill while this draft is still open.
        final remote = jsonObjectFromString(old.payload);
        if (action == 'existing') {
          (remote['lines'] as List).last['quantity'] = 4;
        }
        await register.database.holdBill(
          id: old.id,
          profileId: old.profileId,
          tableId: old.tableId,
          revision: old.revision,
          payload: {
            ...remote,
            if (action != 'existing' && action != 'pending bill')
              ...{'status': 'bill_requested', 'table_status': 'bill_requested'},
          },
        );
        await register.requestedBill();
        if (action == 'legacy') {
          final draft = (await register.database.cartDraft('owner', 'front'))!;
          final payload = jsonObjectFromString(draft.payload)..remove('saved_line_quantities');
          await register.database.saveCartDraft(
            operatorId: 'owner', profileId: 'front', billId: old.id, payload: jsonEncode(payload),
          );
          await register.sales.loadCart(register.operator.value!);
        }
        register.tab.value = RegisterController.tablesTab;
        return register;
      }))!;
      addTearDown(Get.reset);
      var latest = register.heldBills.single;
      if (action == 'closed') {
        await tester.runAsync(() async {
          await register.database.discardHeldBill(latest.id, latest.profileId, latest.revision);
          register.heldBills.clear();
        });
      }
      expect(register.sales.activeHeldBill, isNull);
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> waitFor(bool Function() ready) async {
        for (var attempt = 0; attempt < 30 && !ready(); attempt++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        expect(ready(), isTrue);
        await tester.pump(const Duration(milliseconds: 250));
      }

      final card = find.descendant(
        of: find.byType(TablePlanView),
        matching: find.text(destination),
      );
      final prompt = find.text('stale_draft_title'.tr);
      var pendingFinished = true;
      bool finishedOpening() => pendingFinished && !Get.find<SaleController>().openingTable.value;
      Future<void> tapCard() async {
        if (action == 'pending bill') {
          pendingFinished = false;
          register.sales.openPendingOrder(latest.id).then((_) => pendingFinished = true);
        } else {
          await tester.tap(card);
        }
        await waitFor(() => prompt.evaluate().isNotEmpty);
        expect(find.text('Reload the bill'), findsNothing);
      }

      await tapCard();
      if (action != 'discard') {
        expect(find.text('Less ice'), findsOneWidget);
        expect(find.textContaining('2 ×'), action == 'legacy' ? findsNothing : findsOneWidget);
        if (action == 'legacy') expect(find.text('stale_draft_legacy_quantities'.tr), findsOneWidget);
      }
      await tester.tap(find.widgetWithText(TextButton, 'Back'));
      await waitFor(finishedOpening);
      await tester.pumpAndSettle();
      expect(prompt, findsNothing);
      expect(register.sales.activeBillId, latest.id);
      expect(register.sales.customerId.value, 'local-edit');
      expect(find.byType(TablePlanView), findsOneWidget);

      await tapCard();
      if (action == 'changed again') {
        await tester.runAsync(() async {
          await register.database.holdBill(
            id: latest.id, profileId: latest.profileId, tableId: latest.tableId,
            revision: latest.revision, payload: jsonObjectFromString(latest.payload),
          );
        });
        await tester.tap(find.widgetWithText(FilledButton, 'Use unsaved items'));
        await waitFor(() => !Get.find<SaleController>().openingTable.value);
        await tester.pumpAndSettle();
        expect(register.sales.customerId.value, 'local-edit');
        expect(register.sales.cart.last.note, 'Less ice');
        expect(register.sales.message.value, 'stale_draft_changed_again');
        latest = register.heldBills.single;
        await tapCard();
      }
      if (action == 'discard') {
        await tester.tap(find.widgetWithText(OutlinedButton, 'Discard'));
      } else {
        await tester.tap(find.widgetWithText(FilledButton, 'Use unsaved items'));
        if (destination == 'Patio A12' && action != 'closed') {
          await tester.pumpAndSettle();
          expect(find.text('Which bill should receive these items?'), findsOneWidget);
          final existing = find.widgetWithText(ListTile, 'Add to the selected bill');
          expect(tester.widget<ListTile>(existing).enabled, action != 'new');
          await tester.tap(action == 'new' ? find.text('New bill') : existing);
        }
      }
      await waitFor(finishedOpening);
      await tester.pumpAndSettle();
      expect(register.sales.customerId.value, isNull);
      expect(register.errors, isEmpty);
      if (action != 'discard') {
        final existing = action == 'existing' || action == 'pending bill';
        expect(register.sales.tableId.value, destination == 'Patio A12' ? 'table' : 'vacant');
        expect(register.sales.activeBillId, existing ? latest.id : null);
        expect(register.sales.isStartingAdditionalTableBill, action == 'new');
        final items = register.sales.cart;
        expect(items.length, existing ? 4 : action == 'legacy' ? 1 : 2);
        final expectedQuantity = switch (action) {
          'existing' => 8, // Includes the other station's three added coffees.
          'pending bill' => 5,
          'legacy' => 1,
          _ => 3,
        };
        expect(items.fold<num>(0, (sum, row) => sum + row.quantity), expectedQuantity);
        expect(items.last.note, 'Less ice');
        expect(items.last.order['line_key'], isNull);
      } else if (destination == 'Patio A12') {
        expect(register.sales.activeHeldBill, latest);
        expect(register.sales.billRequested, isTrue);
        expect(find.byType(SaleCartScreen), findsOneWidget);
      } else {
        expect(register.sales.activeBillId, isNull);
        expect(register.sales.tableId.value, 'vacant');
        expect(find.byKey(const ValueKey('table-sale-stack')), findsOneWidget);
      }
      // Pump the draft writer's scheduled work before reading back SQLite.
      var flushed = false;
      final flush = register.sales.flushCart().then((_) => flushed = true);
      await waitFor(() => flushed);
      await flush;
      expect(
        await tester.runAsync(
          () => register.database.heldBill('front', latest.id),
        ),
        action == 'closed' ? isNull : latest,
      );
      if (action != 'discard') {
        // Reopen from disk, then save through the ordinary hold command.
        final saved = () async {
          await register.sales.loadCart(register.operator.value!);
          final note = register.sales.cart.last.note;
          final held = await register.sales.holdCart();
          final bills = await register.database.watchHeldBills(profileId: 'front').first;
          return (note, held, bills);
        }();
        var finished = false;
        final verified = saved.whenComplete(() => finished = true);
        await waitFor(() => finished);
        final (note, held, bills) = await verified;
        expect(note, 'Less ice');
        expect(held, isTrue, reason: register.errors.toString());
        final existing = action == 'existing' || action == 'pending bill';
        expect(bills.length, existing || action == 'closed' ? 1 : 2);
        final recovered = bills.singleWhere((bill) =>
            jsonRows(jsonObjectFromString(bill.payload)['lines']).any((row) => row['note'] == 'Less ice'));
        expect(recovered.id == latest.id, existing);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      var closed = false;
      final close = register.database.close().then((_) => closed = true);
      await waitFor(() => closed);
      await close;
    });
  }

  for (final width in [390.0, 1200.0]) {
    for (final source in [
      RegisterController.tablesTab,
      RegisterController.historyTab,
    ]) {
      testWidgets('bill navigation at ${width}px from tab $source', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final register = (await tester.runAsync(() async {
          final register = await ReceiptTestRegister.create((_, _, _) async {});
          register.addSampleSale();
          expect(await register.sales.holdCart(), isTrue);
          await register.requestedBill();
          register.tab.value = source;
          register.stage.value = RegisterStage.ready;
          return register;
        }))!;
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
          await tester.runAsync(register.sales.flushCart);
          Get.reset();
          await tester.runAsync(register.database.close);
        });
        final billId = register.heldBills.single.id;
        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.light,
            translations: PosTranslations(),
            locale: const Locale('en'),
            home: RegisterShell(register),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> open() async {
          await tester.runAsync(() async {
            if (source == RegisterController.tablesTab) {
              await register.sales.openTable('table', billId: billId);
            } else {
              expect(await register.sales.openPendingOrder(billId), isTrue);
            }
          });
          await tester.pumpAndSettle();
        }

        await open();
        if (width >= 800) {
          expect(register.tab.value, RegisterController.sellTab);
          expect(find.byType(SaleCartScreen), findsNothing);
          expect(find.byType(SellView), findsOneWidget);
          expect(find.byType(ProductCatalog), findsOneWidget);
          expect(register.sales.activeBillId, billId);
          expect(
            find.byKey(const ValueKey('sale-order-panel')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
          // The desktop customer display waits up to two seconds for native shutdown.
          await tester.pump(const Duration(seconds: 2));
          return;
        }
        expect(register.tab.value, source);
        expect(find.byType(SaleCartScreen), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const ValueKey('sale-cart-modal'))),
          Size(width, 900),
        );
        expect(find.byType(SellView, skipOffstage: false), findsNothing);
        expect(find.byType(ProductCatalog, skipOffstage: false), findsNothing);
        expect(register.sales.activeBillId, billId);
        final quantity = register.sales.cart.fold<num>(
          0,
          (sum, line) => sum + line.quantity,
        );

        // Back returns to the original screen without opening the catalog.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(SaleCartScreen), findsNothing);
        expect(register.tab.value, source);
        await open(); // Reopening the same active bill must work too.
        await tester.tap(find.byTooltip('Add products'));
        await tester.pumpAndSettle();
        expect(
          register.tab.value,
          source == RegisterController.tablesTab
              ? RegisterController.tablesTab
              : RegisterController.sellTab,
        );
        expect(
          find.byKey(const ValueKey('table-sale-stack')),
          source == RegisterController.tablesTab
              ? findsOneWidget
              : findsNothing,
        );
        expect(find.byType(SellView), findsOneWidget);
        expect(find.byType(SaleCartScreen), findsNothing);
        expect(register.sales.activeBillId, billId);
        expect(
          register.sales.cart.fold<num>(0, (sum, line) => sum + line.quantity),
          quantity,
        );
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(SaleCartScreen), findsNothing);
        if (width < 800) {
          await tester.tap(find.byType(CartFooter));
          await tester.pumpAndSettle();
          await tester.runAsync(() => register.sales.openPendingOrder(billId));
          await tester.pumpAndSettle();
          expect(
            find.byType(SaleCartScreen, skipOffstage: false),
            findsOneWidget,
          );
          await tester.tap(find.widgetWithText(FilledButton, 'Pay'));
          await tester.pumpAndSettle();
          expect(find.byType(PaymentDialog), findsOneWidget);
          if (source == RegisterController.historyTab) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.tap(find.byType(BackButton));
          }
          await tester.pumpAndSettle();
          expect(find.byType(SaleCartScreen), findsOneWidget);
          if (source == RegisterController.tablesTab) {
            await tester.tap(find.byType(BackButton));
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('table-sale-stack')),
              findsOneWidget,
            );
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(find.byType(TablePlanView), findsOneWidget);
            expect(find.byType(SellView), findsNothing);
          }
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      });
    }
  }

  for (final sellAlreadyOpen in [false, true]) {
    final source = sellAlreadyOpen ? 'the sell screen' : 'the table plan';
    testWidgets('New Order from $source continues at the same table', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final register = (await tester.runAsync(() async {
        final register = await ReceiptTestRegister.create((_, _, _) async {});
        final snapshot = register.snapshot.value!;
        snapshot['context']['profile']['config']['table_mode'] = 'required';
        snapshot['context']['capabilities']['additional_table_bills'] = true;
        await register.database.saveSnapshot('front', snapshot);
        register.addSampleSale();
        expect(await register.sales.submitOrder(), isTrue);
        await register.requestedBill();
        return register;
      }))!;
      addTearDown(() async {
        Get.reset();
        await tester.runAsync(register.sales.flushCart);
        await tester.runAsync(register.database.close);
      });
      final billId = register.heldBills.single.id;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => register.sales.openTable('table', billId: billId),
      );
      await tester.pumpAndSettle();
      final cart = find.byType(SaleCartScreen);
      final sell = find.byType(SellView);
      final stackedSell = find.byKey(
        const ValueKey('table-sale-stack'),
        skipOffstage: false,
      );
      expect(cart, findsOneWidget);
      expect(stackedSell, findsNothing);
      Element? existingSell;
      if (sellAlreadyOpen) {
        await tester.tap(find.byTooltip('Add products'));
        await tester.pumpAndSettle();
        existingSell = tester.element(sell);
        await tester.tap(find.byType(CartFooter));
        await tester.pumpAndSettle();
        expect(cart, findsOneWidget);
        expect(stackedSell, findsOneWidget);
      }

      final newOrder = find.byTooltip('New Order');
      await tester.tap(newOrder);
      await tester.pumpAndSettle();
      expect(
        find.text('Are you sure you want to submit this order?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(cart, findsOneWidget);
      expect(register.sales.activeBillId, billId);

      await tester.tap(newOrder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      for (
        var attempt = 0;
        attempt < 30 && register.sales.activeBillId != null;
        attempt++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(register.errors, isEmpty);
      expect(cart, findsNothing);
      expect(sell, findsOneWidget);
      expect(stackedSell, findsOneWidget);
      if (existingSell != null) expect(tester.element(sell), same(existingSell));
      expect(find.text('Sell · Patio A12'), findsOneWidget);
      expect(register.sales.tableId.value, 'table');
      expect(register.sales.cart, isEmpty);
      expect(register.sales.activeBillId, isNull);
      expect(register.sales.isStartingAdditionalTableBill, isTrue);
      final draft = await tester.runAsync(
        () => register.database.cartDraft('owner', 'front'),
      );
      expect(jsonObjectFromString(draft!.payload)['table_id'], 'table');
      final saved = await tester.runAsync(
        () => register.database.heldBill('front', billId),
      );
      expect(saved?.tableId, 'table');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
    'empty table opens stacked sell and closing a saved order returns to tables',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final register = (await tester.runAsync(
        () => ReceiptTestRegister.create((_, _, _) async {}),
      ))!;
      register.tab.value = RegisterController.tablesTab;
      addTearDown(() async {
        Get.reset();
        await tester.runAsync(register.sales.flushCart);
        await tester.runAsync(register.database.close);
      });
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() => register.sales.openTable('table'));
      await tester.pumpAndSettle();
      final stack = find.byKey(const ValueKey('table-sale-stack'));
      expect(tester.getSize(stack), const Size(390, 900));
      expect(find.byType(TablePlanView, skipOffstage: false), findsOneWidget);
      expect(find.byType(TablePlanView), findsNothing);
      expect(register.tab.value, RegisterController.tablesTab);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TablePlanView), findsOneWidget);
      await tester.runAsync(() => register.sales.openTable('table'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      final search = tester.widget<SearchInputField>(
        find.byType(SearchInputField),
      );
      await tester.runAsync(() async {
        search.onSubmitted('C01');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await register.sales.flushCart();
      });
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmExitSaleDialogWidget), findsOneWidget);
      await tester.binding.handlePopRoute(); // Cancel the exit confirmation.
      await tester.pumpAndSettle();
      expect(stack, findsOneWidget);
      expect(register.sales.cart, hasLength(1));
      await tester.tap(find.byType(CartFooter));
      await tester.pumpAndSettle();
      expect(find.byType(SaleCartScreen), findsOneWidget);
      await tester.runAsync(() async {
        expect(await register.sales.holdCart(), isTrue);
      });
      // The cart action normally invokes this after a successful save.
      tester
          .widget<SaleCartScreen>(find.byType(SaleCartScreen))
          .onOrderFinished!();
      await tester.pumpAndSettle();
      expect(stack, findsNothing);
      expect(find.byType(SaleCartScreen), findsNothing);
      expect(find.byType(TablePlanView), findsOneWidget);
      expect(register.sales.cart, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}
