import 'dart:convert';

import 'package:drift/drift.dart';

import 'pos_api.dart';
import 'pricing.dart';
import 'register_database.dart';

bool shiftManager(String role) => role == 'owner' || role == 'manager';

String? shiftMergedBillId(Json bill) {
  final id = bill['merged_into_bill_id'];
  if (id is String && id.trim().isNotEmpty) return id.trim();
  return RegExp(r'^(?:Merge bill into|Merged back into|Merged into) (\S+)$')
      .firstMatch((bill['reason'] as String? ?? '').trim())
      ?.group(1);
}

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

Json shiftDayBillDetail(HeldBill bill) {
  final payload = jsonObjectFromString(bill.payload);
  return {
    ...payload,
    'id': bill.id,
    'profile_id': bill.profileId,
    'working_day_id': bill.workingDayId,
    'updated_at': bill.updatedAt.toUtc().toIso8601String(),
    'status': switch ((payload['status'], payload['table_status'])) {
      ('bill_requested', _) || (_, 'bill_requested') => 'bill_requested',
      ('submitted', _) || (_, 'occupied') => 'submitted',
      _ => 'open',
    },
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
  final declared = {for (final row in counts) shiftCountKey(row): row};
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
      if (includeBills) 'revenue_rows': await _revenueRows(sales),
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
    if (kind == 'day_bill') {
      final billId = input['bill_id'];
      final billProfile = input['profile_id'];
      if (!manager ||
          id is! String ||
          day?['id'] != id ||
          billId is! String ||
          billProfile is! String) {
        throw _unavailable;
      }
      final bill = await database.heldBill(billProfile, billId);
      if (bill == null || bill.workingDayId != id) throw _unavailable;
      return shiftDayBillDetail(bill);
    }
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
        ...(kind == 'review'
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
    final rows = <Json>[];
    for (final bill in await query.get()) {
      final payload = jsonObjectFromString(bill.payload);
      final mergedId = shiftMergedBillId(payload);
      Object? mergedNumber = payload['merged_into_document_number'];
      if (mergedId != null && mergedNumber == null) {
        final held = await database.heldBill(bill.profileId, mergedId);
        if (held != null) {
          mergedNumber = jsonObjectFromString(held.payload)['document_number'];
        } else {
          final paid =
              await (database.select(database.localSales)..where(
                    (row) =>
                        row.id.equals(mergedId) &
                        row.profileId.equals(bill.profileId),
                  ))
                  .getSingleOrNull();
          if (paid != null) {
            mergedNumber =
                (paid.settlement == null
                    ? null
                    : jsonObjectFromString(
                        paid.settlement!,
                      )['document_number']) ??
                jsonObjectFromString(paid.request)['document_number'];
          }
        }
      }
      rows.add({
        'id': bill.billId,
        'document_number': ?payload['document_number'],
        'status': 'cancelled',
        'at': bill.discardedAt.toUtc().toIso8601String(),
        'currency': payload['currency'],
        'total_minor': payload['total_minor'],
        'table_label': payload['table_label'] ?? payload['table_code'],
        'reason': payload['reason'],
        'merged_into_bill_id': ?mergedId,
        'merged_into_document_number': ?mergedNumber,
      });
    }
    return rows;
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
      final settlement = sale.settlement == null
          ? null
          : jsonObjectFromString(sale.settlement!);
      rows.add({
        'id': sale.id,
        'document_number':
            ?(settlement?['document_number'] ?? request['document_number']),
        'status': 'paid',
        'at':
            settlement?['settled_at'] ??
            request['settled_at'] ??
            sale.createdAt.toUtc().toIso8601String(),
        'currency': sale.currency,
        'total_minor': sale.total,
        'discount_minor': _savedSaleAmount(
          'discount_minor',
          request,
          settlement,
          jsonRows(request['quote']),
        ),
        'tip_minor': settlement?['tip_minor'] ?? request['tip_minor'] ?? 0,
        'currency_rounding_minor':
            settlement?['currency_rounding_minor'] ??
            request['currency_rounding_minor'] ??
            0,
        'table_label': receipt?['table_label'] ?? request['table_label'],
        'reverses_sale_id': sale.reversesSaleId,
        'reason': request['reason'],
      });
    }
    return [...rows, ...await voidBillRows(id, day: day, profileId: profileId)];
  }

  Future<List<Json>?> _revenueRows(List<LocalSale> sales) async {
    final groups = <(String, String), Json>{};
    for (final profileId in sales.map((sale) => sale.profileId).toSet()) {
      final snapshot = await database.readSnapshot(profileId);
      final catalog = snapshot?['catalog'] as Map?;
      final products = {
        for (final row in jsonRows(catalog?['products'])) row['id']: row,
      };
      for (final sale in sales.where((sale) => sale.profileId == profileId)) {
        final request = jsonObjectFromString(sale.request);
        final settlement = sale.settlement == null
            ? null
            : jsonObjectFromString(sale.settlement!);
        final lines = jsonRows(settlement?['lines'] ?? request['quote'])
            .where((line) => line['status'] != 'void')
            .toList();
        final totals = jsonRows(_saleTotals([sale])['sales']).single;
        final subtotal = totals['subtotal_minor'];
        final discount = totals['discount_minor'];
        if (subtotal is! int ||
            discount is! int ||
            lines.any((line) => line['subtotal_minor'] is! int)) {
          return null;
        }
        final lineDiscount = lines.fold<int>(
          0,
          (sum, line) => sum + (line['discount_minor'] as int? ?? 0),
        );
        final weights = [
          for (final line in lines)
            (line.containsKey('allow_discount')
                        ? line['allow_discount'] != false &&
                              line['allow_discount'] != 0
                        : products[line['product_id']]?['allow_discount'] !=
                              false) &&
                    (line['discount_minor'] as int? ?? 0) == 0 &&
                    line['discount_bps'] == null
                ? (line['subtotal_minor'] as int).abs()
                : 0,
        ];
        final weight = weights.fold<int>(0, (sum, value) => sum + value);
        var through = 0, allocated = 0, net = 0;
        void add(String id, String name, int amount) {
          final row = groups.putIfAbsent(
            (sale.currency, id),
            () => {
              'currency': sale.currency,
              'revenue_group': id,
              'name': name,
              'amount_minor': 0,
            },
          );
          row['amount_minor'] = (row['amount_minor'] as int) + amount;
        }

        for (final (index, line) in lines.indexed) {
          through += weights[index];
          final numerator =
              BigInt.from(discount - lineDiscount) * BigInt.from(through);
          final denominator = BigInt.from(weight);
          final cumulative = weight == 0
              ? 0
              : ((numerator.abs() * BigInt.two + denominator) ~/
                            (denominator * BigInt.two))
                        .toInt() *
                    numerator.sign;
          final amount =
              (line['subtotal_minor'] as int) -
              (line['discount_minor'] as int? ?? 0) -
              cumulative +
              allocated;
          allocated = cumulative;
          net += amount;
          final Json? product = products[line['product_id']];
          final id =
              (line.containsKey('revenue_group')
                      ? line['revenue_group']
                      : product?['revenue_group'])
                  as String?;
          final name =
              line['revenue_group_name'] ??
              (product != null && product['revenue_group'] == id
                  ? product['revenue_group_name']
                  : null);
          add(
            id ?? '__unassigned',
            name?.toString() ??
                (id == 'general' ? 'General' : id ?? 'report_unassigned'),
            amount,
          );
        }
        final remainder = subtotal - discount - net;
        if (remainder != 0 || lines.isEmpty) {
          add('__adjustment', 'report_revenue_adjustment', remainder);
        }
      }
    }
    return groups.values.toList()..sort((a, b) {
      final currency = (a['currency'] as String).compareTo(
        b['currency'] as String,
      );
      return currency != 0
          ? currency
          : (a['name'] as String).compareTo(b['name'] as String);
    });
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

  int? _savedSaleAmount(
    String field,
    Json request,
    Json? settlement,
    List<Json> quote,
  ) {
    final value =
        settlement?[field] ??
        (request['bill_totals'] as Map?)?[field] ??
        request[field];
    if (value is int) return value;
    if (quote.isEmpty) return null;
    return quote.fold<int>(
      field == 'discount_minor'
          ? request['bill_discount_amount_minor'] as int? ?? 0
          : 0,
      (sum, line) => sum + (line[field] as int? ?? 0),
    );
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
          'guests': 0,
          'billed_minor': 0,
          'refunds_minor': 0,
          'refund_count': 0,
          'subtotal_minor': 0,
          'discount_minor': 0,
          'tax_minor': 0,
        },
      );
      row['amount_minor'] = (row['amount_minor'] as int) + sale.total;
      row['currency_rounding_minor'] =
          (row['currency_rounding_minor'] as int) +
          ((settlement?['currency_rounding_minor'] ??
                  data['currency_rounding_minor'] ??
                  0)
              as int);
      row['tip_minor'] =
          (row['tip_minor'] as int) +
          ((settlement?['tip_minor'] ?? data['tip_minor'] ?? 0) as int);
      if (sale.reversesSaleId == null) {
        row['paid_bills'] = (row['paid_bills'] as int) + 1;
        row['guests'] =
            (row['guests'] as int) +
            ((settlement?['guest_cover'] ??
                    data['guest_cover'] ??
                    draft?['guest_cover'] ??
                    (data['receipt'] as Map?)?['guest_cover'] ??
                    0)
                as int);
        row['billed_minor'] = (row['billed_minor'] as int) + sale.total;
      } else {
        row['refund_count'] = (row['refund_count'] as int) + 1;
        row['refunds_minor'] = (row['refunds_minor'] as int) - sale.total;
      }
      final quote = jsonRows(data['quote']);
      int? savedAmount(String field) =>
          _savedSaleAmount(field, data, settlement, quote);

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
      final legacyRate =
          (settlement?['tax_rate_bps'] ??
                  data['tax_rate_bps'] ??
                  (data['receipt'] as Map?)?['tax_rate_bps'])
              as num?;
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
    final movements = await database
        .customSelect(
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
        )
        .get();
    final amounts = {
      for (final row in movements)
        (
          row.read<String>('tender'),
          row.read<String>('currency'),
          row.read<String>('kind'),
        ): row.read<int>(
          'total',
        ),
    };
    return jsonRows(shift['counts']).map((row) {
      int amount(String kind) =>
          amounts[(row['payment_type_id'], row['currency'], kind)] ?? 0;
      final opening = amount('opening');
      final cashIn = amount('cash_in');
      final cashOut = amount('cash_out');
      return {
        ...row,
        'opening_minor': opening,
        'cash_in_minor': cashIn,
        'cash_out_minor': cashOut,
        'sales_minor':
            (row['expected_minor'] as int) - opening - cashIn + cashOut,
      };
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
      if (includeBills) 'revenue_rows': await _revenueRows(sales),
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
    final profileNames = <String>{};
    for (final profileId in registers.cast<String>()) {
      final snapshot = await database.readSnapshot(profileId);
      final profile = (snapshot?['context'] as Map?)?['profile'] as Map?;
      final activeProfile = (profiles[profileId] as Map?)?['profile'] as Map?;
      profileNames.add(
        (profile?['name'] ?? activeProfile?['name'] ?? profileId).toString(),
      );
    }
    return {
      ...day,
      'shifts': shifts,
      'register_count': registers.length,
      'profile_names': profileNames.toList()..sort(),
      ..._saleTotals(sales),
      if (includeProducts) 'product_rows': await _productRows(sales),
      if (includeBills) 'revenue_rows': await _revenueRows(sales),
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
