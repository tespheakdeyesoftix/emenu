import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:get/get.dart' show Trans;

import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import 'kitchen_order_store.dart';
import 'printer_mapping_store.dart';
import 'receipt_assets.dart';
import 'receipt_printer.dart';
import 'receipt_renderer.dart';
import 'templates/kitchen_order.dart';
import 'templates/label_sticker.dart';

/// The store register owns kitchen delivery for its paired tills as well.
class KitchenDispatcher {
  KitchenDispatcher(
    this.db, {
    PrinterMappingStore? mappings,
    ReceiptPrinter? printer,
  }) : mappings = mappings ?? PrinterMappingStore.instance,
       printer = printer ?? WindowsReceiptPrinter();
  final RegisterDatabase db;
  final PrinterMappingStore mappings;
  final ReceiptPrinter printer;
  final renderer = ReceiptRenderer();
  StreamSubscription<void>? _watch;
  Completer<void>? _printing;
  bool _closed = false;

  Future<void> start(void Function(Object) onError) async {
    // After an interrupted send, let the cashier check the printer before retrying.
    await (db.update(
      db.kitchenPrintJobs,
    )..where((j) => j.status.equals('sending'))).write(
      const KitchenPrintJobsCompanion(
        status: Value('failed'),
        error: Value('kot_interrupted'),
      ),
    );
    if (_closed) return;
    _watch =
        (db.select(db.kitchenPrintJobs)
              ..where((j) => j.status.equals('pending'))
              ..orderBy([(j) => OrderingTerm.asc(j.id)])
              ..limit(1))
            .watch()
            .asyncMap((rows) async {
              if (rows.isEmpty || _closed) return;
              final job = rows.first;
              final printing = _printing = Completer<void>();
              try {
                await deliver(job);
              } catch (error) {
                final detail = error is FormatException
                    ? error.message
                    : error.toString();
                await (db.update(
                  db.kitchenPrintJobs,
                )..where((j) => j.id.equals(job.id))).write(
                  KitchenPrintJobsCompanion(
                    status: const Value('failed'),
                    error: Value(detail),
                  ),
                );
                onError(FormatException('${'kot_failed'.tr}: ${detail.tr}'));
              } finally {
                printing.complete();
                _printing = null;
              }
            })
            .listen((_) {}, onError: onError);
  }

  Future<void> close() async {
    _closed = true;
    await _watch?.cancel();
    await _printing?.future;
  }

  Future<void> deliver(KitchenPrintJob job) async {
    final batch = jsonObjectFromString(job.payload);
    final settings = KitchenOrderTemplate.fromJson(
      jsonObject(batch['settings']),
    );
    final row = db.update(db.kitchenPrintJobs)
      ..where((j) => j.id.equals(job.id));
    if (job.device == null) {
      final devices = (await mappings.read(job.scope))[job.printerId] ?? [];
      if (devices.isEmpty) throw const FormatException('printer_not_assigned');
      await db.transaction(() async {
        final taken = await (db.delete(
          db.kitchenPrintJobs,
        )..where((j) => j.id.equals(job.id) & j.status.equals('pending'))).go();
        if (taken == 0) return;
        for (final device in devices) {
          await db
              .into(db.kitchenPrintJobs)
              .insert(
                KitchenPrintJobsCompanion.insert(
                  scope: job.scope,
                  printerId: job.printerId,
                  payload: job.payload,
                  device: Value(jsonEncode(device.toJson())),
                ),
              );
        }
      });
      return;
    }
    final taken =
        await (db.update(db.kitchenPrintJobs)
              ..where((j) => j.id.equals(job.id) & j.status.equals('pending')))
            .write(const KitchenPrintJobsCompanion(status: Value('sending')));
    if (taken == 0) return;
    final device = ReceiptPrinterSettings.fromJson(
      jsonObjectFromString(job.device!),
    );
    // Orders retain their submitted content. Size and margins follow the
    // stock configured at delivery, including when resuming an older job.
    LabelSticker? label;
    if (batch['kind'] == 'label') {
      final saved = await KitchenOrderStore(db).savedSticker(job.scope);
      final original = jsonObject(batch['settings']);
      label = LabelSticker({
        ...original,
        if (saved != null) ...{
          'width': saved.size.$1,
          'height': saved.size.$2,
          for (final side in LabelSticker.sides)
            'margin_${side}_mm': saved.margin(side),
        },
      });
    }
    final target = await TicketPrintTarget.open(
      printer,
      device,
      label?.size.$1 ?? 80,
      heightMm: label?.size.$2,
    );
    var printed = job.printed;
    final pages =
        label?.pages(jsonRows(batch['items'])) ??
        kitchenPages(batch['grouping'] as String, jsonRows(batch['items']));
    for (final page in pages.skip(printed)) {
      final output = device.name == 'Microsoft Print to PDF'
          ? '${(await receiptDirectory()).path}/${label == null ? 'KOT' : 'Label'}-${job.id}-${printed + 1}.pdf'
          : null;
      await target.printPage(
        (geometry) => label == null
            ? renderer.render(
                data: settings.ticket(
                  batch,
                  page,
                  settings.actualPrinter
                      ? device.displayName
                      : batch['printer_name'] as String,
                ),
                layout: settings.layout,
                printer: geometry,
              )
            : label.render(
                page,
                batch['bill_id'] as String,
                geometry,
                saleNumber: batch['document_number'] as String?,
                tableNumber: batch['table'] as String?,
              ),
        title:
            '${label == null ? settings.title : 'Label'} ${batch['bill_id']} #${printed + 1}',
        outputPath: output,
      );
      await row.write(KitchenPrintJobsCompanion(printed: Value(++printed)));
    }
    await (db.delete(
      db.kitchenPrintJobs,
    )..where((j) => j.id.equals(job.id))).go();
  }
}
