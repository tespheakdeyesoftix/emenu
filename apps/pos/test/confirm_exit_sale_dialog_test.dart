import 'package:emenu_pos/features/sales/sale/widgets/confirm_exit_sale_dialog_widget.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  for (final switching in [false, true]) {
    testWidgets(
      'sale choices fit a small screen with switchingBill=$switching',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 520);
        addTearDown(tester.view.reset);
        addTearDown(Get.reset);
        await tester.pumpWidget(
          GetMaterialApp(
            locale: Locale(switching ? 'km' : 'en'),
            translations: PosTranslations(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 520),
                textScaler: TextScaler.linear(1.5),
              ),
              child: ConfirmExitSaleDialogWidget(
                canSubmit: !switching,
                switchingBill: switching,
              ),
            ),
          ),
        );
        final dialog = find.byType(ConfirmExitSaleDialogWidget);
        final column = find.descendant(
          of: dialog,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Column &&
                w.children.any((child) => child is OutlinedButton),
          ),
        );
        final content = tester.getRect(column);
        var previousBottom = content.top;
        for (final (title, hint) in [
          ('exit_hold_order', 'exit_hold_description'),
          ('exit_submit_order', 'exit_submit_description'),
          (
            switching ? 'cancel' : 'exit_continue',
            switching ? 'switch_bill_cancel_description' : 'exit_sale_message',
          ),
        ]) {
          final button = find.ancestor(
            of: find.text(title.tr),
            matching: find.bySubtype<ButtonStyleButton>(),
          );
          final rect = tester.getRect(button);
          expect(rect.left, content.left);
          expect(rect.right, content.right);
          if (title != 'exit_hold_order')
            expect(rect.top - previousBottom, greaterThanOrEqualTo(12));
          previousBottom = rect.bottom;
          final description = find.descendant(
            of: button,
            matching: find.text(hint.tr),
          );
          expect(
            tester.getTopLeft(description).dy,
            greaterThan(tester.getBottomLeft(find.text(title.tr)).dy),
          );
        }
        final last = find.text((switching ? 'cancel' : 'exit_continue').tr);
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        expect(last.hitTestable(), findsOneWidget);
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).enabled,
          !switching,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
