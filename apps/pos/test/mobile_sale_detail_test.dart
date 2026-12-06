import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sale_list/widgets/sale_detail_dialog_widget.dart';
import 'package:emenu_pos/features/sales/sale/sale_history_entry.dart';
import 'package:emenu_pos/features/sales/sale/widgets/view_temp_bill_dialog_widget.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/shared/detail_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'register_authority_test.dart' as fixture;

void main() {
  setUpAll(tz.initializeTimeZones);

  testWidgets('paid sale corrections are in the menu beside Reprint', (
    tester,
  ) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    final register = RegisterController(db);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      Get.reset();
      await tester.runAsync(db.close);
    });
    await tester.runAsync(() async {
      await fixture.prepare(db);
      final snapshot = fixture.snapshot('morning');
      snapshot['context']['capabilities']['reopen_paid_sale'] = true;
      register
        ..snapshot.value = snapshot
        ..installation.value = await db.installation()
        ..operator.value = await db.operatorById('owner')
        ..online.value = true;
    });
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final paid = {
      ...register.operatingContext,
      'id': 'paid-sale',
      'profile_id': fixture.profileId,
      'status': 'paid',
      'currency': 'USD',
      'total_minor': 600,
    };
    final sale = LocalSale(
      id: 'paid-sale',
      profileId: fixture.profileId,
      operatorId: 'owner',
      createdAt: fixture.overnight,
      total: 600,
      currency: 'USD',
      request: '{}',
      settlement: jsonEncode(paid),
    );
    for (final (hosted, size) in [
      (false, const Size(340, 780)),
      (true, const Size(1280, 800)),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDetailDialog(
                  context,
                  (_) => SaleDetailDialogWidget(
                    entry: SaleHistoryEntry(
                      id: sale.id,
                      status: SaleHistoryStatus.closed,
                      activity: sale.createdAt,
                      currency: sale.currency,
                      amount: sale.total,
                      quantity: 1,
                      data: paid,
                      sale: hosted ? null : sale,
                      serverOnly: hosted,
                    ),
                    service: register.sales,
                    operatorId: sale.operatorId,
                    timeZone: tz.UTC,
                    isCurrent: () => true,
                    afterChange: () {},
                    loadServer: hosted ? () async => paid : null,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final more = find.byIcon(Icons.more_horiz);
      final reprint = find.widgetWithText(FilledButton, 'Reprint');
      final menuCenter = tester.getCenter(more);
      final reprintBounds = tester.getRect(reprint);
      expect(menuCenter.dy, closeTo(reprintBounds.center.dy, 1));
      expect(menuCenter.dx, greaterThan(reprintBounds.right));
      expect(find.text('Reopen Order'), findsNothing);
      expect(find.text('Reverse sale'), findsNothing);

      for (final action in ['Reopen Order', 'Reverse sale']) {
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(find.text('Reopen Order'), findsOneWidget);
        expect(find.text('Reverse sale'), findsOneWidget);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect((dialog.title as Text).data, action);
        await tester.tap(find.text('Back'));
        await tester.pumpAndSettle();
      }

      register.online.value = false;
      await tester.pumpAndSettle();
      expect(more, findsNothing);
      expect(reprint, findsOneWidget);
      register.online.value = true;
      await tester.tap(
        hosted ? find.byIcon(Icons.close) : find.byType(BackButton),
      );
      await tester.pumpAndSettle();
    }
  });

  for (final (size, platform, fullScreen) in [
    (const Size(390, 844), TargetPlatform.android, true),
    (const Size(844, 390), TargetPlatform.iOS, true),
    (const Size(1280, 800), TargetPlatform.android, false),
    (const Size(1280, 800), TargetPlatform.windows, false),
  ]) {
    testWidgets('sale and temporary details on $platform at $size', (
      tester,
    ) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      await fixture.prepare(db);
      final register = RegisterController(db)
        ..snapshot.value = fixture.snapshot('morning')
        ..installation.value = await db.installation()
        ..operator.value = await db.operatorById('owner');
      SaleBinding(register).dependencies();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        Get.reset();
        await tester.runAsync(db.close);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final temporary in [false, true]) {
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData(platform: platform),
            translations: PosTranslations(),
            locale: const Locale('en'),
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDetailDialog(
                    context,
                    (_) => temporary
                        ? ViewTempBillDialogWidget(service: register.sales)
                        : SaleDetailDialogWidget(
                            entry: SaleHistoryEntry(
                              id: 'bill',
                              status: SaleHistoryStatus.hold,
                              activity: DateTime.utc(2026, 11, 12),
                              currency: 'USD',
                              amount: 600,
                              quantity: 2,
                              data: const {
                                'currency': 'USD',
                                'lines': [
                                  {
                                    'product_name':
                                        'Hot and spicy pork spare ribs',
                                    'quantity': 2,
                                    'unit_price_minor': 350,
                                    'discount_minor': 100,
                                    'total_minor': 600,
                                    'note': 'Extra spicy',
                                  },
                                ],
                                'total_minor': 600,
                              },
                            ),
                            service: register.sales,
                            operatorId: 'owner',
                            timeZone: tz.getLocation('Asia/Phnom_Penh'),
                            isCurrent: () => true,
                            afterChange: () {},
                          ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), fullScreen ? findsNothing : findsOneWidget);
        if (!temporary) {
          expect(
            find.widgetWithText(TextButton, 'Close'),
            fullScreen ? findsNothing : findsOneWidget,
          );
          if (fullScreen) {
            expect(find.text('Hot and spicy pork spare ribs'), findsOneWidget);
            expect(find.text(r'2 × $3.50'), findsOneWidget);
            expect(find.text('Extra spicy'), findsOneWidget);
            expect(find.text(r'Discount · $1.00'), findsOneWidget);
            expect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is SingleChildScrollView &&
                    widget.scrollDirection == Axis.horizontal,
              ),
              findsNothing,
            );
          } else {
            expect(find.text('Description'), findsOneWidget);
          }
        }
        if (fullScreen) {
          expect(find.byType(AppBar), findsOneWidget);
          final page = find
              .ancestor(
                of: find.byType(AppBar),
                matching: find.byType(Scaffold),
              )
              .first;
          expect(tester.getSize(page), size);
          await tester.tap(find.byType(BackButton));
        } else {
          await tester.tap(find.byIcon(Icons.close));
        }
        await tester.pumpAndSettle();
        expect(find.byType(DetailDialog), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
