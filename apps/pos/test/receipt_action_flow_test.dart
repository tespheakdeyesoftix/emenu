import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/printing/receipt_template.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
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
    register.addSampleSale();
    final total = register.sales.cartTotal;
    expect(
      await register.sales.printBill(),
      true,
      reason: '${register.errors}',
    );
    expect(printed.length, 1);
    expect(printed.single.status, 'bill_requested');
    expect(printed.single.sale['total_minor'], total);
    expect(printed.single.sale['tax_minor'], greaterThan(0));
    expect(printed.single.sale['discount_minor'], 25);
    expect(
      jsonRows(printed.single.value['products']).first['product_code'],
      'C01',
    );
    expect(printed.single.exchangeRate, '4000');
    final bill = await register.requestedBill();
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
