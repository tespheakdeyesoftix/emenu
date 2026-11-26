import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/pricing.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_item_row.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_summary.dart';
import 'package:emenu_pos/features/sales/sale/widgets/split_bill_dialog_widget.dart';
import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/features/sales/sale/widgets/receipt_dialog.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_bills_dialog.dart';
import 'package:emenu_pos/global.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:emenu_pos/ui/shift_reports_view.dart';
import 'package:emenu_pos/features/shifts/sale_products_summary.dart';
import 'package:emenu_pos/features/shifts/thermal_report_paper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

const savePreviews = bool.fromEnvironment('CURRENCY_PREVIEWS');

Future<void> preview(WidgetTester tester, GlobalKey key, String name) async {
  if (!savePreviews) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/currency-previews/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Noto Sans Khmer');
    font.addFont(rootBundle.load('assets/fonts/NotoSansKhmer.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  tearDown(() {
    CurrencyFormatting.configure(null);
    Get.reset();
  });

  for (final currency in ['USD', 'KHR']) {
    testWidgets('large payment respects backend precision in $currency', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      CurrencyFormatting.configure({
        'currency': currency,
        'currency_precision': {'USD': 3, 'KHR': 2},
      });
      final key = GlobalKey();
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: RepaintBoundary(
            key: key,
            child: Scaffold(
              body: PaymentDialog(
                total: maxPosAmount,
                currency: currency,
                rate: currency == 'USD' ? '4000' : '0.00025',
                defaultType: 'cash',
                types: [
                  {
                    'id': 'cash',
                    'name': 'Cash $currency',
                    'kind': 'cash',
                    'currency': currency,
                  },
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final method = find.widgetWithText(OutlinedButton, 'Cash $currency');
      await tester.ensureVisible(method);
      await tester.tap(method);
      await tester.pumpAndSettle();
      final entry = find.byIcon(Icons.delete_outline_rounded);
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      expect(find.text(maxPosAmount.toMinorCurrency(currency)), findsWidgets);
      for (final element
          in find.text(maxPosAmount.toMinorCurrency(currency)).evaluate()) {
        final paragraph = element.findRenderObject()! as RenderParagraph;
        final lines = paragraph
            .getBoxesForSelection(
              TextSelection(
                baseOffset: 0,
                extentOffset: maxPosAmount.toMinorCurrency(currency).length,
              ),
              boxHeightStyle: ui.BoxHeightStyle.max,
            )
            .map((box) => box.top)
            .toSet();
        expect(
          lines.length,
          1,
          reason: 'Monetary amounts must not split their digits across lines',
        );
      }
      expect(tester.takeException(), isNull);
      await preview(tester, key, 'payment-precision-$currency');
    });

    for (final language in ['en', 'km']) {
      for (final width in [390.0, 1560.0]) {
        final scenario = '$currency-$language-${width.toInt()}';
        final total = currency == 'USD' ? 9000000 : 360000000;
        final formatted = currency == 'USD' ? r'$90,000.00' : '360,000,000 ៛';
        final secondary = currency == 'USD' ? 'KHR' : 'USD';
        final secondaryText = currency == 'USD'
            ? '360,000,000 ៛'
            : r'$90,000.00';
        final key = GlobalKey();
        final product = {
          'id': 'coffee',
          'name': 'Coffee',
          'name_km': 'កាហ្វេ',
          'price_minor': total,
        };

        Future<void> mount(WidgetTester tester, Widget child) async {
          await tester.binding.setSurfaceSize(Size(width, 900));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          CurrencyFormatting.configure({
            'currency': currency,
            'secondary_currency': secondary,
            'currency_precision': {'USD': 2, 'KHR': 0},
          });
          await tester.pumpWidget(
            GetMaterialApp(
              theme: AppTheme.light,
              locale: Locale(language),
              translations: PosTranslations(),
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              supportedLocales: const [Locale('en'), Locale('km')],
              home: RepaintBoundary(
                key: key,
                child: Scaffold(body: child),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        testWidgets('cart amounts and discounts fit $scenario', (tester) async {
          final line = CartLine(product);
          await mount(
            tester,
            Center(
              child: SizedBox(
                width: 390,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CartItemRow(
                      line: line,
                      statusColor: Colors.black,
                      amountAfterDiscount: total,
                      discountAmount: 0,
                      currency: currency,
                      selected: false,
                      onSelect: () {},
                      onQuantity: null,
                      onEditQuantity: null,
                    ),
                    CartSummary(
                      amounts: BillTotals(
                        gross: total,
                        subtotal: total,
                        discount: total ~/ 10,
                        tax1: total ~/ 20,
                        tax2: 0,
                        tax3: 0,
                        total: total - total ~/ 20,
                      ),
                      taxRule: null,
                      currency: currency,
                      needsDiscountReview: false,
                      billDiscount: null,
                      billDiscountAmount: 0,
                    ),
                  ],
                ),
              ),
            ),
          );
          expect(find.text(formatted), findsWidgets);
          expect(
            find.text((-total ~/ 10).toMinorCurrency(currency)),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await preview(tester, key, 'cart-$scenario');
        });

        testWidgets('split bill amounts fit $scenario', (tester) async {
          await mount(
            tester,
            SplitBillDialogWidget(
              lines: [CartLine(product)],
              config: const {'tax_mode': 'disabled'},
              discount: null,
              currency: currency,
              originalTotal: total,
            ),
          );
          expect(find.textContaining(formatted), findsWidgets);
          expect(tester.takeException(), isNull);
          await preview(tester, key, 'split-$scenario');
        });

        testWidgets('shift report and printed amounts fit $scenario', (
          tester,
        ) async {
          final data = {
            'base_currency': currency,
            'sales': [
              {
                'currency': currency,
                'amount_minor': total,
                'paid_bills': 1,
                'subtotal_minor': total,
                'billed_minor': total,
                'refunds_minor': 0,
                'discount_minor': 0,
                'tax_minor': 0,
              },
            ],
            'payments': [
              {
                'currency': currency,
                'payment_type_name': 'Cash $currency',
                'amount_minor': total,
              },
              {
                'currency': secondary,
                'payment_type_name': 'Cash $secondary',
                'amount_minor': currency == 'USD' ? 360000000 : 9000000,
              },
            ],
            'product_rows': [
              {
                ...product,
                'currency': currency,
                'quantity_units': 1000,
                'subtotal_minor': total,
              },
            ],
          };
          await mount(
            tester,
            SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ShiftActivity(
                  data,
                  business: {
                    'currency': currency,
                    'secondary_exchange_rate': currency == 'USD'
                        ? '4000'
                        : '0.00025',
                  },
                ),
              ),
            ),
          );
          expect(find.text(formatted), findsWidgets);
          expect(find.text(secondaryText), findsWidgets);
          expect(tester.takeException(), isNull);
          final printed = saleProductsSummary(data, currency);
          expect(printed.map((line) => line.amount), contains(formatted));
          final pages = ThermalReportPage.paginate(
            printed,
            identifier: 'currency',
          );
          expect(pages, isNotEmpty);
          expect(
            pages.every((page) => page.height.isFinite && page.height > 0),
            isTrue,
          );
          await preview(tester, key, 'report-$scenario');
        });

        testWidgets('payment currencies and entry fit $scenario', (
          tester,
        ) async {
          await mount(
            tester,
            PaymentDialog(
              total: total,
              currency: currency,
              rate: currency == 'USD' ? '4000' : '0.00025',
              defaultType: 'cash',
              tipsEnabled: true,
              types: [
                {
                  'id': 'cash',
                  'name': 'Cash $currency',
                  'kind': 'cash',
                  'currency': currency,
                },
              ],
            ),
          );
          expect(find.text('$formatted | $secondaryText'), findsNWidgets(2));
          expect(tester.takeException(), isNull);
          final method = find.widgetWithText(OutlinedButton, 'Cash $currency');
          await tester.ensureVisible(method);
          await tester.tap(method);
          await tester.pumpAndSettle();
          expect(find.text(formatted), findsWidgets);
          expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
          await tester.ensureVisible(find.byIcon(Icons.delete_outline_rounded));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await preview(tester, key, 'payment-$scenario');
        });

        testWidgets('table bill amount fits $scenario', (tester) async {
          await mount(
            tester,
            TableBillsDialog(
              tableName: 'Table 01',
              currency: currency,
              configuredColors: const {},
              hasDraft: false,
              canCreateBill: true,
              bills: [
                (
                  id: 'bill',
                  status: 'submitted',
                  openedAt: null,
                  updatedAt: null,
                  canResume: true,
                  data: {
                    'total_minor': total,
                    'currency': currency,
                    'customer_name': 'Walk-in',
                  },
                ),
              ],
            ),
          );
          expect(find.text(formatted), findsOneWidget);
          expect(tester.takeException(), isNull);
          await preview(tester, key, 'table-$scenario');
        });

        testWidgets('receipt currencies fit both paper sizes $scenario', (
          tester,
        ) async {
          await mount(
            tester,
            ReceiptDialog(
              sale: LocalSale(
                id: 'currency-receipt',
                profileId: 'register',
                operatorId: 'cashier',
                createdAt: DateTime.utc(2026, 11, 25),
                total: total,
                currency: currency,
                request: jsonEncode({
                  'receipt': {
                    'business_name': 'Currency preview',
                    'payment_type_names': {'cash': 'Cash'},
                  },
                  'quote': [
                    {
                      'quantity': 1,
                      'name_en': 'Coffee',
                      'name_km': 'កាហ្វេ',
                      'total_minor': total,
                      'tax_minor': 0,
                    },
                  ],
                  'payments': [
                    {
                      'payment_type_id': 'cash',
                      'entry_type': 'tender',
                      'currency': secondary,
                      'amount_minor': currency == 'USD' ? 360000000 : 9000000,
                    },
                  ],
                }),
              ),
              syncStatus: 'pending',
              recordPrint: (_) async {},
            ),
          );
          expect(find.text(formatted), findsNWidgets(2));
          expect(find.text(secondaryText), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('80 mm'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('58 mm').last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await preview(tester, key, 'receipt-$scenario');
        });
      }
    }
  }
}
