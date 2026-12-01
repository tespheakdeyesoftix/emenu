import 'dart:convert';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/sales/sale/editable_bill_snapshot.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

Future<ReceiptTestRegister> currentShiftRegister() async {
  final register = await ReceiptTestRegister.create((_, _, _) async {});
  final snapshot = register.snapshot.value!;
  snapshot['context']['profile']['config']['working_day_enabled'] = true;
  snapshot['context']['profile']['config']['cashier_shift_enabled'] = true;
  snapshot['context']['working_day'] = {
    'id': 'day',
    'business_date': '2026-11-28',
    'document_number': 'DAY-28',
  };
  snapshot['context']['cashier_shift'] = {
    'id': 'current_shift',
    'document_number': 'SHIFT-002',
  };
  await register.database.saveSnapshot('front', snapshot);
  register.online.value = true;
  return register;
}

Json previousBill(ReceiptTestRegister register, String status) {
  final product = register.sales.products.first;
  final line = CartLine(product).quote(register.config);
  return {
    'id': 'previous_shift_bill',
    'business_id': 'receipt',
    'profile_id': 'front',
    'working_day_id': 'day',
    'opening_shift_id': 'previous_shift',
    'shift_id': 'previous_shift',
    'shift_number': 'SHIFT-001',
    'revision': 1,
    'status': status,
    'business_date': '2026-11-28',
    'created_at': '2026-11-28T09:20:00Z',
    'created_by': 'owner',
    'created_by_name': 'Dara',
    'currency': 'USD',
    'secondary_exchange_rate': '4000',
    'tax_mode': 'exclusive',
    'tax_rate_bps': 1000,
    'subtotal_minor': line['subtotal_minor'],
    'discount_minor': 0,
    'tax_minor': line['tax_minor'],
    'total_minor': line['total_minor'],
    'receipt': {'opening_shift_id': 'previous_shift'},
    'lines': [
      {
        ...line,
        'line_key': 'original_line',
        'product_name': product['name'],
        'product_code': product['code'],
        'modifiers': <Json>[],
        'status': status == 'open' ? 'new' : 'submitted',
        'ordered_at': '2026-11-28T09:20:00Z',
        'ordered_by': 'owner',
        'ordered_by_name': 'Dara',
        'order_session': 'original_order',
      },
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  for (final status in ['open', 'submitted', 'bill_requested']) {
    for (final cached in [false, true]) {
      test(
        '$status carryover resumes and pays under current shift (cached: $cached)',
        () async {
          final register = await currentShiftRegister();
          addTearDown(register.database.close);
          final bill = previousBill(register, status);
          if (cached) {
            await register.database.holdBill(
              id: bill['id'],
              profileId: 'front',
              workingDayId: 'day',
              payload: editableBillSnapshot(bill, register.snapshot.value!, {
                ...register.operatingContext,
                'shift_id': 'previous_shift',
              }),
            );
          }
          expect(register.sales.hostedBillBlocker(bill), isNull);
          expect(
            await register.sales.resumeHostedBill(bill, bill['id'], 'owner'),
            isTrue,
          );
          expect(register.sales.cartTotal, bill['total_minor']);
          expect(register.sales.cart.single.order['line_key'], 'original_line');
          final completed = await register.sales.checkout([
            {
              'payment_type_id': 'cash',
              'currency': 'USD',
              'amount_minor': bill['total_minor'],
            },
          ], printReceipt: false);
          expect(completed, isNotNull, reason: '${register.errors}');
          final sale = await register.database.sale(bill['id']);
          final request = jsonObject(jsonDecode(sale.request));
          expect(request['receipt']['shift_id'], 'current_shift');
          expect(request['receipt']['shift_number'], 'SHIFT-002');
          expect(
            request['draft']['expected_context']['shift_id'],
            'current_shift',
          );
          expect(request['draft']['expected_context']['working_day_id'], 'day');
          expect(request['created_at'], '2026-11-28T09:20:00.000Z');
          expect(sale.total, bill['total_minor']);
          expect(await register.database.heldBill('front', bill['id']), isNull);
          await register.sales.flushCart();
        },
      );
    }
  }

  test('carryover still requires an open shift, matching day/profile and unpaid bill', () async {
    final register = await currentShiftRegister();
    addTearDown(register.database.close);
    final bill = previousBill(register, 'submitted');
    expect(
      register.sales.hostedBillBlocker({...bill, 'status': 'paid'}),
      'BILL_CLOSED',
    );
    expect(
      register.sales.hostedBillBlocker({...bill, 'profile_id': 'other'}),
      'WRONG_PROFILE',
    );
    expect(
      register.sales.hostedBillBlocker({...bill, 'working_day_id': 'other'}),
      'BILL_WORKING_DAY_CHANGED',
    );
    (register.snapshot.value!['context'] as Map).remove('cashier_shift');
    expect(register.sales.hostedBillBlocker(bill), 'CASHIER_SHIFT_REQUIRED');
  });
}
