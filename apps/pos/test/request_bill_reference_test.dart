import 'dart:convert';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  test(
    'request bill shows only the final UUID group as its sale reference',
    () async {
      final register = await ReceiptTestRegister.create((_, _, _) async {});
      addTearDown(register.database.close);
      register.addSampleSale();

      expect(
        await register.sales.printBill(),
        isTrue,
        reason: '${register.errors}',
      );
      final bill = await register.requestedBill();
      final data = ReceiptData.requested(
        bill,
        register.context,
        operatorName: register.operator.value?.displayName,
      );
      expect(
        data.value['bill']['number'],
        '#${bill.id.split('-').last.toUpperCase()}',
      );

      const uuidDocumentNumber = '123e4567-e89b-12d3-a456-426614174000';
      final payload = jsonObjectFromString(bill.payload);
      final numberedBill = bill.copyWith(
        payload: jsonEncode({
          ...payload,
          'document_number': uuidDocumentNumber,
        }),
      );
      final numberedData = ReceiptData.requested(
        numberedBill,
        register.context,
        operatorName: register.operator.value?.displayName,
      );
      expect(numberedData.value['bill']['number'], '#426614174000');
    },
  );
}
