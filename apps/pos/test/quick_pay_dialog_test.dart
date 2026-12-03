import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:emenu_pos/features/sales/sale/widgets/quick_pay_dialog.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Noto Sans Khmer')
      ..addFont(rootBundle.load('assets/fonts/NotoSansKhmer.ttf'));
    await font.load();
  });
  tearDown(Get.reset);

  for (final (screen, width, language) in [
    ('phone', 390.0, 'en'),
    ('desktop', 920.0, 'en'),
    ('small phone', 320.0, 'km'),
  ]) {
    testWidgets(
      'Quick Pay on $screen in $language keeps receipt and payment choices accessible',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 680);
        addTearDown(tester.view.reset);
        const templates = [
          PosReceiptSettings(templateName: 'Receipt EN'),
          PosReceiptSettings(templateName: 'Receipt KH'),
        ];
        var selected = templates.first;
        bool? result;
        await tester.pumpWidget(
          GetMaterialApp(
            locale: Locale(language),
            translations: PosTranslations(),
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await showDialog<bool>(
                      context: context,
                      builder: (_) => QuickPayDialog(
                        amount: r'$7.50',
                        method: 'Cash USD',
                        selected: selected,
                        templates: templates,
                        onTemplateChanged: (value) => selected = value,
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.text(r'$7.50'), findsOneWidget);
        expect(find.text('Cash USD'), findsOneWidget);
        final pay = find.widgetWithText(
          OutlinedButton,
          'payment_pay_without_print'.tr,
        );
        final payAndPrint = find.widgetWithText(
          FilledButton,
          'payment_pay_and_print'.tr,
        );
        final cancel = find.widgetWithText(TextButton, 'cancel'.tr);
        final primary = tester.getRect(payAndPrint);
        final secondary = tester.getRect(pay);
        if (screen == 'desktop') {
          expect(primary.center.dy, secondary.center.dy);
          expect(primary.left, greaterThan(secondary.right));
        } else {
          expect(primary.bottom, lessThan(secondary.top));
          expect(primary.width, secondary.width);
          expect(tester.getRect(cancel).width, primary.width);
          expect(tester.getRect(cancel).top, greaterThan(secondary.bottom));
        }
        await tester.tap(find.text('Receipt EN').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Receipt KH').last);
        await tester.pumpAndSettle();
        expect(selected, templates.last);
        await tester.tap(pay);
        await tester.pumpAndSettle();
        expect(result, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
