import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:emenu_pos/shared/forms/number_pad.dart';
import 'package:emenu_pos/shared/forms/input_number_dialog_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  tearDown(Get.reset);

  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('tip keypad follows the platform on $platform', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = platform == TargetPlatform.android
          ? const Size(390, 844)
          : const Size(1440, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(GetMaterialApp(
        theme: ThemeData(platform: platform),
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: PaymentDialog(
          fullScreen: platform == TargetPlatform.android,
          total: 600,
          currency: 'USD',
          rate: '4000',
          defaultType: 'cash',
          tipsEnabled: true,
          types: const [{'id': 'cash', 'name': 'Cash', 'kind': 'cash', 'currency': 'USD'}],
        ),
      ));
      await tester.pumpAndSettle();
      final addTip = find.text('payment_add_tip'.tr);
      await tester.ensureVisible(addTip);
      await tester.tap(addTip);
      await tester.pumpAndSettle();
      final tip = find.byType(InputNumberDialogWidget);
      expect(tip, findsOneWidget);
      final keypad = find.descendant(of: tip, matching: find.byType(NumberPad));
      expect(keypad, platform == TargetPlatform.android ? findsNothing : findsOneWidget);
      final field = find.descendant(of: tip, matching: find.byType(TextField));
      await tester.enterText(field, '1.50');
      await tester.pumpAndSettle();
      await tester.tap(find.text('save'.tr));
      await tester.pumpAndSettle();
      expect(tip, findsNothing);
      expect(find.text('payment_edit_tip'.tr), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Pay & Print returns the receipt selected in payment confirmation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1560, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    PaymentSelection? result;
    await tester.pumpWidget(GetMaterialApp(theme: ThemeData(platform: TargetPlatform.windows), locale: const Locale('en'), translations: PosTranslations(),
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
          theme: ThemeData(platform: TargetPlatform.windows),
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

  for (final (size, platform, fullScreen) in [
    (const Size(390, 844), TargetPlatform.android, true),
    (const Size(844, 390), TargetPlatform.android, false),
    (const Size(1280, 800), TargetPlatform.android, false),
    (const Size(800, 1280), TargetPlatform.iOS, true),
  ]) {
    testWidgets('payment input on $platform at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(GetMaterialApp(
        theme: ThemeData(platform: platform),
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: Scaffold(body: PaymentDialog(
          fullScreen: fullScreen,
          total: 600, currency: 'USD', rate: '4000', defaultType: 'cash',
          types: const [{'id': 'cash', 'name': 'Cash USD', 'kind': 'cash', 'currency': 'USD'}],
        )),
      ));
      await tester.pumpAndSettle();
      final tablet = size.shortestSide >= 600;
      final input = find.byType(TextField);
      expect(tester.widget<TextField>(input).readOnly, tablet);
      expect(find.byType(NumberPad), tablet ? findsOneWidget : findsNothing);
      expect(find.text(r'$5.00'), tablet ? findsOneWidget : findsNothing);
      if (tablet) {
        await tester.ensureVisible(find.byIcon(Icons.clear));
        await tester.tap(find.byIcon(Icons.clear));
        await tester.tap(find.widgetWithText(OutlinedButton, '3'));
        await tester.pump();
        expect(tester.widget<TextField>(input).controller!.text, '3');
      } else {
        await tester.enterText(input, '3.50');
        await tester.pump();
        expect(tester.widget<TextField>(input).controller!.text, '3.50');
      }
      expect(tester.takeException(), isNull);
    });
  }
}
