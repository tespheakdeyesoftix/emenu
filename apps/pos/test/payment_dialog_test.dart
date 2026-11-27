import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  tearDown(Get.reset);

  testWidgets('Pay & Print returns the receipt selected in payment confirmation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1560, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    PaymentSelection? result;
    await tester.pumpWidget(GetMaterialApp(locale: const Locale('en'), translations: PosTranslations(),
      home: Builder(builder: (ctx) => Scaffold(body: TextButton(child: const Text('Open'), onPressed: () async {
        result = await showDialog<PaymentSelection>(context: ctx, builder: (_) => const PaymentDialog(
          total: 600, currency: 'USD', rate: '4000', defaultType: 'cash',
          types: [{'id':'cash','name':'Cash USD','kind':'cash','currency':'USD'}],
          receiptTemplates: [PosReceiptSettings(templateName:'Receipt KH', productLanguage:'km'),
            PosReceiptSettings(templateName:'Receipt EN', productLanguage:'en')],
        ));
      })))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Cash USD'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay & Print'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receipt KH'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receipt EN').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(result?.printReceipt, true);
    expect(result?.receiptTemplate?['template_name'], 'Receipt EN');
    expect(result?.receiptTemplate?['product_language'], 'en');
  });

  for (final payment in ['3.00', '6.00', '9.00']) {
    testWidgets('remaining keypad amount after paying $payment', (tester) async {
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
              defaultType: 'cash',
              types: [
                {
                  'id': 'cash',
                  'name': 'Cash USD',
                  'kind': 'cash',
                  'currency': 'USD',
                },
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final input = find.byType(TextField);
      String amount() => tester.widget<TextField>(input).controller!.text;
      expect(amount(), '6.00');

      await tester.enterText(input, payment);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cash USD'));
      await tester.pumpAndSettle();
      expect(amount(), payment == '3.00' ? '3.00' : '0.00');
      if (payment == '9.00') {
        expect(find.text('\$3.00 | 12,000 ៛'), findsOneWidget);
      }

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      expect(amount(), '6.00');
      expect(tester.takeException(), isNull);
    });
  }
}
