import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:timezone/data/latest_all.dart' as timezones;

import 'register_authority_test.dart' as fixture;

const methods = <Json>[
  {'id': 'cash', 'name': 'Cash USD', 'kind': 'cash', 'currency': 'USD'},
  {'id': 'riel', 'name': 'Cash Riel', 'kind': 'cash', 'currency': 'KHR'},
  {'id': 'aba', 'name': 'ABA QR USD', 'kind': 'qr', 'currency': 'USD'},
  {'id': 'acleda', 'name': 'ACLEDA QR USD', 'kind': 'qr', 'currency': 'USD'},
  {
    'id': 'foc',
    'name': 'FOC',
    'kind': 'other',
    'currency': 'USD',
    'require_customer': true,
  },
  {
    'id': 'account',
    'name': 'On Account',
    'kind': 'other',
    'currency': 'USD',
    'require_customer': true,
  },
];

Json snapshot(List<Json> types) {
  final data = fixture.snapshot('morning');
  data['context']['payment_types'] = types;
  data['context']['profile']['config'] = {
    ...fixture.config,
    'payment_types': types,
    'default_payment_type_id': types.first['id'],
  };
  data['customers'] = [
    {'id': 'walk_in', 'name': 'Walk-in', 'is_walk_in': true},
    {'id': 'member', 'name': 'Member', 'is_walk_in': false},
  ];
  return data;
}

void main() {
  timezones.initializeTimeZones();
  tearDown(Get.reset);

  for (final status in ['hold', 'bill_requested']) {
    test('old $status bill uses refreshed tenders without repricing', () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      await db.saveSnapshot(
        fixture.profileId,
        snapshot(methods.take(2).toList()),
      );
      final authority = RegisterAuthority(db, now: () => fixture.overnight);
      await authority.execute(
        commandId: 'original',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: {
          ...fixture.order(),
          'table_status': status,
          if (status == 'bill_requested') 'submit_order': true,
        },
      );
      final held = (await db.heldBill(fixture.profileId, 'original'))!;
      final saved = jsonObject(jsonDecode(held.payload));
      expect(saved['quote_context']['payment_types'], hasLength(2));
      final current = await db.saveSnapshot(
        fixture.profileId,
        snapshot(methods),
      );
      final register = RegisterController(db);
      register.installation.value = await db.installation();
      register.operator.value = await db.operatorById('owner');
      register.snapshot.value = current;
      register.sales.resumeBill(held);
      expect(register.sales.quotePaymentTypes, methods);
      expect(register.sales.cartTotal, 110);
      expect(register.sales.exchangeRate, '4000');

      // A subsequent removal is respected even though the bill retained cash.
      register.snapshot.value = snapshot(methods.skip(2).toList());
      expect(register.sales.quotePaymentTypes.map((type) => type['id']), [
        'aba',
        'acleda',
        'foc',
        'account',
      ]);

      await authority.execute(
        commandId: 'pay',
        operatorId: 'owner',
        action: RegisterAction.checkout,
        body: {
          ...fixture.order(billId: held.id, revision: held.revision),
          'quote': CartLine.billLines(saved)
              .map((line) => line.quote(fixture.config))
              .toList(),
          'customer_id': 'member',
          'payments': [
            {'payment_type_id': 'foc', 'currency': 'USD', 'amount_minor': 110},
          ],
        },
      );
      final sale = await db.sale(held.id);
      expect(sale.total, 110);
      expect(jsonDecode(sale.request)['payments'][0]['payment_type_id'], 'foc');
      expect(jsonDecode(sale.request)['draft']['customer_id'], 'member');
      expect(jsonDecode(sale.request)['checkout_customer_id'],
          status == 'bill_requested' ? 'member' : isNull);
      expect(await db.heldBill(fixture.profileId, held.id), isNull);
      expect((await db.nextJob())?.saleId, held.id);
    });
  }

  test(
    'refresh keeps shift journal intact and exposes current payment methods',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      final original = snapshot(methods.take(2).toList());
      final activity = jsonEncode({
        'profiles': {
          fixture.profileId: {
            'profile': original['context']['profile'],
            'cashier_shift': {'id': 'local_shift'},
            'payment_types': methods.take(2).toList(),
            'opening_counts': [
              {'payment_type_id': 'cash', 'amount_minor': 5000},
            ],
          },
        },
      });
      await db.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
      await db
          .update(db.storeOperatingStates)
          .write(StoreOperatingStatesCompanion(activity: Value(activity)));
      final updated = [methods[2], ...methods.take(2), ...methods.skip(3)];
      final effective = await db.saveSnapshot(
        fixture.profileId,
        snapshot(updated),
      );
      expect(effective['context']['payment_types'], updated);
      expect(
        effective['context']['profile']['config']['default_payment_type_id'],
        'aba',
      );
      expect(effective['context']['cashier_shift']['id'], 'local_shift');
      expect(
        (await db.select(db.storeOperatingStates).getSingle()).activity,
        activity,
      );
    },
  );

  test('customer-required tender is rejected before queuing and succeeds for a member', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    await db.saveSnapshot(fixture.profileId, snapshot(methods));
    final authority = RegisterAuthority(db, now: () => fixture.overnight);
    final body = {
      ...fixture.order(),
      'payments': [
        {'payment_type_id': 'account', 'currency': 'USD', 'amount_minor': 110},
      ],
    };
    await expectLater(
      authority.execute(
        commandId: 'reject',
        operatorId: 'owner',
        action: RegisterAction.checkout,
        body: body,
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'PAYMENT_CUSTOMER_REQUIRED',
        ),
      ),
    );
    expect(await db.watchSales().first, isEmpty);
    await authority.execute(
      commandId: 'member_sale',
      operatorId: 'owner',
      action: RegisterAction.checkout,
      body: {...body, 'customer_id': 'member'},
    );
    expect((await db.sale('member_sale')).total, 110);
  });

  testWidgets(
    'desktop checkout prompts for a named customer and resumes the selected tender',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1560, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: const Scaffold(
            body: PaymentDialog(
              total: 600,
              currency: 'USD',
              rate: '4000',
              types: methods,
              defaultType: 'cash',
              customers: [
                {'id': 'walk_in', 'name': 'Walk-in', 'is_walk_in': true},
                {'id': 'member', 'name': 'Member'},
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final method in methods) {
        expect(
          find.widgetWithText(OutlinedButton, method['name'] as String),
          findsOneWidget,
        );
      }
      await tester.tap(find.widgetWithText(OutlinedButton, 'On Account'));
      await tester.pumpAndSettle();
      expect(find.text('To use On Account, select a named customer for this bill.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      await tester.tap(find.widgetWithText(OutlinedButton, 'FOC'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Assign now'));
      await tester.pumpAndSettle();
      expect(find.ancestor(of: find.text('Member'), matching: find.byType(Dialog)), findsOneWidget);
      expect(find.text('Walk-in'), findsNothing);
      await tester.tap(find.text('Member'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
      expect(find.text('FOC'), findsNWidgets(2));
      expect(find.text('Customer: Member'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
