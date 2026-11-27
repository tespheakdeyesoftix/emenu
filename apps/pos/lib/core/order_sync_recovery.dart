part of 'register_database.dart';

extension OrderSyncRecovery on RegisterDatabase {
  /// Archives only obsolete pre-merge submissions fully accounted for by an
  /// acknowledged paid receipt. No sale, payment, held bill or history is edited.
  Future<List<String>> reconcileClosedMergedOrders({String? billId}) =>
      transaction(() async {
        final jobs =
            await (select(submittedOrderJobs)..where(
                  (row) =>
                      row.lastError.equals('BILL_CLOSED') &
                      row.cancel.equals(false) &
                      row.status.isIn(['pending', 'attention']) &
                      (billId == null
                          ? const Constant(true)
                          : row.saleId.equals(billId)),
                ))
                .get();
        final recovered = <String>[];
        for (final job in jobs) {
          final payload = _recoveryObject(job.payload);
          if (payload == null) continue;
          if (payload['split_operation'] != null ||
              payload['merge_bill'] == true ||
              payload['request_bill'] == true ||
              payload['cancel_print_bill'] == true) {
            continue;
          }
          if (await heldBill(job.profileId, job.saleId) != null) continue;
          final merges =
              await (select(discardedBills)..where(
                    (row) =>
                        row.billId.equals(job.saleId) &
                        row.profileId.equals(job.profileId),
                  ))
                  .get();
          for (final merge in merges) {
            final source = _recoveryObject(merge.payload);
            if (source == null) continue;
            final targetId = source['merged_into_bill_id'];
            if (targetId is! String || targetId == job.saleId) continue;
            final target =
                await (select(localSales)..where(
                      (row) =>
                          row.id.equals(targetId) &
                          row.profileId.equals(job.profileId),
                    ))
                    .getSingleOrNull();
            final outbox =
                await (select(saleOutbox)..where(
                      (row) =>
                          row.saleId.equals(targetId) &
                          row.status.equals('synced'),
                    ))
                    .getSingleOrNull();
            if (target == null ||
                target.settlement == null ||
                outbox == null ||
                target.reversesSaleId != null) {
              continue;
            }
            final request = _recoveryObject(target.request);
            final receipt = _recoveryObject(target.settlement!);
            if (request == null ||
                receipt == null ||
                !_mergedOrderAccountedFor(
                  payload,
                  source,
                  target,
                  request,
                  receipt,
                )) {
              continue;
            }
            // Persist the original job and every supporting snapshot before
            // removing that exact queue row, atomically. Preserve retry errors.
            final evidence = jsonEncode({
              'version': 1,
              'reason': 'closed_source_merged_into_acknowledged_paid_sale',
              'job': job.toJson(),
              'merge': merge.toJson(),
              'target': target.toJson(),
              'outbox': outbox.toJson(),
            });
            await customStatement(
              '''INSERT INTO order_sync_reconciliations
              (command_id,bill_id,target_bill_id,profile_id,reconciled_at,evidence)
              VALUES(?,?,?,?,?,?)''',
              [
                job.commandId,
                job.saleId,
                targetId,
                job.profileId,
                DateTime.now().toUtc().toIso8601String(),
                evidence,
              ],
            );
            await (delete(submittedOrderJobs)..where(
                  (row) =>
                      row.sequence.equals(job.sequence) &
                      row.commandId.equals(job.commandId),
                ))
                .go();
            recovered.add(job.commandId);
            break;
          }
        }
        return recovered;
      });
}

bool _mergedOrderAccountedFor(
  Json payload,
  Json source,
  LocalSale target,
  Json request,
  Json receipt,
) {
  try {
    return _checkMergedOrder(payload, source, target, request, receipt);
  } on TypeError {
    return false;
  } on FormatException {
    return false;
  }
}

Json? _recoveryObject(String value) {
  try {
    return jsonObjectFromString(value);
  } on TypeError {
    return null;
  } on FormatException {
    return null;
  }
}

bool _checkMergedOrder(
  Json payload,
  Json source,
  LocalSale target,
  Json request,
  Json receipt,
) {
  final expected = jsonObject(payload['expected_context']);
  final originalContext = jsonObject(source['operating_context']);
  final draft = jsonObject(request['draft']);
  final finalContext = jsonObject(draft['expected_context']);
  if (expected['shift_id'] is! String ||
      ['shift_id', 'working_day_id', 'business_date'].any(
        (key) =>
            expected[key] != originalContext[key] ||
            expected[key] != finalContext[key] ||
            expected[key] != receipt[key],
      )) {
    return false;
  }
  if (receipt['id'] != target.id ||
      receipt['status'] != 'paid' ||
      receipt['profile_id'] != target.profileId ||
      receipt['total_minor'] != target.total ||
      receipt['currency'] != target.currency ||
      source['currency'] != target.currency ||
      payload['expected_total_minor'] != source['total_minor'] ||
      jsonRows(receipt['payments']).isEmpty) {
    return false;
  }
  final submitted = jsonRows(payload['lines']);
  final original = jsonRows(source['lines']);
  final paid = jsonRows(receipt['lines']);
  final voided = jsonRows(receipt['voided_lines']);
  final finalVoids = jsonRows(draft['voided_lines']);
  if (finalVoids.map((row) => row['line_key']).toSet().length !=
      finalVoids.length) {
    return false;
  }
  if (submitted.isEmpty || submitted.length != original.length) return false;
  final keys = submitted.map((row) => row['line_key']).toSet();
  if (keys.length != submitted.length ||
      keys.any((key) => key is! String || key.isEmpty)) {
    return false;
  }
  final receiptKeys = [
    ...paid,
    ...voided,
  ].map((row) => row['line_key']).toList();
  if (receiptKeys.toSet().length != receiptKeys.length) return false;
  for (final line in submitted) {
    final key = line['line_key'];
    final archived = original.where((row) => row['line_key'] == key).toList();
    if (archived.length != 1 ||
        !_sameRecoveredLine(line, archived.single) ||
        line['quantity'] != archived.single['quantity']) {
      return false;
    }
    final quantity = line['quantity'];
    if (quantity is! num ||
        !quantity.isFinite ||
        quantity <= 0 ||
        line['order_session'] is! String ||
        line['ordered_by'] is! String ||
        line['ordered_at'] is! String) {
      return false;
    }
    num accounted = 0;
    for (final current in paid.where((row) => row['line_key'] == key)) {
      if (!_sameRecoveredLine(line, current) ||
          current['quantity'] is! num ||
          !(current['quantity'] as num).isFinite ||
          (current['quantity'] as num) <= 0) {
        return false;
      }
      accounted += current['quantity'] as num;
    }
    for (final deletion in finalVoids.where(
      (row) => row['source_line_key'] == key,
    )) {
      final matches = voided
          .where((row) => row['line_key'] == deletion['line_key'])
          .toList();
      if (matches.length != 1) return false;
      final removed = matches.single;
      if (!_sameRecoveredLine(line, removed) ||
          removed['quantity'] is! num ||
          !(removed['quantity'] as num).isFinite ||
          (removed['quantity'] as num) <= 0 ||
          removed['quantity'] != deletion['quantity'] ||
          removed['void_reason'] is! String ||
          (removed['void_reason'] as String).trim().isEmpty ||
          removed['void_reason'] != deletion['void_reason']) {
        return false;
      }
      accounted += removed['quantity'] as num;
    }
    if ((accounted - quantity).abs() > 0.00000001) return false;
  }
  // Existing void requests must also have reached the paid history unchanged.
  for (final deletion in jsonRows(payload['voided_lines'])) {
    final matches = voided
        .where((row) => row['line_key'] == deletion['line_key'])
        .toList();
    if (matches.length != 1 ||
        matches.single['quantity'] != deletion['quantity'] ||
        matches.single['void_reason'] != deletion['void_reason']) {
      return false;
    }
  }
  return true;
}

bool _sameRecoveredLine(Json a, Json b) {
  bool open(Json row) => row['is_open_product'] == true ||
      (row['product'] as Map?)?['is_open_product'] == true;
  if ((open(a) || open(b)) && a['product_name'] != b['product_name']) return false;
  Object? value(Json row, String field) => switch (field) {
    'product_id' => row[field] ?? (row['product'] as Map?)?['id'],
    'portion_id' => row[field] ?? (row['portion'] as Map?)?['id'],
    'is_free' => row[field] == true,
    _ => row[field],
  };
  const fields = [
    'product_id',
    'portion_id',
    'order_session',
    'ordered_by',
    'ordered_at',
    'note',
    'base_price_override_minor',
    'price_change_reason',
    'free_reason',
    'is_free',
    'discount_bps',
    'discount_note',
  ];
  if (fields.any((field) => value(a, field) != value(b, field))) return false;
  List<String> modifiers(Json row) => [
    for (final item
        in row['modifier_ids'] as List? ?? jsonRows(row['modifiers']))
      item is Map ? item['id'].toString() : item.toString(),
  ]..sort();
  return jsonEncode(modifiers(a)) == jsonEncode(modifiers(b));
}
