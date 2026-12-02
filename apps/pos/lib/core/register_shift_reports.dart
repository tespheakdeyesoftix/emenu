import 'dart:convert';

import 'package:drift/drift.dart';

import 'pos_api.dart';
import 'pricing.dart';
import 'register_database.dart';

bool shiftManager(String role) => role == 'owner' || role == 'manager';

String shiftCountKey(Json row) =>
    '${row['payment_type_id']}:${row['currency']}';

String? shiftCountNote(Object? value) {
  if (value == null) return null;
  if (value is! String || value.trim().length > 500) {
    throw const FormatException('cart_note_too_long');
  }
  return value.trim().isEmpty ? null : value.trim();
}

Json shiftDayBillFields(HeldBill bill) {
  final payload = jsonObjectFromString(bill.payload);
  return {
    for (final field in [
      'table_code',
      'table_label',
      'currency',
      'total_minor',
      'customer_name',
    ])
      field: payload[field],
  };
}

Json cashierShiftMetadata(Json shift, bool manager) {
  if (manager) return shift;
  return {
    ...shift,
    'counts': [
      for (final row in jsonRows(shift['counts']))
        {...row}..remove('expected_minor'),
    ],
  };
}

Json reviewRegisterShift(Json shift, Json input) {
  if (input['activity_revision'] != shift['activity_revision']) {
    throw const PosApiError(
      409,
      'RECONCILIATION_CHANGED',
      'Refresh the drawer counts.',
    );
  }
  final rows = jsonRows(shift['counts']);
  final counts = jsonRows(input['counts']);
  final declared = {
    for (final row in counts) shiftCountKey(row): row,
  };
  if (counts.length != rows.length || declared.length != rows.length) {
    throw const FormatException('INVALID_AMOUNT');
  }
  return {
    'shift_id': shift['id'],
    'activity_revision': shift['activity_revision'],
    'counts': [
      for (final row in rows)
        _variance(
          row,
          declared[shiftCountKey(row)]?['declared_minor'],
          declared[shiftCountKey(row)]?['note'],
        ),
    ],
  };
}

Json _variance(Json row, Object? amount, Object? note) {
  if (amount is! int ||
      amount.abs() > maxPosAmount ||
      (row['payment_kind'] == 'cash' && amount < 0)) {
    throw const FormatException('INVALID_AMOUNT');
  }
  return {
    ...row,
    'declared_minor': amount,
    'variance_minor': amount - (row['expected_minor'] as int),
    'note': shiftCountNote(note),
  };
}

class RegisterShiftReports {
  RegisterShiftReports(this.database);

  final RegisterDatabase database;

  Future<Json> readLocalSummary(
    String profileId,
    Json shift,
    List<Json> paymentTypes, {
    bool includeBills = false,
    bool includeProducts = false,
  }) async {
    final sales = await _sales(
      'shift_id',
      shift['id'] as String,
      profileId: profileId,
    );
    return {
      ..._historyRow(shift),
      'local_only': true,
      ..._saleTotals(sales),
      if (includeProducts) 'product_rows': await _productRows(sales),
      if (includeBills)
        'bill_rows': await _reportBills(
          sales,
          shift['id'] as String,
          day: false,
          profileId: profileId,
        ),
      'payments': _paymentTotals(sales, paymentTypes),
    };
  }

  Future<Json> read(
    String profileId,
    String role,
    Json input,
  ) => database.transaction(() async {
    final store = await database.storeOperatingState();
    if (store == null || store.phase != 'active') throw _unavailable;
    final activity = await database.readStoreActivity(store);
    final profiles = jsonObject(activity['profiles']);
    final current = (profiles[profileId] as Map?)?['cashier_shift'] as Json?;
    final day = activity['working_day'] as Json?;
    final manager = shiftManager(role);
    final id = input['id'];
    final kind = input['kind'];
    final includeBills = input['include_bills'] == true;
    final includeProducts = input['include_products'] == true;
    if (kind == 'preview' || kind == 'review') {
      if (current == null || current['id'] != id) throw _unavailable;
      final pending = await database.pendingShiftBillIds(profileId);
      final snapshot = {...current};
      final cached = await database.readSnapshot(profileId);
      final config = jsonObject(
        jsonObject(jsonObject(cached?['context'])['profile'])['config'],
      );
      final showClosingAmounts =
          config['show_cash_float_closing_amount'] != false;
      if (manager || showClosingAmounts || kind == 'review') {
        snapshot['counts'] = await _closingBreakdown(store.epoch, current);
      }
      return {
        ... (kind == 'review'
            ? reviewRegisterShift(snapshot, jsonObject(input['count']))
            : cashierShiftMetadata(snapshot, manager || showClosingAmounts)),
        'pending_bill_ids': pending,
      };
    }
    if (kind == 'summary' && current != null && current['id'] == id) {
      return _shiftSummary(
        store.epoch,
        current,
        manager,
        includeBills: includeBills,
        includeProducts: includeProducts,
      );
    }
    if ((kind == 'day' || kind == 'day_history') && !manager) {
      throw _unavailable;
    }
    if (kind == 'day_history') {
      final page = input['page'] as int? ?? 1;
      if (page < 1) throw _unavailable;
      final date = input['business_date'] as String?;
      final rows = await database
          .customSelect(
            "SELECT c.result FROM store_operating_events e JOIN register_commands c ON c.id=e.command_id "
            "WHERE e.epoch=? AND e.kind='close_day' "
            "${date == null ? '' : "AND json_extract(c.result,'\$.business_date')=? "} "
            "ORDER BY e.sequence DESC LIMIT 26 OFFSET ?",
            variables: [
              Variable<String>(store.epoch),
              if (date != null) Variable<String>(date),
              Variable<int>((page - 1) * 25),
            ],
          )
          .get();
      return {
        'working_days': [
          for (final row in rows.take(25))
            jsonObjectFromString(row.read<String>('result')),
        ],
        'has_more': rows.length > 25,
      };
    }
    if (kind == 'sync') {
      final pending =
          await (database.select(database.storeOperatingEvents)..where(
                (row) =>
                    row.epoch.equals(store.epoch) &
                    row.status.equals('synced').not(),
              ))
              .get();
      return {
        'pending': pending.length,
        'error': pending
            .where((row) => row.status == 'attention')
            .firstOrNull
            ?.lastError,
      };
    }
    final branch = manager && (input['scope'] == 'branch' || kind == 'day');
    final closed = await _closedShifts(store, branch ? null : profileId);
    if (kind == 'day') {
      Json? selected = day;
      if (id is! String) throw _unavailable;
      if (selected?['id'] != id) {
        final event =
            await (database.select(database.storeOperatingEvents)..where(
                  (e) =>
                      e.epoch.equals(store.epoch) &
                      e.kind.equals('close_day') &
                      e.resourceId.equals(id),
                ))
                .getSingleOrNull();
        final command = event == null
            ? null
            : await database.savedCommand(event.commandId);
        if (command == null) throw _unavailable;
        selected = jsonObjectFromString(command.result);
      }
      return _daySummary(
        store.epoch,
        selected!,
        profiles,
        closed,
        includeBills: includeBills,
        includeProducts: includeProducts,
      );
    }
    if (kind == 'history') {
      final date = input['business_date'];
      final register = branch ? input['profile_id'] : null;
      final operator = branch ? input['opened_by'] : null;
      final filtered = closed
          .where(
            (row) =>
                (date == null || row['business_date'] == date) &&
                (register == null || row['profile_id'] == register) &&
                (operator == null || row['opened_by'] == operator),
          )
          .toList();
      final page = input['page'] as int? ?? 1;
      if (page < 1) throw _unavailable;
      const size = 25;
      return {
        'cashier_shifts': filtered
            .skip((page - 1) * size)
            .take(size)
            .map(_historyRow)
            .toList(),
        'has_more': filtered.length > page * size,
        'active_shift_ids': [
          for (final entry in profiles.entries)
            if ((branch || entry.key == profileId) &&
                (entry.value as Map)['cashier_shift'] != null)
              ((entry.value as Map)['cashier_shift'] as Map)['id'],
        ],
        'registers': _choices(closed, 'profile_id', 'profile_name'),
        'operators': _choices(closed, 'opened_by', 'opened_by_name'),
      };
    }
    if (kind == 'summary') {
      final shift = closed.where((row) => row['id'] == id).firstOrNull;
      if (shift == null) throw _unavailable;
      final latest = await database.latestStoreShift(store.epoch, profileId);
      final config =
          (await database.readSnapshot(profileId))?['context'] as Map?;
      final profileConfig = (config?['profile'] as Map?)?['config'] as Map?;
      final dayEnabled = profileConfig?['working_day_enabled'] == true;
      final activeDayId = dayEnabled ? (day?['id']) : null;
      return {
        ...await _shiftSummary(
          store.epoch,
          shift,
          manager,
          includeBills: includeBills,
          includeProducts: includeProducts,
        ),
        'can_reopen':
            manager &&
            shift['profile_id'] == profileId &&
            (config?['capabilities'] as Map?)?['shift_management'] == true &&
            profileConfig?['cashier_shift_enabled'] == true &&
            (!dayEnabled || day != null) &&
            latest?.kind == 'close_shift' &&
            latest?.resourceId == id &&
            shift['working_day_id'] == activeDayId,
      };
    }
    throw _unavailable;
  });

  List<Json> _choices(List<Json> rows, String id, String label) => [
    for (final entry in {
      for (final row in rows) row[id]: row[label] ?? row[id],
    }.entries)
      {'id': entry.key, 'name': entry.value},
  ];

  Json _historyRow(Json shift) {
    final counts = jsonRows(shift['closing_counts']);
    return {
      ...shift,
      if (shift['closed_at'] != null) ...{
        'count_rows': counts.length,
        'variance_rows': counts
            .where((row) => row['variance_minor'] != 0)
            .length,
      },
    }..removeWhere(
      (key, _) => const {'counts', 'closing_counts'}.contains(key),
    );
  }

  Future<List<Json>> _closedShifts(
    StoreOperatingState store,
    String? profileId,
  ) async {
    final events =
        await (database.select(database.storeOperatingEvents)
              ..where(
                (row) =>
                    row.epoch.equals(store.epoch) &
                    row.kind.isIn(['close_shift', 'reopen_shift']) &
                    (profileId == null
                        ? const Constant(true)
                        : row.profileId.equals(profileId)),
              )
              ..orderBy([(row) => OrderingTerm.desc(row.sequence)]))
            .get();
    final seen = <String>{};
    final rows = <Json>[];
    for (final event in events) {
      if (!seen.add(event.resourceId) || event.kind != 'close_shift') continue;
      final command = await database.savedCommand(event.commandId);
      if (command == null) continue;
      final row = jsonObjectFromString(command.result);
      final snapshot = event.profileId == null || row['profile_name'] != null
          ? null
          : await database.readSnapshot(event.profileId!);
      final profile = (snapshot?['context'] as Map?)?['profile'] as Map?;
      final opening = row['opened_by_name'] == null
          ? await database.storeShiftOpening(store.epoch, event.resourceId)
          : null;
      rows.add({
        ...row,
        'profile_name': row['profile_name'] ?? profile?['name'],
        'opened_by_name': row['opened_by_name'] ?? opening?.operatorName,
        'closed_by_name': row['closed_by_name'] ?? event.operatorName,
        'business_date':
            row['business_date'] ??
            (row['working_day_id'] == null
                ? null
                : await _dayDate(
                    store.epoch,
                    row['working_day_id'] as String,
                  )) ??
            (row['opened_at'] as String).substring(0, 10),
      });
    }
    return rows;
  }

  Future<Object?> _dayDate(String epoch, String id) async {
    final event =
        await (database.select(database.storeOperatingEvents)..where(
              (row) =>
                  row.epoch.equals(epoch) &
                  row.resourceId.equals(id) &
                  row.kind.equals('open_day'),
            ))
            .getSingleOrNull();
    final command = event == null
        ? null
        : await database.savedCommand(event.commandId);
    return command == null
        ? null
        : jsonObjectFromString(command.result)['business_date'];
  }

  Future<List<LocalSale>> _sales(
    String column,
    String id, {
    String? profileId,
  }) async {
    final rows = await database
        .customSelect(
          "SELECT * FROM local_sales WHERE COALESCE(json_extract(request,'\$.draft.expected_context.$column'),"
          "json_extract(request,'\$.expected_context.$column'),json_extract(settlement,'\$.$column'))=?"
          "${profileId == null ? '' : ' AND profile_id=?'}",
          variables: [
            Variable<String>(id),
            if (profileId != null) Variable<String>(profileId),
          ],
          readsFrom: {database.localSales},
        )
        .get();
    return [for (final row in rows) database.localSales.map(row.data)];
  }

  Future<List<Json>> voidBillRows(
    String id, {
    required bool day,
    String? profileId,
  }) async {
    final query = database.select(database.discardedBills)
      ..where(
        (row) => day ? row.workingDayId.equals(id) : row.shiftId.equals(id),
      );
    if (profileId != null) {
      query.where((row) => row.profileId.equals(profileId));
    }
    return (await query.get()).map((bill) {
      final payload = jsonObjectFromString(bill.payload);
      return {
        'id': bill.billId,
        'document_number': ?payload['document_number'],
        'status': 'cancelled',
        'at': bill.discardedAt.toUtc().toIso8601String(),
        'currency': payload['currency'],
        'total_minor': payload['total_minor'],
        'table_label': payload['table_label'] ?? payload['table_code'],
        'reason': payload['reason'],
      };
    }).toList();
  }

  Future<List<Json>> _reportBills(
    List<LocalSale> sales,
    String id, {
    required bool day,
    String? profileId,
  }) async {
    final rows = <Json>[];
    for (final sale in sales) {
      final request = jsonObjectFromString(sale.request);
      final receipt = request['receipt'] as Map?;
      rows.add({
        'id': sale.id,
        'document_number': ?request['document_number'],
        'status': 'paid',
        'at': sale.createdAt.toUtc().toIso8601String(),
        'currency': sale.currency,
        'total_minor': sale.total,
        'table_label': receipt?['table_label'] ?? request['table_label'],
        'reverses_sale_id': sale.reversesSaleId,
        'reason': request['reason'],
      });
    }
    return [...rows, ...await voidBillRows(id, day: day, profileId: profileId)];
  }

  Future<List<Json>?> _productRows(List<LocalSale> sales) async {
    final groups = <String, Json>{};
    for (final profileId in sales.map((sale) => sale.profileId).toSet()) {
      final catalog =
          (await database.readSnapshot(profileId))?['catalog'] as Map?;
      final products = {
        for (final row in jsonRows(catalog?['products'])) row['id']: row,
      };
      final categories = {
        if (catalog?['mode'] != 'menu')
          for (final row in jsonRows(catalog?['nodes'])) row['id']: row['name'],
      };
      for (final sale in sales.where((sale) => sale.profileId == profileId)) {
        final request = jsonObjectFromString(sale.request);
        final settlement = sale.settlement == null
            ? null
            : jsonObjectFromString(sale.settlement!);
        final lines = jsonRows(settlement?['lines'] ?? request['quote']);
        if (lines.isEmpty) return null;
        for (final line in lines) {
          if (line['status'] == 'void') continue;
          final productId = line['product_id'];
          final quantity = line['quantity'];
          final subtotal = line['subtotal_minor'];
          if (productId == null || quantity is! num || subtotal is! int) {
            return null;
          }
          final product = products[productId];
          final categoryId = line['category_id'] ?? product?['category_id'];
          final portionId = line['portion_id'];
          final portion = jsonRows(product?['portions'])
              .where((p) => p['id'] == portionId)
              .firstOrNull;
          final modifiers = jsonRows(line['modifiers']);
          final ids =
              (line['modifier_ids'] as List? ?? modifiers.map((m) => m['id']))
                  .cast<String>()
                  .toList()
                ..sort();
          final key = jsonEncode([
            sale.currency,
            categoryId,
            productId,
            portionId,
            ids,
          ]);
          final row = groups.putIfAbsent(key, () {
            final options = {
              for (final group in jsonRows(product?['modifier_groups']))
                for (final option in jsonRows(group['options']))
                  option['id']: option,
              for (final option in modifiers) option['id']: option,
            };
            return {
              'currency': sale.currency,
              'category_id': categoryId,
              'category_name':
                  line['category_name'] ??
                  categories[categoryId] ??
                  (product != null && product['category_id'] == categoryId
                      ? product['category_name']
                      : null),
              'product_id': productId,
              'product_name':
                  line['product_name'] ??
                  line['name_km'] ??
                  line['name_en'] ??
                  product?['name'] ??
                  productId,
              'portion_id': portionId,
              'portion_name':
                  line['portion_name'] ??
                  portion?['label'] ??
                  portion?['label_km'] ??
                  portion?['label_en'],
              'modifiers': [
                for (final id in ids) options[id] ?? {'id': id},
              ],
              'quantity_units': 0,
              'subtotal_minor': 0,
            };
          });
          row['quantity_units'] =
              (row['quantity_units'] as int) + (quantity * 1000).round();
          row['subtotal_minor'] = (row['subtotal_minor'] as int) + subtotal;
        }
      }
    }
    return groups.values.toList();
  }

  Json _saleTotals(List<LocalSale> sales) {
    final groups = <(String, String?), Json>{};
    final taxes = <(String, String?, String, num?, bool), Json>{};
    for (final sale in sales) {
      final data = jsonObjectFromString(sale.request);
      final draft = data['draft'] as Map?;
      final settlement = sale.settlement == null
          ? null
          : jsonObjectFromString(sale.settlement!);
      final rate =
          (settlement?['secondary_exchange_rate'] ??
                  draft?['exchange_rate'] ??
                  data['exchange_rate'])
              ?.toString();
      final row = groups.putIfAbsent(
        (sale.currency, rate),
        () => {
          'currency': sale.currency,
          'exchange_rate': rate,
          'amount_minor': 0,
          'tip_minor': 0,
          'currency_rounding_minor': 0,
          'paid_bills': 0,
          'billed_minor': 0,
          'refunds_minor': 0,
          'refund_count': 0,
          'subtotal_minor': 0,
          'discount_minor': 0,
          'tax_minor': 0,
        },
      );
      row['amount_minor'] = (row['amount_minor'] as int) + sale.total;
      row['currency_rounding_minor'] = (row['currency_rounding_minor'] as int) +
          ((settlement?['currency_rounding_minor'] ?? data['currency_rounding_minor'] ?? 0) as int);
      row['tip_minor'] =
          (row['tip_minor'] as int) +
          ((settlement?['tip_minor'] ?? data['tip_minor'] ?? 0) as int);
      if (sale.reversesSaleId == null) {
        row['paid_bills'] = (row['paid_bills'] as int) + 1;
        row['billed_minor'] = (row['billed_minor'] as int) + sale.total;
      } else {
        row['refund_count'] = (row['refund_count'] as int) + 1;
        row['refunds_minor'] = (row['refunds_minor'] as int) - sale.total;
      }
      final quote = jsonRows(data['quote']);
      int? savedAmount(String field) {
        final value = settlement?[field] ??
            (data['bill_totals'] as Map?)?[field] ??
            data[field];
        if (value is int) return value;
        if (quote.isEmpty) return null;
        return quote.fold<int>(0, (sum, line) => sum + (line[field] as int? ?? 0));
      }
      for (final field in ['subtotal_minor', 'discount_minor', 'tax_minor']) {
        final accumulated = row[field] as int?;
        final amount = savedAmount(field);
        row[field] = accumulated == null || amount == null
            ? null
            : accumulated + amount;
      }
      final tax = savedAmount('tax_minor');
      if (tax == null) continue;
      final amounts = [
        for (var i = 1; i <= 3; i++) savedAmount('tax_${i}_amount') ?? 0,
      ];
      final rule = settlement?['tax_rule'] ?? data['tax_rule'];
      final legacyRate = (settlement?['tax_rate_bps'] ?? data['tax_rate_bps'] ??
          (data['receipt'] as Map?)?['tax_rate_bps']) as num?;
      final itemized = tax == amounts.fold<int>(0, (sum, value) => sum + value);
      final group = taxes.putIfAbsent(
        (sale.currency, rate, jsonEncode(rule), legacyRate, itemized),
        () => {
          'currency': sale.currency,
          'exchange_rate': rate,
          'tax_rule': rule,
          'tax_rate_bps': legacyRate,
          'tax_minor': 0,
          for (var i = 1; i <= 3; i++) 'tax_${i}_amount': 0,
        },
      );
      group['tax_minor'] = (group['tax_minor'] as int) + tax;
      for (final (index, value) in amounts.indexed) {
        final key = 'tax_${index + 1}_amount';
        group[key] = (group[key] as int) + value;
      }
    }
    return {'sales': groups.values.toList(), 'tax_rows': taxes.values.toList()};
  }

  Future<List<Json>> _closingBreakdown(String epoch, Json shift) async {
    final id = shift['id'] as String;
    final movements = await database.customSelect(
      r"""WITH cash AS (
        SELECT json_extract(o.value,'$.payment_type_id') AS tender,
          json_extract(o.value,'$.currency') AS currency,'opening' AS kind,
          json_extract(o.value,'$.amount_minor') AS amount
        FROM store_operating_events e,json_each(e.envelope,'$.payload.opening_cash') o
        WHERE e.epoch=?1 AND e.kind='open_shift' AND e.resource_id=?2
        UNION ALL
        SELECT json_extract(envelope,'$.payload.payment_type_id'),json_extract(envelope,'$.payload.currency'),
          json_extract(envelope,'$.payload.kind'),json_extract(envelope,'$.payload.amount_minor')
        FROM store_operating_events WHERE epoch=?1 AND kind='cash_movement'
          AND json_extract(envelope,'$.payload.shift_id')=?2
      ) SELECT tender,currency,kind,sum(amount) AS total FROM cash GROUP BY tender,currency,kind""",
      variables: [Variable(epoch), Variable(id)],
    ).get();
    final amounts = {
      for (final row in movements)
        (row.read<String>('tender'), row.read<String>('currency'), row.read<String>('kind')): row.read<int>('total'),
    };
    return jsonRows(shift['counts']).map((row) {
      int amount(String kind) => amounts[(row['payment_type_id'], row['currency'], kind)] ?? 0;
      final opening = amount('opening');
      final cashIn = amount('cash_in');
      final cashOut = amount('cash_out');
      return {...row, 'opening_minor': opening, 'cash_in_minor': cashIn,
        'cash_out_minor': cashOut, 'sales_minor': (row['expected_minor'] as int) - opening - cashIn + cashOut};
    }).toList();
  }

  Future<Json> _shiftSummary(
    String epoch,
    Json shift,
    bool manager, {
    required bool includeBills,
    required bool includeProducts,
  }) async {
    final id = shift['id'] as String;
    final opening = await database.storeShiftOpening(epoch, id);
    final openingPayload = opening == null
        ? <String, dynamic>{}
        : jsonObject(jsonObjectFromString(opening.envelope)['payload']);
    final sales = await _sales('shift_id', id);
    final events = await database
        .customSelect(
          "SELECT * FROM store_operating_events WHERE epoch=? AND kind='cash_movement' "
          "AND json_extract(envelope,'\$.payload.shift_id')=? ORDER BY sequence DESC",
          variables: [Variable<String>(epoch), Variable<String>(id)],
          readsFrom: {database.storeOperatingEvents},
        )
        .get();
    final movements = [
      for (final event in events.map(
        (row) => database.storeOperatingEvents.map(row.data),
      ))
        {
          ...jsonObject(jsonObjectFromString(event.envelope)['payload']),
          'created_at': jsonObjectFromString(event.envelope)['occurred_at'],
          'created_by': event.operatorId,
          'created_by_name': event.operatorName,
        },
    ];
    return {
      ..._historyRow(shift),
      'opened_by_name': shift['opened_by_name'] ?? opening?.operatorName,
      'closing_counts': shift['closing_counts'],
      'drawer_counts': manager && shift['closed_at'] == null
          ? shift['counts']
          : [],
      'tenders': [
        for (final row in jsonRows(shift['counts']))
          {
            'payment_type_id': row['payment_type_id'],
            'payment_type_name': row['payment_type_name'],
            'currency': row['currency'],
          },
      ],
      ..._saleTotals(sales),
      if (includeProducts) 'product_rows': await _productRows(sales),
      if (includeBills) 'bill_rows': await _reportBills(sales, id, day: false),
      'payments': _paymentTotals(
        sales,
        jsonRows(openingPayload['payment_types']),
      ),
      'cash': [
        if (manager)
          for (final row in jsonRows(openingPayload['opening_cash']))
            {...row, 'kind': 'opening'},
        ...movements,
      ],
      'movements': movements.take(10).toList(),
    };
  }

  List<Json> _paymentTotals(List<LocalSale> sales, List<Json> fallbackTypes) {
    final payments = <String, Json>{};
    for (final sale in sales) {
      final request = jsonObjectFromString(sale.request);
      final settlement = sale.settlement == null
          ? null
          : jsonObjectFromString(sale.settlement!);
      final names = (request['receipt'] as Map?)?['payment_type_names'] as Map?;
      final draft = request['draft'] as Map?;
      final types = {
        for (final type in [
          ...fallbackTypes,
          ...jsonRows(draft?['payment_types']),
        ])
          type['id']: type,
      };
      for (final payment in jsonRows(
        settlement?['payments'] ?? request['payments'] ?? draft?['payments'],
      )) {
        final type = types[payment['payment_type_id']];
        final row = payments.putIfAbsent(
          shiftCountKey(payment),
          () => {
            'payment_type_id': payment['payment_type_id'],
            'payment_type_name':
                payment['payment_type_name'] ??
                names?[payment['payment_type_id']] ??
                type?['name'],
            'payment_kind': payment['payment_kind'] ?? type?['kind'],
            'currency': payment['currency'],
            'amount_minor': 0,
            'payments_minor': 0,
            'reversals_minor': 0,
          },
        );
        final source = payment['amount_minor'] as int;
        final amount = settlement == null && payment['entry_type'] == 'change'
            ? -source
            : source;
        final part = sale.reversesSaleId == null
            ? 'payments_minor'
            : 'reversals_minor';
        row['amount_minor'] = (row['amount_minor'] as int) + amount;
        row[part] = (row[part] as int) + amount;
      }
    }
    return payments.values.toList();
  }

  Future<Json> _daySummary(
    String epoch,
    Json day,
    Json profiles,
    List<Json> closed, {
    required bool includeBills,
    required bool includeProducts,
  }) async {
    final id = day['id'] as String;
    final bills = await (database.select(
      database.heldBills,
    )..where((bill) => bill.workingDayId.equals(id))).get();
    final sales = await _sales('working_day_id', id);
    final shifts = [
      for (final profile in profiles.values)
        if ((profile as Map)['cashier_shift'] case final Json shift)
          if (shift['working_day_id'] == id)
            {
              ..._historyRow(shift),
              'profile_name': (profile['profile'] as Map?)?['name'],
            },
      ...closed.where((row) => row['working_day_id'] == id).map(_historyRow),
    ];
    final registers = {
      ...shifts.map((row) => row['profile_id']),
      ...bills.map((row) => row.profileId),
      ...sales.map((row) => row.profileId),
    };
    final counts = [
      for (final shift in closed.where((row) => row['working_day_id'] == id))
        for (final row in jsonRows(shift['closing_counts']))
          {...row, 'shift_id': shift['id']},
    ];
    final cash = await database
        .customSelect(
          r"""WITH shifts AS (SELECT value AS id FROM json_each(?1)), cash AS (
        SELECT 'opening' AS kind,json_extract(f.value,'$.currency') AS currency,
          json_extract(f.value,'$.amount_minor') AS amount
        FROM store_operating_events e JOIN shifts s ON s.id=e.resource_id,
          json_each(e.envelope,'$.payload.opening_cash') f
        WHERE e.epoch=?2 AND e.kind='open_shift'
        UNION ALL
        SELECT json_extract(e.envelope,'$.payload.kind'),json_extract(e.envelope,'$.payload.currency'),
          json_extract(e.envelope,'$.payload.amount_minor')
        FROM store_operating_events e JOIN shifts s ON s.id=json_extract(e.envelope,'$.payload.shift_id')
        WHERE e.epoch=?2 AND e.kind='cash_movement'
      ) SELECT kind,currency,sum(amount) AS amount_minor FROM cash GROUP BY kind,currency""",
          variables: [
            Variable<String>(
              jsonEncode([for (final shift in shifts) shift['id']]),
            ),
            Variable<String>(epoch),
          ],
        )
        .get();
    return {
      ...day,
      'shifts': shifts,
      'register_count': registers.length,
      ..._saleTotals(sales),
      if (includeProducts) 'product_rows': await _productRows(sales),
      if (includeBills) 'bill_rows': await _reportBills(sales, id, day: true),
      'payments': _paymentTotals(sales, const []),
      'cash': [for (final row in cash) row.data],
      'closing_counts': counts,
      'open_bills': [
        for (final bill in bills)
          {
            'id': bill.id,
            'profile_id': bill.profileId,
            'profile_name':
                ((((await database.readSnapshot(bill.profileId))?['context']
                        as Map?)?['profile'])
                    as Map?)?['name'],
            ...shiftDayBillFields(bill),
          },
      ],
      'discrepancies': counts
          .where((row) => row['variance_minor'] != 0)
          .toList(),
    };
  }

  static const _unavailable = PosApiError(
    404,
    'SHIFT_DETAILS_UNAVAILABLE',
    'Shift details are unavailable.',
  );
}
