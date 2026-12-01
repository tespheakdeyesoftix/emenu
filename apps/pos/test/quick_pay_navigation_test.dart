import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  for (final mode in ['disabled', 'optional', 'required']) {
    for (final printReceipt in [false, true]) {
      test(
        'Quick Pay in $mode mode clears the sale and chooses the correct screen (print: $printReceipt)',
        () async {
          var prints = 0;
          final register = await ReceiptTestRegister.create((_, _, _) async {
            prints++;
          });
          addTearDown(register.database.close);
          final snapshot = register.snapshot.value!;
          snapshot['context']['profile']['config']['table_mode'] = mode;
          await register.database.saveSnapshot('front', snapshot);
          if (mode == 'required') register.sales.tableId.value = 'table';
          register.sales.add(CartLine(register.sales.products.first));
          final total = register.sales.cartPreviewTotal;
          final failed = await register.sales.checkout(
            [
              {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 1},
            ],
            closeSaleOnSuccess: true,
            printReceipt: printReceipt,
          );
          expect(failed, isNull);
          expect(register.sales.cart, hasLength(1));
          expect(register.tab.value, RegisterController.sellTab);
          expect(prints, 0);

          final completed = await register.sales.checkout(
            [
              {
                'payment_type_id': 'cash',
                'currency': 'USD',
                'amount_minor': total,
              },
            ],
            closeSaleOnSuccess: true,
            printReceipt: printReceipt,
          );
          expect(completed, isNotNull, reason: '${register.errors}');
          expect(register.sales.cart, isEmpty);
          expect(register.sales.activeBillId, isNull);
          expect(
            register.tab.value,
            mode == 'required'
                ? RegisterController.tablesTab
                : RegisterController.sellTab,
          );
          expect(prints, printReceipt ? 1 : 0);
          await register.sales.flushCart();
        },
      );
    }
  }
}
