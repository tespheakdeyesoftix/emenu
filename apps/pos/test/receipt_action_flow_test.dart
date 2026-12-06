import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/printing/receipt_template.dart';
import 'package:emenu_pos/features/printing/receipt_template_picker.dart';
import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:emenu_pos/features/notifications/recent_activity.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  test(
    'drawer failure leaves checkout paid and still prints the receipt',
    () async {
      final events = <ReceiptPrintEvent>[];
      final register = await ReceiptTestRegister.create(
        (_, _, event) async => events.add(event),
        openDrawer: (_) async => throw StateError('Printer offline'),
      );
      addTearDown(register.database.close);
      register.addSampleSale();
      final paid = await register.sales.checkout([
        {
          'payment_type_id': 'cash',
          'currency': 'USD',
          'amount_minor': register.sales.cartTotal,
          'entry_type': 'tender',
        },
      ]);
      expect(paid?['sale'], isA<Map>());
      expect(events, [ReceiptPrintEvent.closeSale]);
      expect(
        (register.errors.single as FormatException).message,
        'cash_drawer_checkout_failed',
      );
    },
  );
  for (final withReceipt in [true, false]) {
    test(
      'only successful checkout pulses the drawer, printReceipt=$withReceipt',
      () async {
        final actions = <String>[];
        final register = await ReceiptTestRegister.create(
          (_, _, event) async => actions.add(event.name),
          openDrawer: (_) async {
            actions.add('drawer');
            return true;
          },
        );
        addTearDown(register.database.close);
        register.addSampleSale();
        await register.sales.printBill();
        expect(actions, ['requestBill']);
        register.sales.resumeBill(await register.requestedBill());
        Json tender(int amount) => {
          'payment_type_id': 'cash',
          'currency': 'USD',
          'amount_minor': amount,
          'entry_type': 'tender',
        };
        expect(await register.sales.checkout([tender(1)]), isNull);
        expect(actions, ['requestBill']);
        expect(
          await register.sales.checkout([
            tender(register.sales.cartTotal),
          ], printReceipt: withReceipt),
          isNotNull,
        );
        expect(actions, [
          'requestBill',
          'drawer',
          if (withReceipt) 'closeSale',
        ]);
      },
    );
  }

  for (final (group, kind, splitCash) in [
    ('On Account', 'other', false),
    ('FOC', 'other', false),
    ('Bank', 'other', false),
    ('QR Payment', 'qr', false),
    ('Credit Card', 'card', false),
    ('Cash', 'cash', false),
    ('Credit Card', 'card', true),
  ]) {
    final label = splitCash ? '$group and Cash' : group;
    test('only cash tender opens the drawer at checkout with $label', () async {
      final actions = <String>[];
      final register = await ReceiptTestRegister.create(
        (_, _, event) async => actions.add(event.name),
        openDrawer: (_) async {
          actions.add('drawer');
          return true;
        },
      );
      addTearDown(register.database.close);
      final snapshot = register.snapshot.value!;
      final requiresCustomer = group == 'On Account' || group == 'FOC';
      snapshot['context']['payment_types'] = [
        if (splitCash) ...register.paymentTypes,
        {
          'id': 'custom_payment',
          'name': 'Custom payment',
          'kind': kind,
          'payment_type_group': group,
          'currency': 'USD',
          'require_customer': requiresCustomer,
        },
      ];
      if (requiresCustomer) {
        snapshot['customers'] = [
          {'id': 'customer', 'name': 'Customer'},
        ];
      }
      await register.database.saveSnapshot('front', snapshot);
      register.addSampleSale();
      if (requiresCustomer) register.sales.selectCustomer('customer');

      final paid = await register.sales.checkout([
        {
          'payment_type_id': 'custom_payment',
          'currency': 'USD',
          'amount_minor': register.sales.cartTotal - (splitCash ? 200 : 0),
        },
        if (splitCash) ...[
          {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 100},
          {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 100},
        ],
      ]);

      expect(paid?['sale'], isA<Map>(), reason: '${register.errors}');
      expect(actions, [
        if (group == 'Cash' || splitCash) 'drawer',
        'closeSale',
      ]);
    });
  }

  test(
    'The requested template is saved with its bill and restored on resume',
    () async {
      final register = await ReceiptTestRegister.create((_, _, _) async {});
      addTearDown(register.database.close);
      register.snapshot.value!['context']['profile']['config']['pos_receipt'] =
          {'template_id': 'pos_receipt', 'template_name': 'Receipt KH'};
      register.addSampleSale();
      expect(await register.sales.printBill(), true);
      final held = await register.requestedBill();
      register.sales.resumeBill(held);
      expect(register.sales.requestedTemplateName, 'Receipt KH');
      register.sales.clearCart();
      expect(register.sales.requestedTemplateName, isNull);
    },
  );

  test('Print Request Bill is logged even when local printing fails', () async {
    final register = await ReceiptTestRegister.create(
      (_, _, _) async => throw StateError('Printer offline'),
    );
    addTearDown(register.database.close);
    register.addSampleSale();

    expect(await register.sales.printBill(), isTrue);
    expect(register.recentActivityTypes, [RecentActivityType.requestBill]);
    expect(register.errors, contains(isA<StateError>()));
  });

  testWidgets('Pay and Print confirms the remembered non-default template', (
    tester,
  ) async {
    final choices = PosReceiptSettings.templates({
      'pos_receipt': {
        'template_id': 'pos_receipt',
        'template_name': 'Receipt EN',
        'variants': [
          {'template_id': 'pos_receipt', 'template_name': 'Receipt KH'},
        ],
      },
    });
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = chooseReceiptTemplate(
      tester.element(find.byType(Scaffold)),
      choices,
      confirmation: 'Confirm payment',
      preferredName: 'Receipt KH',
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<PosReceiptSettings>>(
            find.byType(DropdownButtonFormField<PosReceiptSettings>),
          )
          .initialValue
          ?.templateName,
      'Receipt KH',
    );
    await tester.tap(find.text('confirm'));
    await tester.pumpAndSettle();
    expect((await result)?.templateName, 'Receipt KH');
    expect(
      preferredReceiptTemplate(choices, 'Deleted template'),
      choices.first,
    );
  });
  testWidgets('cancelling the template cards leaves the order in the cart', (
    tester,
  ) async {
    var printed = false;
    final register = (await tester.runAsync(
      () => ReceiptTestRegister.create((_, _, _) async {
        printed = true;
      }),
    ))!;
    addTearDown(register.database.close);
    addTearDown(Get.reset);
    register.snapshot.value!['context']['profile']['config']['pos_receipt'] = {
      'template_id': 'pos_receipt',
      'template_name': 'Receipt KH',
      'variants': [
        {'template_id': 'pos_receipt', 'template_name': 'Receipt EN'},
      ],
    };
    register.addSampleSale();
    final total = register.sales.cartTotal;
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));
    final request = register.sales.printBill();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Card, 'Receipt EN'), findsOneWidget);
    expect(register.busy.value, false);
    await tester.tap(find.text('cancel'));
    await tester.pumpAndSettle();
    expect(await request, false);
    expect(register.sales.cartTotal, total);
    expect(printed, false);
    expect(
      await tester.runAsync(
        () => register.database.watchHeldBills(profileId: 'front').first,
      ),
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 1));
  });
  test('Request Bill and Close Sale print completed snapshots once, failed payment never prints', () async {
    final printed = <ReceiptData>[];
    final events = <ReceiptPrintEvent>[];
    late ReceiptTestRegister register;
    register = await ReceiptTestRegister.create((bills, config, event) async {
      expect(
        register.busy.value,
        false,
        reason: 'Printing begins after the action loading dialog closes',
      );
      for (final bill in bills) {
        bill.validateEvent(event);
      }
      printed.addAll(bills);
      events.add(event);
    });
    addTearDown(register.database.close);
    final snapshot = register.snapshot.value!;
    snapshot['context']['allowed_sale_types'] = [
      {'code': 'delivery', 'name': 'Home delivery'},
    ];
    snapshot['context']['delivery_companies'] = [
      {'id': 'partner-01', 'name': 'Bakery Express'},
    ];
    await register.database.saveSnapshot('front', snapshot);
    expect(register.sales.setSaleType('delivery', 'partner-01'), isTrue);
    register.addSampleSale();
    final total = register.sales.cartTotal;
    expect(
      await register.sales.printBill(),
      true,
      reason: '${register.errors}',
    );
    expect(printed.length, 1);
    expect(printed.single.status, 'bill_requested');
    expect(printed.single.sale['sale_type_name'], 'Home delivery');
    expect(printed.single.sale['delivery_company_name'], 'Bakery Express');
    expect(printed.single.value['bill']['cashier'], 'Dara');
    expect(printed.single.value['bill']['closed_by'], 'Dara');
    expect(printed.single.sale['total_minor'], total);
    expect(printed.single.sale['tax_minor'], greaterThan(0));
    expect(printed.single.sale['discount_minor'], 25);
    expect(
      jsonRows(printed.single.value['products']).first['product_code'],
      'C01',
    );
    expect(printed.single.exchangeRate, '4000');
    final bill = await register.requestedBill();
    final payload = jsonObjectFromString(bill.payload);
    for (final savedName in [null, '  ', 'Original closer']) {
      final reprint = ReceiptData.requested(
        bill.copyWith(
          payload: jsonEncode({...payload, 'closed_by_name': savedName}),
        ),
        register.context,
        operatorName: 'Reprint cashier',
      );
      expect(
        reprint.value['bill']['closed_by'],
        savedName == 'Original closer' ? savedName : 'Reprint cashier',
      );
    }
    final openedAt = jsonObjectFromString(bill.payload)['created_at'] as String;
    expect(printed.single.value['bill']['time_in'], openedAt);
    expect(printed.single.value['bill']['time_out'], isNull);
    final closer = register.operator.value!.copyWith(
      id: 'closer',
      email: 'sokha@example.test',
      displayName: 'Sokha',
    );
    await register.database
        .into(register.database.registerOperators)
        .insert(closer);
    register.operator.value = closer;
    register.sales.resumeBill(bill);
    final failed = await register.sales.checkout([
      {
        'payment_type_id': 'cash',
        'currency': 'USD',
        'amount_minor': 1,
        'entry_type': 'tender',
      },
    ]);
    expect(failed, isNull);
    expect(printed.length, 1);
    final paid = await register.sales.checkout([
      {
        'payment_type_id': 'cash',
        'currency': 'USD',
        'amount_minor': total,
        'entry_type': 'tender',
      },
    ]);
    expect(paid, isNotNull, reason: '${register.errors}');
    expect(printed.length, 2);
    expect(events, [
      ReceiptPrintEvent.requestBill,
      ReceiptPrintEvent.closeSale,
    ]);
    expect(printed.last.status, 'paid');
    final savedSale = (await register.database.originalSale('front', bill.id))!;
    final closedAt =
        jsonObjectFromString(savedSale.request)['settled_at'] as String;
    expect(
      DateTime.parse(closedAt).isBefore(DateTime.parse(openedAt)),
      isFalse,
    );
    for (final receipt in [
      printed.last,
      ReceiptData.completed(savedSale, register.context),
    ]) {
      expect(receipt.value['bill']['time_in'], openedAt);
      expect(receipt.value['bill']['time_out'], closedAt);
      expect(receipt.sale['created_by'], 'owner');
      expect(receipt.sale['settled_by'], 'closer');
      expect(receipt.sale['sale_type_name'], 'Home delivery');
      expect(receipt.sale['delivery_company_name'], 'Bakery Express');
      expect(receipt.sale['created_by_name'], 'Dara');
      expect(receipt.value['bill']['cashier'], 'Sokha');
      expect(receipt.value['bill']['closed_by'], 'Sokha');
    }
    final request = jsonObjectFromString(savedSale.request);
    request['closed_by_name'] = null;
    request['receipt']['closed_by_name'] = '  ';
    final legacy = savedSale.copyWith(request: jsonEncode(request));
    final reprintContext = {
      ...register.context,
      'operator': {'name': 'Reprint operator'},
    };
    expect(
      ReceiptData.completed(legacy, reprintContext).value['bill']['cashier'],
      'Dara',
    );
    await register.database.saveSettlement(legacy.id, {
      'closed_by_name': 'Sokha',
    });
    final synced = (await register.database.originalSale(
      'front',
      bill.id,
    ))!.copyWith(request: legacy.request);
    expect(
      ReceiptData.completed(synced, reprintContext).value['bill']['cashier'],
      'Sokha',
    );
    expect(printed.last.id, printed.first.id);
    expect(printed.last.sale['total_minor'], printed.first.sale['total_minor']);
    expect(
      jsonRows(printed.last.value['payments']).single['amount_minor'],
      total,
    );
    expect(
      jsonRows(printed.last.value['payments']).single['payment_type_name'],
      'Cash USD',
    );
    register.sales.clearCart();
    register.wakeSaleSync();
    expect(printed.length, 2);
  });
}
