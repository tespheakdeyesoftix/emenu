import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/sale_types.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/table/order_desk.dart';
import 'package:emenu_pos/features/sales/table/order_desk_history.dart';
import 'package:emenu_pos/features/sales/table/order_filters.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_bill_information.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as fixture;

class InboxRegister extends RegisterController {
  InboxRegister(super.database);

  @override
  Future<Json> readSalesHistory(
    String operatorId, {
    int? serverPage,
    String? saleId,
  }) async {
    final scope = {
      'profile_id': fixture.profileId,
      'kind': 'shift',
      'id': operatingContext['shift_id'],
    };
    if (serverPage == null)
      return {'history_scope': scope, ...const RegisterHistory().toJson()};
    return {
      'history_scope': scope,
      'sales': [
        for (final (id, type, status) in [
          ('DLV-01', 'delivery', 'submitted'),
          ('PK-01', 'pickup', 'bill_requested'),
          ('PAID-01', 'delivery', 'paid'),
        ])
          {
            'id': id,
            'document_number': id,
            'sale_type': type,
            'status': status,
            'currency': 'USD',
            'total_minor': 250,
            if (type == 'delivery') 'delivery_company': 'partner',
            'created_at': fixture.overnight.toIso8601String(),
            'updated_at': fixture.overnight.toIso8601String(),
          },
      ],
    };
  }
}

Json profile() {
  final Json snapshot = jsonDecode(jsonEncode(fixture.snapshot('morning')));
  final context = snapshot['context'];
  context['business']['sale_types'] = [
    {
      'code': 'dine_in',
      'name': 'Dine In',
      'enabled': true,
      'require_table': true,
    },
    {
      'code': 'pickup',
      'name': 'Pickup',
      'enabled': true,
      'require_table': false,
    },
    {
      'code': 'delivery',
      'name': 'Delivery',
      'enabled': true,
      'require_table': false,
    },
  ];
  context['delivery_companies'] = [
    {'id': 'own', 'name': 'Own Delivery', 'enabled': true},
    {'id': 'partner', 'name': 'Partner', 'enabled': true},
  ];
  context['profile']['config'] = {
    ...fixture.config,
    'allowed_sale_types': ['dine_in', 'delivery'],
    'default_sale_type': 'delivery',
    'default_delivery_company': 'own',
  };
  return snapshot;
}

void main() {
  tz.initializeTimeZones();

  testWidgets(
    'new custom sale types appear after refresh and create counter orders',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final db = RegisterDatabase(NativeDatabase.memory());
      final register = RegisterController(db);
      final data = profile();
      data['context']['profile']['config']['allowed_sale_types'] = null;
      await tester.runAsync(() async {
        await fixture.prepare(db);
        register.installation.value = await db.installation();
        register.operator.value = await db.operatorById('owner');
      });
      register.snapshot.value = data;
      final controller = SaleController(register.sales);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderDesk(
              controller: controller,
              tables: const Text('Floor'),
            ),
          ),
        ),
      );
      final fab = find.byType(FloatingActionButton);
      final colors = Theme.of(tester.element(fab)).colorScheme;
      expect(
        tester.widget<FloatingActionButton>(fab).backgroundColor,
        colors.primary,
      );
      expect(
        tester.widget<FloatingActionButton>(fab).foregroundColor,
        colors.onPrimary,
      );

      data['context']['business']['sale_types'].addAll([
        {'code': 'drive_through', 'name': 'Drive Through', 'enabled': true},
        {'code': 'catering', 'name': 'Catering', 'enabled': false},
      ]);
      register.snapshot.refresh();
      await tester.pumpAndSettle();
      await tester.tap(fab);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byKey(const ValueKey('start-drive_through')), findsOneWidget);
      expect(find.byKey(const ValueKey('start-catering')), findsNothing);
      expect(find.byKey(const ValueKey('start-dine_in')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('start-drive_through')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(register.sales.saleType, 'drive_through');
      expect(register.sales.needsTableSelection, isFalse);
      expect(register.tab.value, RegisterController.sellTab);
      await tester.runAsync(() async {
        await register.sales.flushCart();
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await tester.runAsync(db.close);
    },
  );

  test(
    'custom counter orders submit through the local authority without a table',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      final data = profile();
      data['context']['profile']['config']['allowed_sale_types'] = null;
      data['context']['business']['sale_types'].add({
        'code': 'drive_through',
        'name': 'Drive Through',
        'enabled': true,
      });
      await db.saveSnapshot(fixture.profileId, data);
      final register = fixture.LocalAuthorityRegister(db)
        ..installation.value = await db.installation()
        ..operator.value = await db.operatorById('owner')
        ..snapshot.value = data;
      expect(await register.sales.startCounterOrder('drive_through'), isTrue);
      register.add(CartLine(fixture.coffee));
      expect(await register.sales.submitOrder(), isTrue);
      final bill =
          (await db.watchHeldBills(profileId: fixture.profileId).first).single;
      expect(bill.tableId, isNull);
      expect(jsonDecode(bill.payload)['sale_type'], 'drive_through');
      await register.sales.flushCart();
    },
  );

  test(
    'local checkout and order save use the configured table requirement',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      final snapshot = profile();
      final context = snapshot['context'];
      context['profile']['config']['table_mode'] = 'optional';
      context['business']['sale_types'].first['require_table'] = false;
      context['business']['sale_types'].last['require_table'] = true;
      await db.saveSnapshot(fixture.profileId, snapshot);
      final authority = RegisterAuthority(db, now: () => fixture.overnight);
      final order = fixture.order()
        ..['sale_type'] = 'delivery'
        ..['table_id'] = null;
      for (final action in [RegisterAction.hold, RegisterAction.checkout]) {
        await expectLater(
          authority.execute(
            commandId: 'missing-${action.name}',
            operatorId: 'owner',
            action: action,
            body: order,
          ),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              'TABLE_REQUIRED',
            ),
          ),
        );
      }
      expect(ProfileSaleTypes(context).counterTypes.map((row) => row['code']), [
        'dine_in',
      ]);
      context['profile']['config']['table_mode'] = 'required';
      await db.saveSnapshot(fixture.profileId, snapshot);
      await authority.execute(
        commandId: 'counter-dine-in',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: {...order, 'sale_type': 'dine_in'},
      );
      final saved = await db.heldBill(fixture.profileId, 'counter-dine-in');
      expect(saved?.tableId, isNull);
      expect(jsonObjectFromString(saved!.payload)['sale_type'], 'dine_in');
    },
  );

  testWidgets(
    'pending bills combine status and type filters and delivery groups pending bills by partner',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final db = RegisterDatabase(NativeDatabase.memory());
      final register = InboxRegister(db)..paired.value = true;
      await tester.runAsync(() async {
        await fixture.prepare(db);
        register.installation.value = await db.installation();
        register.operator.value = await db.operatorById('owner');
      });
      register.snapshot.value = profile()
        ..['tables'] = [
          {
            'id': 'table',
            'pending_sales': [
              {'id': 'DLV-01', 'status': 'submitted', 'sale_type': 'delivery'},
              {'id': 'TABLE-02', 'status': 'bill_requested'},
            ],
          },
          {'id': 'patio', 'open_sale_id': 'TABLE-03'},
          {'id': 'reserved', 'status': 'booked'},
        ];
      final controller = SaleController(register.sales);
      await tester.pumpWidget(
        MaterialApp(
          home: OrderDeskHistory(
            sales: register.sales,
            child: Scaffold(
              appBar: AppBar(title: OrderDeskTabs(controller: controller)),
              body: OrderDesk(
                controller: controller,
                tables: const Text('Floor'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final tablesTab = find.widgetWithText(InkWell, 'tables');
      Finder tableCount(String count) =>
          find.descendant(of: tablesTab, matching: find.text(count));
      expect(tableCount('3'), findsOneWidget);

      await tap(find.text('table_pending_bills'));
      expect(find.byKey(const ValueKey('DLV-01')), findsOneWidget);
      expect(find.byKey(const ValueKey('PK-01')), findsOneWidget);
      expect(find.byKey(const ValueKey('PAID-01')), findsNothing);
      await tap(
        find.descendant(
          of: find.byType(OrderFilters),
          matching: find.text('table_bill_requested'),
        ),
      );
      expect(find.byKey(const ValueKey('DLV-01')), findsNothing);
      expect(find.byKey(const ValueKey('PK-01')), findsOneWidget);
      await tap(find.widgetWithText(ChoiceChip, 'order_delivery'));
      expect(find.text('order_no_matches'), findsOneWidget);
      await tap(find.text('order_clear_filters'));
      await tap(
        find.descendant(
          of: find.byType(OrderDeskTabs),
          matching: find.text('order_delivery'),
        ),
      );
      expect(find.text('Partner'), findsWidgets); // Group heading and bill row.
      expect(find.text('Own Delivery'), findsOneWidget);
      expect(find.byKey(const ValueKey('DLV-01')), findsOneWidget);
      expect(find.byKey(const ValueKey('PK-01')), findsNothing);

      HeldBill localBill(String id, String? tableId) => HeldBill(
        id: id,
        profileId: fixture.profileId,
        tableId: tableId,
        payload: '{"table_status":"hold"}',
        revision: 1,
        updatedAt: fixture.overnight,
      );
      register.heldBills.addAll([
        localBill('DLV-01', 'table'),
        localBill('counter-dine-in', null),
      ]);
      await tester.pumpAndSettle();
      expect(tableCount('3'), findsOneWidget);
      register.heldBills.add(localBill('offline-table-bill', 'table'));
      await tester.pumpAndSettle();
      expect(tableCount('4'), findsOneWidget);
      register.snapshot.value!['tables'][1].remove('open_sale_id');
      register.snapshot.refresh();
      await tester.pumpAndSettle();
      expect(tableCount('3'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await tester.runAsync(db.close);
    },
  );

  testWidgets('pending bills finishes loading after an offline shift closes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final db = RegisterDatabase(NativeDatabase.memory());
    final register = InboxRegister(db);
    await tester.runAsync(() async {
      await fixture.prepare(db);
      register.installation.value = await db.installation();
      register.operator.value = await db.operatorById('owner');
    });
    final snapshot = profile();
    void showShift(String? id) {
      register.snapshot.value = {
        ...snapshot,
        'context': {
          ...jsonObject(snapshot['context']),
          'store_operations': true,
          'cashier_shift': id == null ? null : {'id': id},
        },
      };
    }

    showShift('morning');
    final controller = SaleController(register.sales)
      ..orderDeskTab.value = OrderDeskTab.pending;
    await tester.pumpWidget(
      MaterialApp(
        home: OrderDeskHistory(
          sales: register.sales,
          child: Scaffold(
            appBar: AppBar(title: OrderDeskTabs(controller: controller)),
            body: OrderDesk(controller: controller, tables: const SizedBox()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('DLV-01')), findsOneWidget);

    showShift(null);
    await tester.pump();
    expect(register.context['cashier_shift'], isNull);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('order_no_pending'), findsOneWidget);

    showShift('afternoon');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('DLV-01')), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.runAsync(db.close);
  });

  test('required-table profile can start, submit, reopen and pay a tableless order', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    await db.saveSnapshot(fixture.profileId, profile());
    final register = fixture.LocalAuthorityRegister(db);
    register.installation.value = await db.installation();
    register.snapshot.value = await db.readSnapshot(fixture.profileId);
    register.operator.value = await db.operatorById('owner');
    final sales = register.sales;
    expect(sales.needsTableSelection, isTrue);
    expect(await sales.startCounterOrder('delivery'), isFalse);
    expect(
      await sales.startCounterOrder('pickup'),
      isFalse,
    ); // Disabled on this profile.
    expect(
      await sales.startCounterOrder('delivery', company: 'partner'),
      isTrue,
    );
    expect(register.tab.value, RegisterController.sellTab);
    register.add(CartLine(fixture.coffee));
    expect(sales.canSubmit, isTrue);
    register.applyProfileSnapshot(profile());
    expect(register.tab.value, RegisterController.sellTab);
    expect(await sales.submitOrder(), isTrue);
    final bill =
        (await db.watchHeldBills(profileId: fixture.profileId).first).single;
    expect(bill.tableId, isNull);
    expect(jsonDecode(bill.payload)['delivery_company'], 'partner');
    register.heldBills.assignAll([bill]);
    expect(await sales.openPendingOrder(bill.id), isTrue);
    expect(register.tab.value, RegisterController.sellTab);
    expect(sales.deliveryCompany, 'partner');
    final body = fixture.order(billId: bill.id, revision: bill.revision)
      ..['table_id'] = null
      ..['expected_context'] = sales.operatingContext
      ..['quote'] = CartLine.billLines(jsonDecode(bill.payload))
          .map((line) => line.quote(fixture.config))
          .toList()
      ..['payments'] = [
        {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 110},
      ];
    await register.authority.execute(
      commandId: 'paid',
      operatorId: 'owner',
      action: RegisterAction.checkout,
      body: body,
    );
    expect((await db.sale(bill.id)).total, 110);
    await sales.flushCart();
  });

  for (final width in [390.0, 1200.0]) {
    testWidgets(
      'Create Order offers enabled shortcuts and confirms delivery company at $width px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final db = RegisterDatabase(NativeDatabase.memory());
        final register = RegisterController(db);
        await tester.runAsync(() async {
          await fixture.prepare(db);
          register.installation.value = await db.installation();
          register.operator.value = await db.operatorById('owner');
        });
        register.snapshot.value = profile();
        final controller = SaleController(register.sales);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OrderDesk(
                controller: controller,
                tables: const Text('Floor'),
              ),
            ),
          ),
        );
        final createOrder = find.widgetWithText(
          FloatingActionButton,
          'Create Order',
        );
        controller.showCreateOrderFab.value = false;
        await tester.pumpAndSettle();
        expect(createOrder, findsNothing);
        controller.showCreateOrderFab.value = true;
        await tester.pumpAndSettle();
        expect(createOrder, findsOneWidget);
        expect(find.byKey(const ValueKey('start-delivery')), findsNothing);
        await tester.tap(createOrder);
        await tester.pumpAndSettle();
        final sheet = find.byType(BottomSheet);
        if (width < 600) {
          expect(sheet, findsOneWidget);
          await tester.tapAt(const Offset(20, 20));
          await tester.pumpAndSettle();
          expect(sheet, findsNothing);
          expect(register.sales.needsTableSelection, isTrue);
          await tester.tap(createOrder);
          await tester.pumpAndSettle();
          expect(sheet, findsOneWidget);
        } else {
          expect(sheet, findsNothing);
          expect(find.byType(MenuItemButton), findsOneWidget);
        }
        expect(find.byKey(const ValueKey('start-pickup')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('start-delivery')));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        await tester.tap(find.text('cancel'));
        await tester.pumpAndSettle();
        expect(register.sales.needsTableSelection, isTrue);
        await tester.tap(createOrder);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('start-delivery')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Partner'));
        await tester.pumpAndSettle();
        expect(register.sales.deliveryCompany, 'partner');
        expect(register.tab.value, RegisterController.sellTab);
        await tester.runAsync(() async {
          await register.sales.flushCart();
          await db.close();
        });
      },
    );
  }
  test(
    'authority keeps sale type and company through hold and checkout',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      await db.saveSnapshot(fixture.profileId, profile());
      final authority = RegisterAuthority(db, now: () => fixture.overnight);
      final order = fixture.order();
      await authority.execute(
        commandId: 'first',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: order,
      );
      final held = (await db.heldBill(fixture.profileId, 'first'))!;
      final saved = jsonDecode(held.payload);
      expect(saved['sale_type'], 'delivery');
      expect(saved['delivery_company'], 'own');
      final checkout = {
        ...fixture.order(billId: held.id, revision: held.revision),
        'quote': CartLine.billLines(saved)
            .map((line) => line.quote(fixture.config))
            .toList(),
        'delivery_company': 'partner',
        'payments': [
          {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 110},
        ],
      };
      await authority.execute(
        commandId: 'pay',
        operatorId: 'owner',
        action: RegisterAction.checkout,
        body: checkout,
      );
      final request = jsonDecode((await db.sale(held.id)).request);
      expect(request['draft']['sale_type'], 'delivery');
      expect(request['draft']['delivery_company'], 'partner');
    },
  );

  test(
    'company is required for delivery and cleared when leaving delivery',
    () {
      final context = profile()['context'];
      context['profile']['config']['default_delivery_company'] = null;
      final types = ProfileSaleTypes(context);
      expect(() => types.forBill({}, null), throwsFormatException);
      expect(
        () => types.forBill({'sale_type': 'pickup'}, null),
        throwsFormatException,
      );
      expect(
        types.forBill(
          {'sale_type': 'dine_in'},
          {'sale_type': 'delivery', 'delivery_company': 'own'},
        ),
        {'sale_type': 'dine_in', 'delivery_company': null},
      );
    },
  );

  test(
    'an unfinished delivery order restores its selected company offline',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      await db.saveSnapshot(fixture.profileId, profile());
      final actor = (await db.operatorById('owner'))!;
      Future<RegisterController> loadRegister() async {
        final register = RegisterController(db);
        register.installation.value = await db.installation();
        register.snapshot.value = await db.readSnapshot(fixture.profileId);
        register.operator.value = actor;
        await register.sales.loadCart(actor);
        return register;
      }

      final register = await loadRegister();
      register.sales.selectTable('table');
      expect(register.sales.deliveryCompany, 'own');
      register.sales.setSaleType('delivery', 'partner');
      register.add(CartLine(fixture.coffee));
      await register.sales.flushCart();
      final restored = await loadRegister();
      expect(restored.sales.saleType, 'delivery');
      expect(restored.sales.deliveryCompany, 'partner');
      expect(restored.cart.single.product['id'], 'coffee');
      // Choosing a type that requires a table can keep an assigned table.
      expect(restored.sales.tableId.value, 'table');
      expect(restored.sales.setSaleType('dine_in', null), isTrue);
      expect(restored.sales.saleType, 'dine_in');
      expect(restored.sales.tableId.value, 'table');
      await restored.sales.flushCart();
    },
  );

  testWidgets(
    'switching an optional-table bill asks for a fresh table and respects cancellation',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      final register = RegisterController(db);
      final snapshot = profile();
      snapshot['context']['profile']['config']['table_mode'] = 'optional';
      snapshot['tables'].addAll([
        {'id': 'second', 'label': 'A2', 'status': 'available'},
        {
          'id': 'busy',
          'label': 'A3',
          'open_sale_id': 'other',
          'status': 'occupied',
        },
      ]);
      register.snapshot.value = snapshot;
      SaleBinding(register).dependencies();
      addTearDown(() async {
        Get.reset();
        await db.close();
      });
      expect(
        register.sales.setSaleType('dine_in', null, requiredTableId: 'table'),
        isTrue,
      );
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CartBillInformation())),
      );
      Future<void> tap(String text) async {
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      Future<void> openTypes() async {
        await tester.tap(find.byKey(const ValueKey('bill-sale-type')));
        await tester.pumpAndSettle();
      }

      await openTypes();
      expect(find.text('Pickup'), findsNothing);
      await tap('Delivery');
      expect(find.text('change_sale_type_remove_table'), findsOneWidget);
      expect(find.text('Own Delivery'), findsNothing);
      await tap('cancel');
      expect(register.sales.saleType, 'dine_in');
      expect(register.sales.tableId.value, 'table');
      await openTypes();
      await tap('Delivery');
      await tap('confirm');
      expect(find.text('Own Delivery'), findsOneWidget);
      await tap('cancel');
      expect(register.sales.saleType, 'dine_in');
      expect(register.sales.tableId.value, 'table');
      await openTypes();
      await tap('Delivery');
      await tap('confirm');
      await tap('Partner');
      expect(register.sales.saleType, 'delivery');
      expect(register.sales.tableId.value, isNull);
      expect(find.text('A1'), findsNothing);
      expect(register.sales.deliveryCompany, 'partner');
      expect(find.text('Delivery · Partner'), findsOneWidget);
      await openTypes();
      expect(find.byType(MenuItemButton), findsNWidgets(2));
      await tap('change_delivery_company');
      await tap('Own Delivery');
      expect(find.text('Delivery · Own Delivery'), findsOneWidget);
      await openTypes();
      await tap('change_sale_type');
      await tap('Dine In');
      expect(find.text('table_plan_select_table'), findsOneWidget);
      expect(find.text('A3'), findsNothing);
      await tester.tap(find.byTooltip('close'));
      await tester.pumpAndSettle();
      expect(register.sales.saleType, 'delivery');
      expect(register.sales.deliveryCompany, 'own');
      expect(register.sales.tableId.value, isNull);
      await openTypes();
      await tap('change_sale_type');
      await tap('Dine In');
      await tap('A2');
      expect(register.sales.saleType, 'dine_in');
      expect(register.sales.tableId.value, 'second');
      expect(register.sales.deliveryCompany, isNull);

      final withPickup = profile();
      withPickup['context']['profile']['config']['allowed_sale_types'].add(
        'pickup',
      );
      register.snapshot.value = withPickup;
      await tester.pumpAndSettle();
      await openTypes();
      await tap('Pickup');
      expect(find.text('change_sale_type_remove_table'), findsOneWidget);
      await tap('confirm');
      expect(register.sales.saleType, 'pickup');
      expect(register.sales.tableId.value, isNull);

      withPickup['context']['business']['sale_types'].last['require_table'] =
          true;
      register.snapshot.refresh();
      await tester.pumpAndSettle();
      await openTypes();
      await tap('Delivery');
      expect(find.text('table_plan_select_table'), findsOneWidget);
      await tap('A1');
      expect(find.text('Own Delivery'), findsOneWidget);
      await tap('cancel');
      expect(register.sales.saleType, 'pickup');
      expect(register.sales.tableId.value, isNull);
      await openTypes();
      await tap('Delivery');
      await tap('A1');
      await tap('Partner');
      expect(register.sales.saleType, 'delivery');
      expect(register.sales.tableId.value, 'table');
      expect(register.sales.canRemoveTable, isFalse);
      await openTypes();
      await tap('change_sale_type');
      await tap('Dine In');
      expect(find.text('table_plan_select_table'), findsNothing);
      expect(register.sales.saleType, 'dine_in');
      expect(register.sales.tableId.value, 'table');
    },
  );

  testWidgets('the phone sale-type sheet follows the POS profile', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = RegisterDatabase(NativeDatabase.memory());
    final register = RegisterController(db);
    final snapshot = profile();
    final context = snapshot['context'];
    final types = jsonRows(context['business']['sale_types']);
    context['profile']['config']['allowed_sale_types'] = ['delivery', 'pickup'];
    context['allowed_sale_types'] = types
        .where((type) => type['code'] != 'dine_in')
        .toList();
    register.snapshot.value = snapshot;
    SaleBinding(register).dependencies();
    addTearDown(() async {
      Get.reset();
      await db.close();
    });
    final controller = Get.find<SaleController>();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => controller.changeSaleType(context),
              child: const Text('Type'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Type'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(tester.getRect(sheet).bottom, 800);
    expect(find.byType(AlertDialog), findsNothing);
    final dineIn = find.widgetWithText(ListTile, 'Dine In');
    expect(dineIn, findsNothing);
    expect(register.sales.saleType, 'delivery');

    final updated = profile();
    updated['context']['allowed_sale_types'] = [
      for (final type in types)
        if (type['code'] == 'dine_in' || type['code'] == 'delivery') type,
    ];
    register.snapshot.value = updated;
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(dineIn).enabled, isTrue);
    await tester.tap(dineIn);
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    await tester.tap(find.text('A1'));
    await tester.pumpAndSettle();
    expect(register.sales.saleType, 'dine_in');
    expect(register.sales.tableId.value, 'table');
  });

  testWidgets(
    'a counter-only register explains why it cannot switch to Dine In',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final register = RegisterController(db);
      final snapshot = profile();
      snapshot['context']['profile']['config']['table_mode'] = 'disabled';
      register.snapshot.value = snapshot;
      final controller = SaleController(register.sales);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => controller.changeSaleType(context),
                child: const Text('Type'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Type'));
      await tester.pumpAndSettle();
      expect(find.text('sale_type_requires_tables'), findsOneWidget);
      await tester.tap(find.text('Dine In'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(register.sales.saleType, 'delivery');
      expect(
        register.sales.setSaleType('dine_in', null, requiredTableId: 'table'),
        isFalse,
      );
      final updated = profile();
      updated['context']['profile']['config']['table_mode'] = 'disabled';
      updated['context']['business']['sale_types'].first['require_table'] =
          false;
      register.snapshot.value = updated;
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dine In'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(register.sales.saleType, 'dine_in');
      expect(register.sales.tableId.value, isNull);
    },
  );

  test('a submitted bill keeps type and table together through restart and resubmission', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    final snapshot = profile();
    snapshot['context']['profile']['config']['allowed_sale_types'].add(
      'pickup',
    );
    await db.saveSnapshot(fixture.profileId, snapshot);
    final register = fixture.LocalAuthorityRegister(db);
    register.installation.value = await db.installation();
    register.snapshot.value = snapshot;
    final actor = (await db.operatorById('owner'))!;
    register.operator.value = actor;
    final sales = register.sales;
    expect(
      sales.setSaleType('dine_in', null, requiredTableId: 'table'),
      isTrue,
    );
    register.add(CartLine(fixture.coffee));
    expect(await sales.submitOrder(), isTrue);
    final original =
        (await db.watchHeldBills(profileId: fixture.profileId).first).single;
    expect(original.tableId, 'table');
    register.heldBills.assignAll([original]);
    expect(await sales.openPendingOrder(original.id), isTrue);
    expect(sales.setSaleType('pickup', null), isTrue);
    await sales.flushCart();
    await sales.loadCart(actor);
    expect(sales.activeBillId, original.id);
    expect(sales.saleType, 'pickup');
    expect(sales.tableId.value, isNull);
    expect(sales.setSaleType('dine_in', null), isFalse);
    expect(await sales.submitOrder(), isTrue);
    final updated = (await db.heldBill(fixture.profileId, original.id))!;
    expect(updated.tableId, isNull);
    expect(jsonDecode(updated.payload)['receipt']['table_label'], isNull);
    register.heldBills.assignAll([updated]);
    expect(await sales.openPendingOrder(updated.id), isTrue);
    expect(
      sales.setSaleType('dine_in', null, requiredTableId: 'table'),
      isTrue,
    );
    await sales.flushCart();
    await sales.loadCart(actor);
    expect(sales.saleType, 'dine_in');
    expect(sales.tableId.value, 'table');
    expect(await sales.submitOrder(), isTrue);
    final jobs = await db.select(db.submittedOrderJobs).get();
    jobs.sort((a, b) => a.sequence.compareTo(b.sequence));
    expect(
      jobs.map((job) {
        final payload = jsonDecode(job.payload);
        expect(job.saleId, original.id);
        expect(payload.containsKey('table_id'), isTrue);
        expect(payload['lines'].single['product_id'], 'coffee');
        return (payload['sale_type'], payload['table_id']);
      }),
      [('dine_in', 'table'), ('pickup', null), ('dine_in', 'table')],
    );
  });
}
