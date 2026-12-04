import 'dart:convert';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';

import 'receipt_register_fixture.dart';

/// A closed bill still cached on an older device, with no quantity baseline.
Future<ReceiptTestRegister> submittedDraftRegister() async {
  final register = await ReceiptTestRegister.create((_, _, _) async {});
  final snapshot = register.snapshot.value!;
  final products = [
    for (final (name, price) in [
      ('Pepsi', 100),
      ('Bloody Margarita', 450),
      ('Tip', 0),
      ('Snooker Time Charge', 500),
    ])
      <String, dynamic>{
        'id': name,
        'name': name,
        'price_minor': price,
        'code': name,
      },
  ];
  products.last['portions'] = [
    {'id': 'minute', 'label': 'Minute', 'price_minor': 500},
  ];
  snapshot['catalog'] = {
    ...jsonObject(snapshot['catalog']),
    'products': products,
  };
  snapshot['context']['capabilities']['additional_table_bills'] = true;
  snapshot['tables'] = [
    {'id': 'empty', 'code': 'U04', 'label': 'U04', 'status': 'available'},
    {
      'id': 'occupied',
      'code': 'U03',
      'label': 'U03',
      'status': 'occupied',
      'open_sale_id': 'current',
    },
  ];
  await register.database.saveSnapshot('front', snapshot);
  final lines = [
    for (final product in products)
      CartLine(
        product,
        portion: jsonRows(product['portions']).firstOrNull,
        order: {
          'status': 'submitted',
          'line_key': 'line-${product['id']}',
          'order_session': 'old-session',
        },
      ).heldSnapshot,
  ];
  final quote = {
    for (final key in ['profile', 'business', 'payment_types'])
      key: snapshot['context'][key],
  };
  await register.database.holdBill(
    id: 'current',
    profileId: 'front',
    tableId: 'occupied',
    payload: {
      'status': 'submitted',
      'table_status': 'occupied',
      'quote_context': quote,
      'document_number': 'INV-TEST',
      'currency': 'USD',
      'lines': [lines[1]],
      'total_minor': 450,
    },
  );
  await register.requestedBill();
  await register.database.saveCartDraft(
    operatorId: 'owner',
    profileId: 'front',
    billId: 'closed',
    payload: jsonEncode({
      'bill_revision': 1,
      'table_id': 'empty',
      'quote_context': quote,
      'lines': lines,
    }),
  );
  await register.sales.loadCart(register.operator.value!);
  register.tab.value = RegisterController.tablesTab;
  register.stage.value = RegisterStage.ready;
  return register;
}
