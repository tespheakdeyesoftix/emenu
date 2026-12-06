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
    await tester.tap(find.text('Pay & Print'));
    await tester.pumpAndSettle();
    final picker = find.ancestor(of: find.text('Select a payment method'), matching: find.byType(Dialog));
    await tester.tap(find.descendant(of: picker, matching: find.text('Cash USD')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receipt KH'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receipt EN').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(result?.printReceipt, true);
    expect(result?.entries.single['amount_minor'], 600);
    expect(result?.receiptTemplate?['template_name'], 'Receipt EN');
    expect(result?.receiptTemplate?['product_language'], 'en');
  });

  for (final partial in [false, true]) {
    testWidgets('phone picker collects the exact balance, partial=$partial', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      PaymentSelection? result;
      await tester.pumpWidget(GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: Builder(builder: (ctx) => Scaffold(body: TextButton(
          child: const Text('Open'),
          onPressed: () async {
            result = await Navigator.of(ctx).push<PaymentSelection>(MaterialPageRoute(
              builder: (_) => const PaymentDialog(
                total: 1475, fullScreen: true, currency: 'USD', rate: '4000', defaultType: 'cash',
                customers: [
                  {'id': 'member', 'name': 'Member'},
                  {'id': 'walkin_test', 'name': 'Walk-in'},
                ],
                types: [
                  {'id': 'cash', 'name': 'Cash USD', 'kind': 'cash', 'currency': 'USD'},
                  {'id': 'qr', 'name': 'QR Riel', 'kind': 'qr', 'currency': 'KHR'},
                  {'id': 'account', 'name': 'On Account', 'kind': 'account', 'currency': 'USD', 'require_customer': true},
                ],
              ),
            ));
          },
        ))),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '5.00');
      if (partial) {
        await tester.tap(find.widgetWithText(OutlinedButton, 'Cash USD'));
        await tester.pumpAndSettle();
      }
      final pay = find.text('Pay');
      await tester.ensureVisible(pay);
      await tester.tap(pay);
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      Finder inSheet(String text) => find.descendant(of: sheet, matching: find.text(text));
      expect(inSheet('Select a payment method'), findsOneWidget);
      expect(inSheet(partial ? r'Choose how to pay the remaining $9.75.' : r'Choose how to pay the remaining $14.75.'), findsOneWidget);
      final account = find.ancestor(of: inSheet('On Account'), matching: find.byType(OutlinedButton));
      expect(tester.widget<OutlinedButton>(account).enabled, isTrue);
      await tester.tap(account);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Assign now'));
      await tester.pumpAndSettle();
      expect(inSheet('Member'), findsOneWidget);
      expect(inSheet('Walk-in'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.byType(PaymentDialog), findsOneWidget);
      await tester.tap(pay);
      await tester.pumpAndSettle();
      await tester.tap(inSheet(partial ? 'QR Riel' : 'On Account'));
      await tester.pumpAndSettle();
      if (!partial) {
        await tester.tap(find.text('Assign now'));
        await tester.pumpAndSettle();
        await tester.tap(inSheet('Member'));
        await tester.pumpAndSettle();
      }
      expect(result, isNull);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(result!.printReceipt, isFalse);
      expect(result!.entries.length, partial ? 2 : 1);
      if (partial) expect(result!.entries.first['amount_minor'], 500);
      expect(result!.assignedCustomerId, partial ? isNull : 'member');
      expect(result!.entries.last['payment_type_id'], partial ? 'qr' : 'account');
      expect(result!.entries.last['amount_minor'], partial ? 39000 : 1475);
    });
  }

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
      final pay = find.widgetWithText(OutlinedButton, 'Pay');
      final payAndPrint = find.widgetWithText(FilledButton, 'Pay & Print');
      expect(tester.getRect(pay).right, lessThan(tester.getRect(payAndPrint).left));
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
