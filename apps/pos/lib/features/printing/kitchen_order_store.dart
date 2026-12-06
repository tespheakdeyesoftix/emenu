import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import '../sales/sale/cart_line.dart';
import 'printer_mapping_store.dart';
import 'templates/kitchen_order.dart';
import 'templates/label_sticker.dart';

class KitchenOrderStore {
  KitchenOrderStore(this.db);
  final RegisterDatabase db;

  Future<LabelSticker?> savedSticker(String scope) async {
    final row = await (db.select(
      db.kitchenTemplates,
    )..where((t) => t.scope.equals('label:$scope'))).getSingleOrNull();
    return row == null ? null : LabelSticker(jsonObjectFromString(row.settings));
  }

  Future<LabelSticker> sticker(String scope) async =>
      await savedSticker(scope) ?? LabelSticker({});

  Future<void> saveSticker(String scope, LabelSticker template) => db
      .into(db.kitchenTemplates)
      .insertOnConflictUpdate(
        KitchenTemplate(
          scope: 'label:$scope',
          settings: jsonEncode(template.toJson()),
        ),
      );

  Stream<List<KitchenPrintJob>> failedJobs(String scope) => (db.select(
    db.kitchenPrintJobs,
  )..where((j) => j.scope.equals(scope) & j.status.equals('failed'))).watch();

  Future<void> retry(String scope, int id) async {
    await (db.update(db.kitchenPrintJobs)..where(
          (j) =>
              j.id.equals(id) &
              j.scope.equals(scope) &
              j.status.equals('failed'),
        ))
        .write(
          const KitchenPrintJobsCompanion(
            status: Value('pending'),
            error: Value(null),
          ),
        );
  }

  Future<KitchenOrderTemplate> template(String scope) async {
    final row = await (db.select(
      db.kitchenTemplates,
    )..where((t) => t.scope.equals(scope))).getSingleOrNull();
    return KitchenOrderTemplate.fromJson(
      row == null ? {} : jsonObjectFromString(row.settings),
    );
  }

  Future<void> save(String scope, KitchenOrderTemplate settings) => db
      .into(db.kitchenTemplates)
      .insertOnConflictUpdate(
        KitchenTemplate(scope: scope, settings: jsonEncode(settings.toJson())),
      );

  Future<void> reprint({
    required Json context,
    required String billId,
    required String? table,
    String? saleNumber,
    required String submitter,
    required DateTime date,
    required Map<String, List<CartLine>> routes,
  }) async {
    if (routes.isEmpty) return;
    final setup = await db.installation();
    if (setup == null) return;
    final profile = jsonObject(context['profile']);
    final scope = PrinterMappingStore.scope(
      setup.apiOrigin,
      setup.businessId,
      profile['id'] as String,
    );
    final settings = await template(scope);
    final printers = {
      for (final p in jsonRows(context['printers'])) p['id']: p,
    };
    for (final entry in routes.entries) {
      final printer = printers[entry.key];
      if (printer == null || printer['printer_type'] != 'KOT Printer') continue;
      await db
          .into(db.kitchenPrintJobs)
          .insert(
            KitchenPrintJobsCompanion.insert(
              scope: scope,
              printerId: entry.key,
              payload: jsonEncode({
                'settings': settings.toJson(),
                'profile': profile['name'],
                'bill_id': billId,
                'reprint': true,
                'table': table,
                'document_number': ?saleNumber,
                'timezone': context['business']['timezone'],
                'date': date.toUtc().toIso8601String(),
                'submitter': submitter,
                'station_name': context['station_name'],
                'printer_name': printer['printer_name'],
                'grouping': printer['group_item_by'] ?? 'Order',
                'items': entry.value.map(settings.item).toList(),
              }),
            ),
          );
    }
  }

  // Called inside the same transaction as the submitted bill and command ID.
  Future<void> enqueue({
    required Json context,
    required String billId,
    required String? table,
    String? saleNumber,
    String? tableNumber,
    required String submitter,
    required DateTime date,
    required Iterable<CartLine> changes,
  }) async {
    final routes = <String, List<CartLine>>{};
    final labelRoutes = <String, List<CartLine>>{};
    for (final line in changes) {
      if (!line.voided) {
        for (final id in jsonRows(
          line.product['label_printers'],
        ).map((p) => p['id']).whereType<String>().toSet()) {
          (labelRoutes[id] ??= []).add(line);
        }
      }
      if (line.product['allow_send_to_kitchen'] != true) continue;
      for (final id in jsonRows(
        line.product['printers'],
      ).map((p) => p['id']).whereType<String>().toSet()) {
        (routes[id] ??= []).add(line);
      }
    }
    final setup = await db.installation();
    if (setup == null) return;
    final profile = jsonObject(context['profile']);
    final scope = PrinterMappingStore.scope(
      setup.apiOrigin,
      setup.businessId,
      profile['id'] as String,
    );
    final label = await sticker(scope);
    if (routes.isEmpty && labelRoutes.isEmpty) return;
    final settings = await template(scope);
    final printers = {
      for (final p in jsonRows(context['printers'])) p['id']: p,
    };
    for (final entry in labelRoutes.entries) {
      final printer = printers[entry.key];
      if (printer?['printer_type'] != 'Label Printer') continue;
      await db
          .into(db.kitchenPrintJobs)
          .insert(
            KitchenPrintJobsCompanion.insert(
              scope: scope,
              printerId: entry.key,
              payload: jsonEncode({
                'kind': 'label',
                'bill_id': billId,
                'document_number': ?saleNumber,
                'table': tableNumber?.trim().isNotEmpty == true
                    ? tableNumber
                    : table,
                'printer_name': printer!['printer_name'],
                'settings': label.toJson(),
                'items': entry.value.map(label.item).toList(),
              }),
            ),
          );
    }
    for (final entry in routes.entries) {
      final printer = printers[entry.key];
      if (printer == null || printer['printer_type'] != 'KOT Printer') continue;
      await db
          .into(db.kitchenPrintJobs)
          .insert(
            KitchenPrintJobsCompanion.insert(
              scope: scope,
              printerId: entry.key,
              payload: jsonEncode({
                'settings': settings.toJson(),
                'profile': profile['name'],
                'bill_id': billId,
                'table': table,
                'timezone': context['business']['timezone'],
                'date': date.toUtc().toIso8601String(),
                'submitter': submitter,
                'station_name': context['station_name'],
                'printer_name': printer['printer_name'],
                'grouping': printer['group_item_by'] ?? 'Order',
                'items': entry.value.map(settings.item).toList(),
              }),
            ),
          );
    }
  }
}
