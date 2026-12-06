import 'dart:convert';

import '../../../core/api_endpoint.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../../../core/register_database.dart';
import '../../../core/register_operating.dart';
import 'cart_line.dart';
import 'editable_bill_snapshot.dart';
import 'employee_commission.dart';
import 'split_bill.dart';

/// Converts register actions into guarded writes on the hosted POS API.
class OnlineSaleCommands {
  OnlineSaleCommands(this.api, this.token, this.snapshot);

  final PosApi api;
  final String token;
  final Json snapshot;

  static const pendingAction = 'cloud_sale';
  static const openStatuses = {'open', 'submitted', 'bill_requested'};

  Future<Json> read(String id) =>
      api.request(ApiEndpoint.saleById(id), token: token);

  Future<Json> _write(
    String path,
    String key,
    Json body, {
    String method = 'POST',
  }) => api.request(
    path,
    method: method,
    token: token,
    commandId: key,
    body: body,
  );

  HeldBill heldBill(Json sale, Json operating) => HeldBill(
    id: sale['id'] as String,
    profileId: sale['profile_id'] as String,
    tableId: sale['table_id'] as String?,
    workingDayId: sale['working_day_id'] as String?,
    payload: jsonEncode(editableBillSnapshot(sale, snapshot, operating)),
    revision: sale['revision'] as int,
    updatedAt: DateTime.parse(sale['updated_at'] as String),
  );

  Future<Json> save(
    RegisterAction action,
    String key,
    Json input, {
    required Json? saved,
  }) async {
    final id = input['bill_id'] as String?;
    final revision = input['bill_revision'];
    final operating = jsonObject(input['expected_context'] ?? {});
    if (action == RegisterAction.requestTableBills) {
      final tableId = input['table_id'] as String;
      final result = await _write(
        '${ApiEndpoint.saleById(tableId)}/request-table-bills',
        key,
        {
          'bills': input['bills'],
          'expected_context': operating,
          'requested_template_name': ?input['requested_template_name'],
        },
      );
      return {'open_bills': result['bills'], 'request_print': true};
    }
    if (action == RegisterAction.discard) {
      final sale = await _write(ApiEndpoint.cancelSaleFor(id!), key, {
        'revision': revision,
        'reason': input['reason'],
      });
      return {'bill_id': id, 'closed_bill': sale};
    }
    if (input['cancel_print_bill'] == true) {
      final sale = await _write(
        '${ApiEndpoint.saleById(id!)}/cancel-print-bill',
        key,
        {'revision': revision, 'reason': input['reason']},
      );
      return {
        'bill_id': id,
        'open_bills': [sale],
      };
    }
    if (input['split_parts'] != null ||
        input['restore_split'] == true ||
        input['table_split'] != null) {
      return _split(id!, key, input, saved!, operating);
    }
    if (input['merge_target_id'] != null) return _merge(id!, key, input);

    final lines = jsonRows(input['quote']);
    final requested = input['table_status'] == 'bill_requested';
    final checkout = action == RegisterAction.checkout;
    final submit = input['submit_order'] == true || requested || checkout;
    final existing = saved?['hosted_revision'] != null;
    final locked = saved?['status'] == 'bill_requested';
    final useSaved =
        checkout && existing && (locked || input['cart_unchanged'] == true);
    final settlement = {
      'payments': input['payments'],
      for (final field in [
        'tip_minor',
        'currency_rounding_minor',
        'currency_rounding_rule',
      ])
        if (input.containsKey(field)) field: input[field],
    };
    if (useSaved) {
      final commissions = checkoutCommissionLines(lines);
      final sale = await _write(ApiEndpoint.checkoutSaleFor(id!), key, {
        'revision': revision,
        'expected_total_minor': input['total_minor'],
        'expected_context': operating,
        'split_root_id': ?saved?['split_root_id'],
        'customer_id': ?input['customer_id'],
        'posting_date': ?input['posting_date'],
        if (commissions.isNotEmpty) 'commission_lines': commissions,
        ...settlement,
      });
      return _paid(sale);
    }
    if (checkout &&
        snapshot['context']?['capabilities']?['direct_sale_checkout'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the POS API before taking payment.',
      );
    }
    final sale = await _write(
      submit
          ? ApiEndpoint.submitSaleFor(existing ? id! : key)
          : existing
          ? ApiEndpoint.saleById(id!)
          : ApiEndpoint.sales,
      key,
      {
        for (final field in [
          'sale_type',
          'delivery_company',
          'table_id',
          'additional_table_bill',
          'move_table',
          'guest_cover',
          'customer_id',
          'posting_date',
          'note',
          'bill_discount',
          'tax_rule_id',
          'price_list_rule_id',
          'requested_template_name',
          'expected_context',
        ])
          if (input.containsKey(field)) field: input[field],
        if (existing) ...{'revision': revision, 'hosted_revision': revision},
        if (saved?['split_root_id'] != null)
          'split_root_id': saved!['split_root_id'],
        if (requested) 'request_bill': true,
        if (!submit) 'hold_order': true,
        if (checkout) 'settlement': settlement,
        'expected_currency': input['currency'],
        'expected_exchange_rate': input['exchange_rate'],
        'expected_total_minor': input['total_minor'],
        'lines': [
          for (final (index, line) in lines.indexed)
            {...line, 'line_key': line['line_key'] ?? '${key}_line_$index'},
        ],
        if (jsonRows(input['voided_lines']).isNotEmpty)
          'voided_lines': input['voided_lines'],
      },
      method: !submit && existing ? 'PATCH' : 'POST',
    );
    if (checkout) return _paid(sale);
    return {
      'bill_id': sale['id'],
      'open_bills': [sale],
      'request_print': requested,
    };
  }

  Json _paid(Json sale) {
    if (sale['status'] != 'paid') {
      throw const FormatException('BAD_SERVER_DATA');
    }
    return {'bill_id': sale['id'], 'hosted_sale': sale, 'closed_bill': sale};
  }

  Future<Json> _merge(String source, String key, Json input) async {
    final target = jsonObject(input['merge_target']);
    final targetId = input['merge_target_id'] as String;
    final targetLines = CartLine.billLines(target);
    final targetKeys = {
      ...targetLines.map((line) => line.order['line_key']),
      ...jsonRows(target['voided_lines']).map((line) => line['line_key']),
    };
    final keys = <String, String>{};
    final incoming = [
      for (final (index, line) in jsonRows(input['quote']).indexed)
        () {
          final original = line['line_key'] as String;
          final next = targetKeys.contains(original)
              ? '${key}_line_$index'
              : original;
          keys[next] = original;
          return {...line, 'line_key': next};
        }(),
    ];
    final guests =
        (target['guest_cover'] as int? ?? 0) +
        (input['guest_cover'] as int? ?? 0);
    final notes = {
      target['note'],
      input['note'],
    }.whereType<String>().where((note) => note.isNotEmpty).join('\n');
    final discount =
        (target['bill_discount_amount_minor'] as int? ?? 0) +
        (input['merge_discount'] as int? ?? 0);
    final discountNote = {
      target['bill_discount']?['note'],
      input['bill_discount']?['note'],
    }.whereType<String>().where((note) => note.isNotEmpty).join('\n');
    final sale = await _write(ApiEndpoint.submitSaleFor(targetId), key, {
      'hosted_revision': input['merge_target_revision'],
      'merge_source_revision': input['bill_revision'],
      'merge_bill': true,
      'merge_source_id': source,
      'merge_line_keys': keys,
      'table_id': input['merge_table_id'],
      'guest_cover': guests == 0 ? null : guests,
      'note': notes.isEmpty ? null : notes,
      if (discount > 0)
        'bill_discount': {
          'amount_minor': discount,
          'note': discountNote.length > 500
              ? discountNote.substring(0, 500)
              : discountNote,
        },
      'split_root_id': ?target['split_root_id'],
      'expected_context': input['expected_context'],
      'lines': [...targetLines.map((line) => line.request), ...incoming],
    });
    return {
      'bill_id': targetId,
      'open_bills': [sale],
      'open_cart': targetId,
    };
  }

  Future<Json> _split(
    String id,
    String key,
    Json input,
    Json saved,
    Json operating,
  ) async {
    final split = _splitBody(id, key, input, saved);
    final result = await _write(ApiEndpoint.splitSaleFor(id), key, {
      ...split,
      'expected_context': operating,
      'revision': input['bill_revision'],
    });
    final bills = <Json>[];
    for (final billId in (result['bill_ids'] as List).cast<String>()) {
      final bill = await read(billId);
      if (input['request_bill'] == true && bill['status'] != 'bill_requested') {
        bills.add(
          await _write(
            '${ApiEndpoint.saleById(billId)}/request-bill',
            '${key}_print_${bills.length}',
            {
              'revision': bill['revision'],
              'requested_template_name': ?input['requested_template_name'],
            },
          ),
        );
      } else {
        bills.add(bill);
      }
    }
    return {
      'bill_id': id,
      'open_bills': bills,
      'open_cart': id,
      'request_print': input['request_bill'] == true,
    };
  }

  Json _splitBody(String id, String key, Json input, Json saved) {
    if (input['restore_split'] == true) return {'restore': true};
    if (input['table_split'] case final Map layout) {
      final sources = jsonRows(input['split_sources']);
      final quantities = (layout['parts'] as List)
          .map((row) => (row as List).cast<int>())
          .toList();
      final parts = priceTableSplit(
        sources.map(tableSplitSource).toList(),
        quantities,
        key,
      );
      return {
        'table_split': {
          'seed': key,
          'sources': [
            for (final source in sources)
              {
                'id': source['id'],
                'revision': source['hosted_revision'],
                'total_minor': source['total_minor'],
                'line_keys': CartLine.billLines(source)
                    .map((line) => line.order['line_key'])
                    .toList(),
              },
          ],
          'parts': [
            for (final (i, part) in parts.indexed)
              {
                'id': i < sources.length ? sources[i]['id'] : '${key}_part_$i',
                'total_minor': part?.totals.total ?? 0,
                'items': [
                  for (final (column, units) in quantities[i].indexed)
                    if (units > 0) [column, units],
                ],
              },
          ],
        },
      };
    }
    final lines = CartLine.billLines(saved);
    final quantities = (input['split_parts'] as List)
        .map((row) => (row as List).cast<int>())
        .toList();
    final config = jsonObject(saved['quote_context']['profile']['config']);
    final total = saved['total_minor'] as int;
    final parts = priceSplitBill(
      lines,
      quantities,
      config,
      readBillDiscount(saved['bill_discount']),
      total,
      saved['guest_cover'] as int?,
    );
    return {
      'split_root_id': ?saved['split_root_id'],
      'expected_total_minor': total,
      'line_keys': lines.map((line) => line.order['line_key']).toList(),
      'parts': [
        for (final (i, part) in parts.indexed)
          {
            'id': i == 0 ? id : '${key}_part_$i',
            'quantities': quantities[i],
            'total_minor': part.totals.total,
          },
      ],
    };
  }
}
