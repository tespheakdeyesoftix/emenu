import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_bills_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

TablePendingBill bill(String status) => (
  id: status,
  status: status,
  openedAt: null,
  updatedAt: null,
  canResume: true,
  data: {'total_minor': 100, 'customer_name': 'Walk-in'},
);

void main() {
  tearDown(Get.reset);

  for (final submitted in [true, false]) {
    testWidgets('request action requires submitted bills ($submitted)', (
      tester,
    ) async {
      var requests = 0;
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: TableBillsDialog(
              tableName: 'U03',
              currency: 'USD',
              configuredColors: const {},
              hasDraft: true,
              canCreateBill: true,
              bills: [
                if (submitted) bill('submitted'),
                bill('bill_requested'),
                bill('hold'),
              ],
              onRequestBills: () => requests++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final action = find.widgetWithText(
        OutlinedButton,
        'Request Submitted Bills',
      );
      expect(action, findsOneWidget);
      if (submitted) {
        await tester.tap(action);
        expect(requests, 1);
      } else {
        expect(tester.widget<OutlinedButton>(action).onPressed, isNull);
        expect(requests, 0);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('does not offer table printing in the merge picker', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: Scaffold(
          body: TableBillsDialog(
            tableName: 'U03',
            currency: 'USD',
            configuredColors: const {},
            hasDraft: false,
            canCreateBill: false,
            bills: [bill('submitted')],
            canMerge: (_) => true,
            onRequestBills: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Request Submitted Bills'), findsNothing);
  });
}
