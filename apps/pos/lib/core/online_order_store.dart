import 'package:drift/drift.dart';

import 'dart:convert';

import 'pos_api.dart';
import 'register_database.dart';

/// Stored in the same transaction as the bill and kitchen work. A remote API
/// outage must never cause an already submitted sale to be imported again.
class OnlineOrderStore {
  OnlineOrderStore(this.db);
  final RegisterDatabase db;
  Future<List<Json>> records(
    String business, {
    String? state,
    String? billId,
    Set<String>? orderIds,
  }) async {
    final predicates = <String>[];
    final values = <Variable>[Variable(business)];
    if (state != null) {
      values.add(Variable(state));
    }
    if (billId != null) {
      predicates.add('bill_id = ?');
      values.add(Variable(billId));
    }
    if (orderIds != null) {
      predicates.add(
        orderIds.isEmpty
            ? '0'
            : 'order_id IN (${List.filled(orderIds.length, '?').join(',')})',
      );
      values.addAll(orderIds.map(Variable.new));
    }
    return [
      for (final row
          in await db
              .customSelect(
                'SELECT * FROM online_order_reviews WHERE business_id = ?'
                '${state == null ? '' : ' AND state = ?'}'
                '${predicates.isEmpty ? '' : ' AND (${predicates.join(' OR ')})'}',
                variables: values,
              )
              .get())
        {...row.data, 'review': jsonDecode(row.read<String>('review'))},
    ];
  }

  Future<void> acknowledge(String business, String id) => db.customStatement(
    "UPDATE online_order_reviews SET state = 'acknowledged', review = json_remove(review, '\$._previous', '\$._baseline') WHERE business_id = ? AND order_id = ? AND state = 'pending'",
    [business, id],
  );

  Future<void> recordBill({
    required String business,
    required String billId,
    required List<Json> lines,
    required bool submit,
    bool discard = false,
    Set<String> previouslySubmitted = const {},
  }) async {
    final groups = <String, List<Json>>{};
    for (final line in lines) {
      if (line['online_order'] is! Map) continue;
      // Submitted items retain their original review and kitchen history.
      // Only newly imported lines can create a new review, including reaccepts.
      if (line['status'] == 'submitted') continue;
      final source = jsonObject(line['online_order']);
      final id = source['id'];
      final ids = source['product_ids'];
      if (id is! String ||
          id.isEmpty ||
          ids is! List ||
          ids.isEmpty ||
          ids.length > 30 ||
          ids.any((v) => v is! String || v.isEmpty) ||
          ids.toSet().length != ids.length ||
          !ids.contains(line['online_order_product_id'])) {
        throw const FormatException('Invalid online order reference.');
      }
      groups.putIfAbsent(id, () => []).add(line);
    }
    final existing = await records(
      business,
      billId: billId,
      orderIds: groups.keys.toSet(),
    );
    // A held, unsubmitted review can be released by removing its items.
    for (final record in existing.where(
      (r) => r['bill_id'] == billId && r['state'] == 'staged',
    )) {
      if (discard || !groups.containsKey(record['order_id'])) {
        final previous = jsonObject(record['review'])['_previous'];
        if (previous is Map) {
          await db.customStatement(
            "UPDATE online_order_reviews SET bill_id = ?, state = 'acknowledged', review = ? WHERE business_id = ? AND order_id = ? AND state = 'staged'",
            [
              previous['bill_id'],
              jsonEncode(previous['review']),
              business,
              record['order_id'],
            ],
          );
        } else {
          await db.customStatement(
            'DELETE FROM online_order_reviews WHERE business_id = ? AND order_id = ? AND state = ?',
            [business, record['order_id'], 'staged'],
          );
        }
      }
    }
    if (discard) return;
    for (final entry in groups.entries) {
      final prior = existing
          .where((r) => r['order_id'] == entry.key)
          .firstOrNull;
      final source = jsonObject(entry.value.first['online_order']);
      final baseline = jsonRows(source['previous_decisions']);
      final reaccept = source.containsKey('previous_decisions');
      // Accepted lines may later be split or merged into another bill. Their
      // original review remains immutable and must not be sent a second time.
      if (prior != null &&
          prior['state'] != 'staged' &&
          previouslySubmitted.contains(entry.key) &&
          !reaccept) {
        continue;
      }
      if (prior != null &&
          prior['bill_id'] != billId &&
          !(reaccept && prior['state'] == 'acknowledged')) {
        throw const PosApiError(
          409,
          'ONLINE_ORDER_ALREADY_IMPORTED',
          'This online order is already attached to another bill.',
        );
      }
      if (prior != null && prior['state'] != 'staged') {
        if (!reaccept) continue;
        if (prior['state'] != 'acknowledged') {
          throw const FormatException(
            'Wait for the previous online order review to sync.',
          );
        }
      }
      final ids = (source['product_ids'] as List).cast<String>();
      if (entry.value.any(
        (row) => jsonEncode(row['online_order']) != jsonEncode(source),
      )) {
        throw const FormatException('Inconsistent online order references.');
      }
      final selected = entry.value
          .map((row) => row['online_order_product_id'])
          .toSet();
      final previousStatuses = {
        for (final row in baseline) row['id']: row['status'],
      };
      final priorReview = prior == null
          ? <String, dynamic>{}
          : jsonObject(prior['review']);
      if (reaccept) {
        if (baseline.length != ids.length ||
            previousStatuses.length != ids.length ||
            !ids.every(
              (id) =>
                  const ['accepted', 'rejected'].contains(previousStatuses[id]),
            ) ||
            !selected.every((id) => previousStatuses[id] == 'rejected') ||
            (prior?['state'] == 'staged' &&
                jsonEncode(priorReview['_baseline']) != jsonEncode(baseline)) ||
            (prior?['state'] == 'acknowledged' &&
                jsonRows(priorReview['products']).any(
                  (row) =>
                      row['status'] == 'accepted' &&
                      previousStatuses[row['id']] != 'accepted',
                ))) {
          throw const FormatException(
            'The rejected items have changed. Refresh this online order.',
          );
        }
      }
      final review = {
        'status': 'accepted',
        if (reaccept) ...{
          'reaccept': true,
          '_baseline': baseline,
          if (priorReview['_previous'] != null)
            '_previous': priorReview['_previous']
          else if (prior?['state'] == 'acknowledged')
            '_previous': {'bill_id': prior!['bill_id'], 'review': priorReview},
        },
        'products': [
          for (final id in ids)
            {
              'id': id,
              'status':
                  selected.contains(id) || previousStatuses[id] == 'accepted'
                  ? 'accepted'
                  : 'rejected',
            },
        ],
      };
      await db.customStatement(
        'INSERT OR REPLACE INTO online_order_reviews (business_id, order_id, bill_id, state, review) VALUES (?, ?, ?, ?, ?)',
        [
          business,
          entry.key,
          billId,
          submit ? 'pending' : 'staged',
          jsonEncode(review),
        ],
      );
    }
  }
}
