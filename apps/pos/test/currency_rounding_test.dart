import 'dart:convert';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/pricing.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

const types = <Json>[
  {
    'id': 'cash',
    'kind': 'cash',
    'name': 'Cash USD',
    'currencies': ['USD', 'KHR'],
  },
  {'id': 'card', 'kind': 'card', 'currency': 'USD'},
  {'id': 'qr', 'kind': 'qr', 'currency': 'USD'},
  {'id': 'other', 'kind': 'other', 'currency': 'USD'},
];
Json tender(
  int amount, {
  String id = 'cash',
  String currency = 'USD',
  String entry = 'tender',
}) => {
  'payment_type_id': id,
  'currency': currency,
  'amount_minor': amount,
  'entry_type': entry,
};
int adjustment(int total, List<Json> entries) => currencyRoundingAdjustment(
  entries: entries,
  paymentTypes: types,
  primary: 'KHR',
  rate: '0.00025',
  total: total,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  tearDown(Get.reset);

  test(
    'rounds aggregate foreign cash exactly, including half-way and loss',
    () {
      expect(adjustment(417950, [tender(10449)]), 10);
      expect(adjustment(417970, [tender(10449)]), -10);
      expect(adjustment(417980, [tender(10450)]), 20);
      expect(adjustment(417950, [tender(10000), tender(449)]), 10);
      for (var total = 1; total < 800; total++) {
        final foreign = primaryToSecondary(total, 'KHR', '0.00025');
        if (foreign == 0) continue;
        final entries = [tender(foreign)];
        final delta = adjustment(total, entries);
        expect(delta.abs(), lessThanOrEqualTo(20));
        validateCheckoutPayments(
          entries: entries,
          paymentTypes: types,
          primary: 'KHR',
          rate: '0.00025',
          billTotal: total,
          tip: 0,
          currencyRounding: delta,
          roundingEnabled: true,
        );
      }
    },
  );

  test(
    'does not forgive arbitrary underpayments, mixed money or digital tenders',
    () {
      for (final entries in <List<Json>>[
        [],
        [tender(10448)],
        [tender(10450)],
        [tender(417960, currency: 'KHR')],
        [tender(10448), tender(40, currency: 'KHR')],
        [tender(10450), tender(1, entry: 'change')],
        for (final kind in ['card', 'qr', 'other']) [tender(10449, id: kind)],
      ]) {
        expect(adjustment(417950, entries), 0);
        expect(
          () => validateCheckoutPayments(
            entries: entries,
            paymentTypes: types,
            primary: 'KHR',
            rate: '0.00025',
            billTotal: 417950,
            tip: 0,
            currencyRounding: 10,
            roundingEnabled: true,
          ),
          throwsFormatException,
        );
      }
      for (final (enabled, delta) in [
        (false, 10),
        (true, 11),
        (true, -10),
        (true, 0),
      ]) {
        expect(
          () => validateCheckoutPayments(
            entries: [tender(10449)],
            paymentTypes: types,
            primary: 'KHR',
            rate: '0.00025',
            billTotal: 417950,
            tip: 0,
            currencyRounding: delta,
            roundingEnabled: enabled,
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'tips, changed exchange rates and USD base use exact integer conversions',
    () {
      validateCheckoutPayments(
        entries: [tender(10450)],
        paymentTypes: types,
        primary: 'KHR',
        rate: '0.00025',
        billTotal: 417950,
        tip: 40,
        currencyRounding: 10,
        roundingEnabled: true,
      );
      expect(
        currencyRoundingAdjustment(
          entries: [tender(10449)],
          paymentTypes: types,
          primary: 'KHR',
          rate: '0.00024',
          total: 417950,
        ),
        0,
      );
      expect(
        currencyRoundingAdjustment(
          entries: [tender(417960, currency: 'KHR')],
          paymentTypes: types,
          primary: 'USD',
          rate: '4000',
          total: 10449,
        ),
        0,
      );
      // With an unusual rate, even a rounded riel can change the cent value.
      expect(
        currencyRoundingAdjustment(
          entries: [tender(1, currency: 'KHR')],
          paymentTypes: types,
          primary: 'USD',
          rate: '40',
          total: 2,
        ),
        1,
      );
    },
  );

  for (final (total, delta) in [(417950, 10), (417970, -10)]) {
    test(
      'offline checkout saves invoice, tender and adjustment separately: $delta',
      () async {
        ReceiptData? printed;
        final register = await ReceiptTestRegister.create((data, _, _) async {
          printed = data.single;
        });
        addTearDown(register.database.close);
        final context = register.snapshot.value!['context'] as Map;
        (context['capabilities'] as Map)['currency_rounding'] = true;
        context['business'] = {
          ...jsonObject(context['business']),
          'currency': 'KHR',
          'secondary_currency': 'USD',
          'secondary_exchange_rate': '0.000250000000000000000000000000000000001',
        };
        (context['profile'] as Map)['config'] = {
          ...jsonObject(context['profile']['config']),
          'tax_mode': 'disabled',
          'tax_rate_bps': 0,
          'currency_rounding_enabled': true,
        };
        final product =
            register.snapshot.value!['catalog']['products'][0] as Map;
        product['price_minor'] = total;
        await register.database.saveSnapshot('front', register.snapshot.value!);
        register.sales.add(CartLine(jsonObject(product)));
        expect(register.sales.paymentRounding([tender(10449)]), delta);
        final result = await register.sales.checkout([tender(10449)]);
        expect(register.errors, isEmpty);
        expect(result, isNotNull);
        final saved =
            (await register.database.select(register.database.localSales).get())
                .single;
        final request = jsonDecode(saved.request) as Map;
        expect(saved.total, total);
        expect(request['currency_rounding_minor'], delta);
        expect(request['currency_rounding_rule'], currencyRoundingRule);
        expect(request['exchange_rate'], '0.000250000000000000000000000000000000001');
        expect(printed!.exchangeRate, request['exchange_rate']);
        expect(request['payments'], [tender(10449)]);
        expect(printed!.sale['total_minor'], total);
        expect(printed!.sale['currency_rounding_minor'], delta);
        expect(printed!.sale['payable_minor'], 417960);
        expect(
          ReceiptData.completed(saved, register.context).sale['payable_minor'],
          417960,
        );
        final rendered = await ReceiptRenderer().render(
          data: printed!,
          layout: const PosReceiptSettings().template.layout,
          printer: const PrinterGeometry(dpi: 203, widthDots: 576),
        );
        try {
          expect(
            rendered.records.any(
              (row) => row.text.contains('Currency rounding'),
            ),
            isTrue,
          );
          expect(
            rendered.records.any(
              (row) => row.text.contains('417,960'),
            ),
            isTrue,
          );
        } finally {
          rendered.dispose();
        }
      },
    );

    testWidgets(
      'payment dialog settles $delta without offering change or extra payment',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1560, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        PaymentSelection? result;
        await tester.pumpWidget(
          GetMaterialApp(
            locale: const Locale('en'),
            translations: PosTranslations(),
            theme: ThemeData(platform: TargetPlatform.windows),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: TextButton(
                  child: const Text('Open'),
                  onPressed: () async {
                    result = await showDialog<PaymentSelection>(
                      context: ctx,
                      builder: (_) => PaymentDialog(
                        total: total,
                        currency: 'KHR',
                        rate: '0.00025',
                        defaultType: 'cash',
                        currencyRoundingEnabled: true,
                        types: [
                          {
                            ...types.first,
                            'currencies': ['USD'],
                          },
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'Cash USD').first);
        await tester.pumpAndSettle();
        expect(find.text('1 USD = 4,000 KHR'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('payment-currency-rounding')),
          findsOneWidget,
        );
        expect(find.text('Tip from change'), findsNothing);
        await tester.tap(find.text('Pay').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(result?.entries.length, 1);
        expect(result?.entries.single['amount_minor'], 10449);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
