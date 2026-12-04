import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/submitted_draft_fixture.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  for (final destination in ['empty table', 'existing bill', 'new bill']) {
    testWidgets('reuse submitted device items on $destination', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(450, 950);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final register = (await tester.runAsync(submittedDraftRegister))!;
      final sales = register.sales;
      final original = register.heldBills.single;
      addTearDown(Get.reset);
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> waitFor(bool Function() ready) async {
        for (var attempt = 0; !ready() && attempt < 60; attempt++) {
          await tester.pump(const Duration(milliseconds: 25));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(ready(), isTrue);
        await tester.pumpAndSettle();
      }

      final empty = destination == 'empty table';
      await tester.tap(find.text(empty ? 'U04' : 'U03').first);
      final use = find.widgetWithText(FilledButton, 'Use selected items');
      await waitFor(() => use.evaluate().isNotEmpty);
      expect(find.byType(CheckboxListTile), findsNWidgets(4));
      expect(tester.widget<FilledButton>(use).onPressed, isNotNull);
      expect(find.textContaining('There are no unsaved items'), findsNothing);
      if (empty) {
        await tester.tap(find.text('1 × Tip'));
        await tester.pumpAndSettle();
      }
      await tester.tap(use);
      if (!empty) {
        await tester.pumpAndSettle();
        expect(
          find.text('Which bill should receive these items?'),
          findsOneWidget,
        );
        await tester.tap(
          find.text(
            destination == 'new bill' ? 'New bill' : 'Add to the selected bill',
          ),
        );
      }
      await waitFor(() => sales.activeBillId != 'closed');
      final existing = destination == 'existing bill';
      final table = empty ? 'empty' : 'occupied';
      expect(sales.tableId.value, table);
      expect(sales.activeBillId, existing ? 'current' : null);
      expect(sales.isStartingAdditionalTableBill, destination == 'new bill');
      expect(sales.cart.length, empty ? 3 : 4);
      expect(
        sales.cart.where((line) => line.product['id'] == 'Bloody Margarita'),
        hasLength(1),
      );
      expect(
        sales.cart.where((line) => line.submitted),
        hasLength(existing ? 1 : 0),
      );
      expect(
        sales.cart.where((line) => line.product['id'] == 'Tip'),
        hasLength(empty ? 0 : 1),
      );
      expect(sales.cart.last.portion?['label'], 'Minute');
      expect(sales.cart.last.order['line_key'], isNull);
      final draft = (await tester.runAsync(
        () => register.database.cartDraft('owner', 'front'),
      ))!;
      expect(jsonObjectFromString(draft.payload)['table_id'], table);
      expect(
        await tester.runAsync(
          () => register.database.heldBill('front', 'current'),
        ),
        original,
      );
      expect(register.errors, isEmpty);
      var finished = false;
      final saved = () async {
        final ok = await sales.holdCart();
        final held = await register.database
            .watchHeldBills(profileId: 'front')
            .first;
        return (ok, held);
      }().whenComplete(() => finished = true);
      await waitFor(() => finished);
      final (ok, held) = await saved;
      expect(ok, isTrue, reason: register.errors.toString());
      final recovered = held.singleWhere(
        (bill) =>
            jsonRows(jsonObjectFromString(bill.payload)['lines'])
                .any((row) => row['product']['id'] == 'Pepsi'),
      );
      expect(recovered.id == original.id, existing);
      expect(
        jsonRows(jsonObjectFromString(recovered.payload)['lines']),
        hasLength(empty ? 3 : 4),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      var closed = false;
      final close = register.database.close().then((_) => closed = true);
      await waitFor(() => closed);
      await close;
    });
  }
}
