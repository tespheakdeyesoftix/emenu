import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/sales/sale/sale_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  for (final mode in [
    'ok',
    'old server',
    'missing adjustment',
    'wrong rule',
    'disabled policy',
  ]) {
    test('rounding sync $mode preserves the saved settlement', () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      const payments = [
        {
          'payment_type_id': 'cash',
          'currency': 'USD',
          'amount_minor': 10449,
          'entry_type': 'tender',
        },
      ];
      await db.queueSale(
        id: 'local',
        profileId: 'profile',
        operatorId: 'owner',
        total: 417950,
        currency: 'KHR',
        request: {
          'draft': {'lines': []},
          'quote': [],
          'payments': payments,
          'exchange_rate': '0.00025',
          'currency_rounding_minor': 10,
          'currency_rounding_rule': 'cash_secondary_v1',
        },
      );
      final mutations = <String>[];
      final api = PosApi(
        'https://example.test',
        client: MockClient((request) async {
          Object result;
          if (request.url.path.endsWith('/context')) {
            result = {
              'profile': {'id': 'profile'},
              'operator': {'id': 'owner'},
              'capabilities': {
                'sale_context_guard': true,
                'currency_rounding': mode != 'old server',
              },
            };
          } else {
            mutations.add(request.url.path);
            if (request.url.path.endsWith('/checkout')) {
              final sent = jsonDecode(request.body) as Map;
              expect(sent['currency_rounding_minor'], 10);
              expect(sent['currency_rounding_rule'], 'cash_secondary_v1');
              expect(sent['payments'], payments);
              if (mode == 'disabled policy') {
                return http.Response(
                  jsonEncode({
                    'code': 'INVALID_CURRENCY_ROUNDING',
                    'error': 'Disabled',
                  }),
                  409,
                );
              }
              result = {
                'id': 'server',
                'status': 'paid',
                'tip_minor': 0,
                'currency_rounding_minor': mode == 'missing adjustment'
                    ? 0
                    : 10,
                'currency_rounding_rule': mode == 'wrong rule'
                    ? null
                    : 'cash_secondary_v1',
              };
            } else {
              result = {
                'id': 'server',
                'revision': 1,
                'total_minor': 417950,
                'currency': 'KHR',
                'secondary_exchange_rate': '0.00025',
                'lines': [],
              };
            }
          }
          return http.Response(jsonEncode(result), 200);
        }),
      );
      final errors = <Object>[];
      final sync = SaleSync(
        db,
        api,
        (_, _, operation) => operation('token'),
        onError: errors.add,
      );
      addTearDown(sync.close);
      await sync.wake();
      expect(errors, isEmpty);
      final sale = await db.sale('local');
      expect(jsonDecode(sale.request)['currency_rounding_minor'], 10);
      expect(jsonDecode(sale.request)['payments'], payments);
      expect(sale.total, 417950);
      expect(await db.hasUnsentSales(), mode != 'ok');
      expect(sale.settlement == null, mode != 'ok');
      if (mode == 'old server') expect(mutations, isEmpty);
    });
  }
}
