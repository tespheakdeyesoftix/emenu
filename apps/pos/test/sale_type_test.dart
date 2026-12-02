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
      'id': 'morning',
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
    {'code': 'dine_in', 'name': 'Dine In', 'enabled': true},
    {'code': 'pickup', 'name': 'Pickup', 'enabled': true},
    {'code': 'delivery', 'name': 'Delivery', 'enabled': true},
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
      final register = RegisterController(db)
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
      register.snapshot.value = profile();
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
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await tester.runAsync(db.close);
    },
  );

  test('required-table profile can start, submit, reopen and pay a tableless order', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    await db.saveSnapshot(fixture.profileId, profile());
    final register = RegisterController(db);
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
    },
  );

  testWidgets(
    'type picker filters by profile and commits delivery only after choosing a company',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      final register = RegisterController(db);
      register.snapshot.value = profile();
      SaleBinding(register).dependencies();
      addTearDown(() async {
        Get.reset();
        await db.close();
      });
      register.sales.setSaleType('dine_in', null);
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
      expect(find.text('Own Delivery'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(register.sales.saleType, 'dine_in');
      await openTypes();
      await tap('Delivery');
      await tap('Partner');
      expect(register.sales.saleType, 'delivery');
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
      await tap('A1');
      expect(register.sales.tableId.value, 'table');
      expect(register.sales.deliveryCompany, isNull);
    },
  );
}
