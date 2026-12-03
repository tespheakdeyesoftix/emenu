import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show Value, BooleanExpressionOperators;

import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import '../register/register_controller.dart';
import '../sales/sale/editable_bill_snapshot.dart';
import '../sales/sale/sale_service.dart' show HeldBillMethods;

enum BillRecoveryAction { retry, separate, reload, payment, archiveDuplicate }

class BillSyncReview {
  const BillSyncReview(
    this.job,
    this.local,
    this.server,
    this.guidance, {
    this.action,
    this.tableBills = const [],
    this.localVersion,
    this.canArchiveDuplicate = false,
  });
  final Json job, local;
  final Json? server;
  final List<Json> tableBills;
  final String guidance;
  final BillRecoveryAction? action;
  final bool canArchiveDuplicate;
  final Object? localVersion;
}

typedef _LocalState = ({
  List<Json> jobs,
  HeldBill? held,
  SubmittedOrderJob? order,
  LocalSale? sale,
  SaleOutboxData? outbox,
  bool inCart,
});

class BillSyncRecovery {
  BillSyncRecovery(this.register, this.job)
    : setup = register.installation.value!,
      actor = register.operator.value!.id;

  final RegisterController register;
  final RegisterInstallation setup;
  final String actor;
  final Json job;
  String get id => job['bill_id'] as String;
  RegisterDatabase get db => register.database;
  static const changed = FormatException('sync_review_changed');
  static const equal = DeepCollectionEquality();

  void _checkSession() {
    if (register.installation.value != setup ||
        register.operator.value?.id != actor ||
        register.operator.value?.accessRevoked != false ||
        (job['profile_id'] != null && job['profile_id'] != setup.profileId)) {
      throw changed;
    }
  }

  Future<_LocalState> _state() async {
    final jobs = (await db.pendingBillJobs(setup.profileId).get())
        .where((j) => j['bill_id'] == id)
        .toList();
    final current = jobs
        .where(
          (j) => j['job_id'] == job['job_id'] && j['source'] == job['source'],
        )
        .firstOrNull;
    if (current == null ||
        !isBillSyncConflict(current) ||
        !equal.equals(current, job) ||
        current['actionable'] != 1) {
      throw changed;
    }
    return (
      jobs: jobs,
      order: current['source'] == 'order'
          ? await (db.select(db.submittedOrderJobs)..where(
                  (r) => r.commandId.equals(current['job_id'] as String),
                ))
                .getSingle()
          : null,
      held: await db.heldBill(setup.profileId, id),
      sale:
          await (db.select(db.localSales)..where(
                (r) => r.id.equals(id) & r.profileId.equals(setup.profileId),
              ))
              .getSingleOrNull(),
      outbox: await (db.select(
        db.saleOutbox,
      )..where((r) => r.saleId.equals(id))).getSingleOrNull(),
      inCart:
          register.sales.activeBillId == id ||
          await (db.select(db.registerCartDrafts)
                    ..where(
                      (r) =>
                          r.profileId.equals(setup.profileId) &
                          r.billId.equals(id),
                    )
                    ..limit(1))
                  .getSingleOrNull() !=
              null,
    );
  }

  Object _version(_LocalState s) => [
    s.jobs,
    s.held?.toJson(),
    s.order?.toJson(),
    s.sale?.toJson(),
    s.outbox?.toJson(),
    s.inCart,
  ];

  Future<Json> _readBill(String billId) async {
    final bill = await register.readSalesHistory(actor, saleId: billId);
    if (bill['id'] != billId ||
        bill['business_id'] != setup.businessId ||
        bill['profile_id'] != setup.profileId ||
        bill['branch_id'] != setup.branchId ||
        bill['revision'] is! int) {
      throw changed;
    }
    return bill;
  }

  Future<BillSyncReview> inspect() async {
    _checkSession();
    final summary = {
      'id': id,
      'document_number': job['number'],
      'table_label': job['table_name'],
      'total_minor': job['amount'],
      'currency': job['currency'] ?? register.currency,
    };
    if (register.network.isTill) {
      return BillSyncReview(job, summary, null, 'sync_review_host');
    }
    if (!register.online.value) {
      return BillSyncReview(job, summary, null, 'queue_offline');
    }
    final s = await db.transaction(_state);
    final request = s.sale == null
        ? null
        : jsonObjectFromString(s.sale!.request);
    final held = s.held == null ? null : jsonObjectFromString(s.held!.payload);
    final payload = s.order == null
        ? null
        : jsonObjectFromString(s.order!.payload);
    final isPayment = job['source'] == 'payment';
    // A paid local sale may be waiting immediately behind its last order update.
    // It is safe to consume that update with checkout only if the two drafts
    // describe exactly the same operation and the server already has its quote.
    final orderBeforePayment =
        payload != null &&
        request != null &&
        s.jobs.length == 2 &&
        s.jobs.any(
          (j) =>
              j['source'] == 'payment' &&
              j['kind'] == 'checkout' &&
              (j['status'] == 'pending' || j['last_error'] == 'BILL_CHANGED'),
        ) &&
        job['kind'] == 'submit_sale' &&
        _sameFinalDraft(payload, request);
    final event = job['source'] == 'store' ? await db.nextStoreEvent() : null;
    if (job['source'] == 'store' && event?.commandId != job['job_id']) {
      throw changed;
    }
    final eventData = event == null
        ? null
        : jsonObjectFromString(event.envelope)['payload'] as Map?;
    final local = {
      ...summary,
      'lines':
          eventData?['lines'] ??
          (isPayment || orderBeforePayment
              ? (request?['quote'])
              : (held?['print_lines'] ?? held?['lines'] ?? payload?['lines'])),
      if (isPayment || orderBeforePayment) 'payments': request?['payments'],
      if (eventData?['payments'] != null) 'payments': eventData?['payments'],
    };
    final savedDraft = s.outbox?.serverDraft;
    final remoteId = isPayment && savedDraft != null
        ? jsonObjectFromString(savedDraft)['id'] as String
        : id;
    Json? server;
    try {
      server = await _readBill(remoteId);
    } on PosApiError catch (e) {
      if (e.status != 404 || e.code != 'NOT_FOUND') rethrow;
    }
    _checkSession();
    final canAct =
        register.context['read_only'] != true && !register.mobileOrderMode;
    final ownOrManager =
        job['operator_id'] == actor ||
        const {'manager', 'owner'}.contains(register.operator.value?.role);
    final simpleOrder =
        canAct &&
        ownOrManager &&
        s.jobs.length == 1 &&
        !register.storeOperations &&
        s.sale == null &&
        held != null &&
        payload != null &&
        const {'submit_sale', 'request_bill'}.contains(job['kind']) &&
        !s.inCart &&
        payload['move_table'] != true &&
        payload['merge_bill'] != true &&
        payload['split_root_id'] == null &&
        held['split_root_id'] == null &&
        const {'submitted', 'bill_requested'}.contains(held['status']);
    BillSyncReview result(
      String hint, {
      BillRecoveryAction? action,
      List<Json> tableBills = const [],
      bool canArchiveDuplicate = false,
    }) => BillSyncReview(
      job,
      local,
      server,
      hint,
      action: action,
      tableBills: tableBills,
      localVersion: _version(s),
      canArchiveDuplicate: canArchiveDuplicate,
    );
    if (server != null &&
        const {'paid', 'cancelled'}.contains(server['status'])) {
      return result('sync_review_closed');
    }
    if (job['last_error'] == 'TABLE_OCCUPIED') {
      final tableId = job['table_id'];
      if (tableId == null) return result('sync_review_table_unknown');
      final tables = await register.readTablesForSyncReview(
        actor,
        setup.profileId,
      );
      _checkSession();
      final table = tables.where((t) => t['id'] == tableId).firstOrNull;
      if (table == null) return result('sync_review_table_unknown');
      final ids = {
        if (table['open_sale_id'] case final String id) id,
        for (final row in jsonRows(table['pending_sales'])) row['id'] as String,
      };
      final bills = <Json>[];
      for (final billId in ids) {
        final bill = server != null && billId == remoteId
            ? server
            : await _readBill(billId);
        if (bill['table_id'] != tableId ||
            !const {
              'open',
              'submitted',
              'bill_requested',
            }.contains(bill['status'])) {
          throw changed;
        }
        bills.add(bill);
      }
      _checkSession();
      if (table['open_sale_id'] == null &&
          bills.isEmpty &&
          const {'available', 'booked'}.contains(table['status'])) {
        return result(
          'sync_review_free',
          action: canAct ? BillRecoveryAction.retry : null,
        );
      }
      final separate =
          simpleOrder &&
          server == null &&
          bills.isNotEmpty &&
          payload['hosted_revision'] == null &&
          payload['additional_table_bill'] != true &&
          register.context['capabilities']?['additional_table_bills'] == true;
      final duplicate =
          simpleOrder &&
          server == null &&
          bills.length == 1 &&
          held['status'] == 'submitted' &&
          held['document_number'] == null &&
          held['operating_context']?['business_date'] ==
              bills.single['business_date'] &&
          s.held?.workingDayId == bills.single['working_day_id'] &&
          held['customer_id'] == bills.single['customer_id'] &&
          held['note'] == bills.single['note'] &&
          !jsonRows(held['lines']).any((l) => l['online_order'] != null) &&
          payload['hosted_revision'] == null &&
          register.allowsAction('allow_void_bill') &&
          _sameOrderContents(local, bills.single) &&
          jsonRows(held['voided_lines']).isEmpty &&
          jsonRows(bills.single['voided_lines']).isEmpty;
      return result(
        duplicate
            ? 'sync_review_duplicate_hint'
            : separate
            ? 'sync_review_separate_hint'
            : 'sync_review_occupied_hint',
        action: separate
            ? BillRecoveryAction.separate
            : duplicate
            ? BillRecoveryAction.archiveDuplicate
            : null,
        tableBills: bills,
        canArchiveDuplicate: duplicate,
      );
    }
    if (server == null) return result('sync_review_missing');
    if (s.inCart && !isPayment) return result('sync_review_cart');
    if (simpleOrder &&
        register.allowsAction('allow_void_bill') &&
        (held['status'] != 'bill_requested' || server['status'] == 'bill_requested' ||
            register.allowsAction('allow_cancel_print_bill')) &&
        const {'submitted', 'bill_requested'}.contains(server['status']) &&
        (held['document_number'] == null ||
            held['document_number'] == server['document_number']) &&
        server['split_root_id'] == null &&
        server['working_day_id'] == s.held?.workingDayId &&
        server['working_day_id'] ==
            register.operatingContext['working_day_id']) {
      return result(
        'sync_review_reload_hint',
        action: BillRecoveryAction.reload,
      );
    }
    if (((isPayment && s.jobs.length == 1 && job['kind'] == 'checkout') ||
            (orderBeforePayment &&
                server['status'] == 'submitted' &&
                s.outbox?.serverDraft == null &&
                (s.sale?.operatorId == actor ||
                    const {
                      'manager',
                      'owner',
                    }.contains(register.operator.value?.role)))) &&
        canAct &&
        ownOrManager &&
        register.allowsAction('allow_process_payment') &&
        s.sale?.settlement == null &&
        s.sale != null &&
        (savedDraft != null ||
            request?['submitted_order'] == true ||
            request?['bill_requested'] == true) &&
        _matchesCheckout(s.sale!, request!, server)) {
      return result(
        'sync_review_payment_hint',
        action: BillRecoveryAction.payment,
      );
    }
    return result('sync_review_manual');
  }

  Future<void> apply(BillSyncReview reviewed, BillRecoveryAction action) async {
    final current = await inspect();
    if ((action == BillRecoveryAction.archiveDuplicate
            ? !reviewed.canArchiveDuplicate || !current.canArchiveDuplicate
            : reviewed.action != action || current.action != action) ||
        !equal.equals(current.server, reviewed.server) ||
        !equal.equals(current.tableBills, reviewed.tableBills) ||
        !equal.equals(current.localVersion, reviewed.localVersion)) {
      throw changed;
    }
    await db.transaction(() async {
      final s = await _state();
      _checkSession();
      if (register.network.isTill ||
          !register.online.value ||
          register.context['read_only'] == true ||
          !equal.equals(_version(s), current.localVersion)) {
        throw changed;
      }
      if (action == BillRecoveryAction.reload ||
          action == BillRecoveryAction.separate ||
          action == BillRecoveryAction.archiveDuplicate) {
        final held = s.held!;
        final server = current.server;
        final replacement = action == BillRecoveryAction.reload
            ? editableBillSnapshot(
                server!,
                register.snapshot.value!,
                register.operatingContext,
              )
            : {
                ...jsonObjectFromString(held.payload),
                'additional_table_bill': true,
              };
        // Keep the original local bill and command together with the reviewed evidence.
        await db.customStatement(
          '''INSERT INTO order_sync_reconciliations
          (command_id,bill_id,target_bill_id,profile_id,reconciled_at,evidence) VALUES(?,?,?,?,?,?)''',
          [
            '${s.order!.commandId}/${action.name}/${held.revision}',
            id,
            action == BillRecoveryAction.archiveDuplicate
                ? current.tableBills.single['id']
                : id,
            setup.profileId,
            DateTime.now().toUtc().toIso8601String(),
            jsonEncode({
              'action': action.name,
              'operator_id': actor,
              'job': s.order!.toJson(),
              'held': held.toJson(),
              'server': server,
              'table_bills': current.tableBills,
            }),
          ],
        );
        if (action == BillRecoveryAction.archiveDuplicate) {
          final saved = jsonObjectFromString(held.payload);
          await db.recordDiscardedBill(
            commandId: s.order!.commandId,
            bill: held,
            operatorName: register.operator.value!.displayName,
            time: DateTime.now().toUtc(),
            operating: jsonObject(saved['operating_context']),
            payload: {
              ...saved,
              'status': 'void',
              'voided_from_status': saved['status'],
              'reason': 'Duplicate local order',
              'duplicate_of': current.tableBills.single['id'],
            },
          );
        } else {
          await db.holdBill(
            id: id,
            profileId: setup.profileId,
            payload: replacement,
            tableId: action == BillRecoveryAction.reload
                ? server!['table_id'] as String?
                : held.tableId,
            workingDayId: held.workingDayId,
            revision: held.revision,
            allowOccupiedTable: true,
          );
        }
        final row = s.order!;
        if (action != BillRecoveryAction.separate) {
          await (db.delete(
            db.submittedOrderJobs,
          )..where((r) => r.sequence.equals(row.sequence))).go();
          return;
        }
        await (db.update(
          db.submittedOrderJobs,
        )..where((r) => r.sequence.equals(row.sequence))).write(
          SubmittedOrderJobsCompanion(
            payload: Value(
              jsonEncode({
                ...jsonObjectFromString(row.payload),
                'additional_table_bill': true,
              }),
            ),
          ),
        );
      } else if (action == BillRecoveryAction.payment) {
        await db.saveServerDraft(id, current.server!);
        if (s.order case final order?) {
          await db.customStatement(
            '''INSERT INTO order_sync_reconciliations
            (command_id,bill_id,target_bill_id,profile_id,reconciled_at,evidence)
            VALUES(?,?,?,?,?,?)''',
            [
              order.commandId,
              id,
              id,
              setup.profileId,
              DateTime.now().toUtc().toIso8601String(),
              jsonEncode({
                'reason': 'order_matched_before_checkout',
                'operator_id': actor,
                'job': order.toJson(),
                'checkout': s.sale!.toJson(),
                'server': current.server,
              }),
            ],
          );
          await (db.delete(
            db.submittedOrderJobs,
          )..where((r) => r.sequence.equals(order.sequence))).go();
          await (db.update(
            db.saleOutbox,
          )..where((r) => r.saleId.equals(id))).write(
            SaleOutboxCompanion(
              status: const Value('pending'),
              retryAt: Value(DateTime.now().toUtc()),
            ),
          );
          return;
        }
      }
      await db.retryPendingBills(
        setup.profileId,
        billId: id,
        reviewedJobId: job['job_id'] as String,
        reviewedSource: job['source'] as String,
      );
    });
    register.wakeSaleSync();
  }
}

bool _sameFinalDraft(Json order, Json request) {
  if (request['submitted_order'] != true ||
      request['bill_requested'] == true ||
      [
        'merge_bill',
        'move_table',
        'request_bill',
        'cancel_print_bill',
      ].any((key) => order[key] == true) ||
      order['split_operation'] != null ||
      order['split_root_id'] != null ||
      jsonRows(order['voided_lines']).isNotEmpty) {
    return false;
  }
  Json content(Json draft) => Map.of(draft)
    ..remove('hosted_revision')
    ..remove('register_command_id');
  final finalDraft = content(jsonObject(request['draft']));
  // A receipt number first allocated at checkout was never part of the order.
  if (order['document_number'] == null && order['document_claim'] == null) {
    finalDraft.remove('document_number');
    finalDraft.remove('document_claim');
  }
  return BillSyncRecovery.equal.equals(content(order), finalDraft);
}

bool _sameOrderContents(Json local, Json remote) {
  if (local['currency'] == null ||
      local['currency'] != remote['currency'] ||
      local['total_minor'] is! int ||
      local['total_minor'] != remote['total_minor'] ||
      local['lines'] is! List ||
      remote['lines'] is! List) {
    return false;
  }
  List<String> contents(Json bill) =>
      jsonRows(bill['lines'])
          .map(
            (line) => jsonEncode([
              line['product_id'],
              line['product_name'],
              line['portion_id'],
              line['quantity'],
              line['unit_price_minor'],
              line['total_minor'],
              line['note'],
              (jsonRows(line['modifiers'])
                  .map((m) => m['id'] as String)
                  .toList()
                ..sort()),
            ]),
          )
          .toList()
        ..sort();
  return BillSyncRecovery.equal.equals(contents(local), contents(remote));
}

// The saved payment can use a newer revision only when it would settle the
// same unpaid quote. The checkout endpoint checks this revision once more.
bool _matchesCheckout(LocalSale sale, Json request, Json bill) {
  final draft = jsonObject(request['draft']);
  final expected = jsonObject(draft['expected_context']);
  if (!const {'open', 'submitted', 'bill_requested'}.contains(bill['status']) ||
      (request['bill_requested'] == true &&
          bill['status'] != 'bill_requested') ||
      bill['payments'] is! List ||
      jsonRows(bill['payments']).isNotEmpty ||
      bill['working_day_id'] != expected['working_day_id'] ||
      (draft['posting_date'] ?? expected['business_date']) !=
          bill['business_date'] ||
      sale.total != bill['total_minor'] ||
      sale.currency != bill['currency'] ||
      request['exchange_rate'] != bill['secondary_exchange_rate'] ||
      bill['split_root_id'] != null ||
      draft['split_root_id'] != null ||
      bill['document_number'] != null &&
          bill['document_number'] != request['document_number'] ||
      !BillSyncRecovery.equal.equals(
        bill['bill_discount'],
        draft['bill_discount'],
      ) ||
      !BillSyncRecovery.equal.equals(bill['tax_rule'], request['tax_rule']) ||
      const [
        'note',
        'table_id',
        'customer_id',
        'guest_cover',
        'delivery_company',
      ].any((k) => draft[k] != bill[k]) ||
      (draft.containsKey('sale_type') &&
          draft['sale_type'] != bill['sale_type']) ||
      jsonRows(bill['voided_lines']).isNotEmpty ||
      jsonRows(draft['voided_lines']).isNotEmpty ||
      jsonRows(request['voided_lines']).isNotEmpty) {
    return false;
  }
  final quote = jsonRows(request['quote']);
  final lines = jsonRows(bill['lines']);
  if (quote.isEmpty || quote.length != lines.length) return false;
  for (var i = 0; i < quote.length; i++) {
    final a = quote[i], b = lines[i];
    if (const [
          'product_id',
          'portion_id',
          'product_name',
          'quantity',
          'unit_price_minor',
          'subtotal_minor',
          'total_minor',
          'tax_minor',
          'note',
          'base_price_override_minor',
          'price_change_reason',
          'free_reason',
          'discount_note',
          'discount_bps',
        ].any((k) => a[k] != b[k]) ||
        const [
          'line_key',
          'order_session',
          'price_list_id',
          'tax_1_amount',
          'tax_2_amount',
          'tax_3_amount',
          'total_tax_amount',
        ].any((k) => a[k] != null && a[k] != b[k]) ||
        (a['discount_minor'] ?? 0) != (b['discount_minor'] ?? 0) ||
        (a['is_free'] == true) != (b['is_free'] == true) ||
        !BillSyncRecovery.equal.equals(
          a['modifier_ids'] ?? [],
          jsonRows(b['modifiers']).map((m) => m['id']).toList(),
        )) {
      return false;
    }
  }
  return true;
}
