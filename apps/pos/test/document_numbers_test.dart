import 'package:emenu_pos/core/document_numbers.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/sale_reference.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

class _SeriesApi extends PosApi {
  _SeriesApi() : super('https://pos.example.test');
  final reservations = <Json>[];

  @override
  Future<Json> request(
    String path, {
    String method = 'GET',
    String? token,
    String? commandId,
    Json? body,
    Map<String, String>? query,
  }) async {
    final request = body!;
    reservations.add(request);
    final date = (request['business_date'] as String).replaceAll('-', '');
    final kind = request['kind'] as String;
    final prefix = switch (kind) {
      'working_day' => 'WD-${date.substring(0, 4)}-',
      'cashier_shift' => 'SH-$date-',
      _ => 'INV-',
    };
    return {
      'range': {
        'id': request['request_id'],
        'series_id': request['series_id'],
        'kind': kind,
        'period': kind == 'working_day' ? date.substring(0, 4) : '',
        'prefix': prefix,
        'digits': 4,
        'first_value': 1,
        'last_value': 128,
      },
    };
  }
}

Json _definition(String id, String pattern, String reset) => {
  'id': id,
  'pattern': pattern,
  'reset': reset,
  'revision': 1,
  'digits': 4,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  for (final mode in ['print_bill', 'close_order']) {
    test('Submit, request and pay using $mode series', () async {
      final printed = <String>[];
      final register = await ReceiptTestRegister.create((bills, _, _) async {
        printed.add(bills.single.value['bill']['number'] as String);
      });
      addTearDown(register.database.close);
      final context = register.snapshot.value!['context'] as Json;
      context['profile']['config']['sale_document_number_on'] = mode;
      context['profile']['config']['sale_series_id'] = 'sales';
      context['local_date'] = '2026-11-27';
      context['document_numbering'] = {
        'revision': 3,
        'series': {'sale': _definition('sales', 'INV-', 'continues')},
      };
      await register.database.saveSnapshot('front', register.snapshot.value!);
      await refreshDocumentRanges(
        register.database,
        _SeriesApi(),
        'token',
        context,
        storeOperations: true,
      );
      register.addSampleSale();
      final total = register.sales.cartTotal;
      expect(
        await register.sales.submitOrder(),
        true,
        reason: '${register.errors}',
      );
      final submitted = await register.requestedBill();
      expect(
        jsonObjectFromString(submitted.payload)['document_number'],
        isNull,
      );
      register.sales.resumeBill(submitted);
      expect(
        await register.sales.printBill(),
        true,
        reason: '${register.errors}',
      );
      final bill = await register.requestedBill();
      expect(
        printed.single,
        mode == 'print_bill'
            ? 'INV-0001'
            : '#${bill.id.split('-').last.toUpperCase()}',
      );
      register.sales.resumeBill(bill);
      expect(
        await register.sales.checkout([
          {
            'payment_type_id': 'cash',
            'currency': 'USD',
            'amount_minor': total,
            'entry_type': 'tender',
          },
        ]),
        isNotNull,
        reason: '${register.errors}',
      );
      expect(printed.last, 'INV-0001');
      expect(
        (await register.database
                .customSelect('SELECT next_value FROM document_ranges')
                .getSingle())
            .read<int>('next_value'),
        2,
      );
    });
  }
  test(
    'Working day and shift ranges respect bound series, reset and prefix',
    () async {
      final register = await ReceiptTestRegister.create((_, _, _) async {});
      addTearDown(register.database.close);
      final api = _SeriesApi();
      final context = register.snapshot.value!['context'] as Json;
      context['local_date'] = '2026-11-27';
      context['profile']['config'].addAll({
        'working_day_enabled': true,
        'cashier_shift_enabled': true,
        'working_day_series_id': 'wd',
        'cashier_shift_series_id': 'sh',
      });
      final series = {
        'working_day': _definition('wd', 'WD-{YYYY}-', 'yearly'),
        'cashier_shift': _definition('sh', 'SH-{YYYY}{MM}{DD}-', 'continues'),
      };
      context['document_numbering'] = {'revision': 8, 'series': series};
      Future<void> refresh() => refreshDocumentRanges(
        register.database,
        api,
        'token',
        context,
        storeOperations: true,
      );
      await refresh();
      Future<String> issue(String kind, String date) async =>
          (await issueDocumentNumber(
                register.database,
                context,
                kind,
                date,
              ))['document_number']
              as String;
      expect(await issue('working_day', '2026-12-31'), 'WD-2026-0001');
      expect(await issue('working_day', '2027-01-01'), 'WD-2027-0001');
      expect(await issue('cashier_shift', '2026-11-28'), 'SH-20261128-0001');
      final count = api.reservations.length;
      context['document_numbering']['revision'] = 9;
      await refresh();
      expect(api.reservations.length, count);
      series['working_day'] = _definition(
        'replacement',
        'WD-{YYYY}-',
        'yearly',
      );
      context['profile']['config']['working_day_series_id'] = 'replacement';
      await expectLater(
        issue('working_day', '2026-11-27'),
        throwsA(isA<PosApiError>()),
      );
      await refresh();
      expect(api.reservations.last['series_id'], 'replacement');
      expect(await issue('working_day', '2026-11-27'), 'WD-2026-0001');
    },
  );
  test('Printed UUID reference uses the last eight digits until numbered', () {
    const id = 'possale_12345678-abcd-4567-9abc-9876195a88bc';
    expect(displaySaleReference(id, null), '#195A88BC');
    expect(displaySaleReference(id, 'INV-123'), 'INV-123');
  });
}
