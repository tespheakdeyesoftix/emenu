part of 'register_database.dart';

const billSyncConflictCodes = {'BILL_CHANGED', 'TABLE_OCCUPIED'};
bool isBillSyncConflict(Json job) =>
    job['status'] == 'attention' &&
    billSyncConflictCodes.contains(job['last_error']);

// Each row describes one saved operation. A single bill can have several
// updates waiting before its final checkout is acknowledged.
extension ShiftSyncQueue on RegisterDatabase {
  Selectable<Json> pendingBillJobs(String profileId) => customSelect(
    r"""
    WITH head AS (
      SELECT command_id FROM store_operating_events
      WHERE status != 'synced' ORDER BY sequence LIMIT 1
    ), jobs AS (
      SELECT 'payment' AS source, s.id AS job_id, s.id AS bill_id,
        s.profile_id, s.operator_id, j.status, j.attempts, j.last_error,
        s.created_at AS stamp, j.retry_at,
        CASE WHEN s.reverses_sale_id IS NULL THEN 'checkout' ELSE 'reversal' END AS kind,
        json_extract(s.request, '$.draft') AS payload, NOT EXISTS(SELECT 1 FROM head) AS actionable
      FROM sale_outbox j JOIN local_sales s ON s.id=j.sale_id
      WHERE s.profile_id=?1 AND j.status!='synced'
        AND NOT EXISTS (SELECT 1 FROM store_operating_events e
          WHERE e.command_id=coalesce(json_extract(s.request,'$.register_command_id'),s.id)
            AND e.resource_id=s.id AND e.kind IN ('checkout','reversal'))
      UNION ALL
      SELECT 'order', j.command_id, j.sale_id, j.profile_id, j.operator_id,
        j.status, j.attempts, j.last_error, c.created_at, j.retry_at,
        CASE WHEN j.cancel=1 THEN 'cancel_sale'
          WHEN json_extract(j.payload,'$.split_operation') IS NOT NULL THEN 'split_bill'
          WHEN json_extract(j.payload,'$.cancel_print_bill')=1 THEN 'cancel_print_bill'
          ELSE 'submit_sale' END,
        j.payload, NOT EXISTS(SELECT 1 FROM head)
      FROM submitted_order_jobs j LEFT JOIN register_commands c ON c.id=j.command_id
      WHERE j.profile_id=?1 AND j.status!='synced'
      UNION ALL
      SELECT 'store', e.command_id, e.resource_id, e.profile_id, e.operator_id,
        e.status, e.attempts, e.last_error, unixepoch(json_extract(e.envelope,'$.occurred_at')),
        e.retry_at, e.kind, json_extract(e.envelope,'$.payload'),
        e.command_id=(SELECT command_id FROM head)
      FROM store_operating_events e WHERE e.profile_id=?1 AND e.status!='synced'
        AND e.kind IN ('checkout','reversal','submit_sale','cancel_sale','split_bill','cancel_print_bill','reopen_sale','service_timing')
    ), details AS (
      SELECT j.*, coalesce(h.payload,d.payload) AS saved, s.request AS sale,
        s.total AS paid_total, s.currency AS paid_currency, o.display_name AS cashier
      FROM jobs j
      LEFT JOIN held_bills h ON h.id=j.bill_id AND h.profile_id=j.profile_id
      LEFT JOIN discarded_bills d ON d.id=j.job_id AND d.profile_id=j.profile_id
      LEFT JOIN local_sales s ON s.id=j.bill_id AND s.profile_id=j.profile_id
      LEFT JOIN register_operators o ON o.id=j.operator_id
    )
    SELECT source, job_id, bill_id, status, attempts, last_error, stamp, retry_at, actionable,
      profile_id, operator_id,
      coalesce(json_extract(payload,'$.table_id'),json_extract(saved,'$.table_id'),
        json_extract(sale,'$.draft.table_id')) AS table_id,
      CASE WHEN kind='submit_sale' AND json_extract(payload,'$.request_bill')=1 THEN 'request_bill'
        WHEN kind='service_timing' AND json_extract(payload,'$.start')=1 THEN 'start_service'
        WHEN kind='service_timing' THEN 'finish_service' ELSE kind END AS kind,
      coalesce(json_extract(payload,'$.expected_context.shift_id'),
        json_extract(payload,'$.split_operation.expected_context.shift_id'),
        json_extract(saved,'$.operating_context.shift_id'),
        json_extract(sale,'$.draft.expected_context.shift_id')) AS shift_id,
      coalesce(json_extract(payload,'$.expected_context.working_day_id'),
        json_extract(payload,'$.split_operation.expected_context.working_day_id'),
        json_extract(saved,'$.operating_context.working_day_id'),
        json_extract(sale,'$.draft.expected_context.working_day_id')) AS working_day_id,
      coalesce(json_extract(payload,'$.document_number'),json_extract(saved,'$.document_number'),
        json_extract(sale,'$.receipt.document_number'),json_extract(sale,'$.document_number')) AS number,
      coalesce(json_extract(payload,'$.table_label'),json_extract(saved,'$.table_label'),
        json_extract(sale,'$.receipt.table_label')) AS table_name,
      coalesce(json_extract(payload,'$.customer_name'),json_extract(saved,'$.customer_name'),
        json_extract(sale,'$.receipt.customer_name')) AS customer,
      coalesce(cashier,json_extract(payload,'$.receipt.operator_name'),
        json_extract(saved,'$.operator_name'),json_extract(sale,'$.receipt.operator_name')) AS cashier,
      coalesce(CASE WHEN source='payment' OR kind='reversal' THEN paid_total END,json_extract(payload,'$.total_minor'),
        json_extract(payload,'$.expected_total_minor'),json_extract(saved,'$.total_minor'),paid_total) AS amount,
      coalesce(json_array_length(payload,'$.lines'),json_array_length(saved,'$.lines'),
        json_array_length(sale,'$.quote')) AS line_count,
      coalesce(json_extract(payload,'$.currency'),json_extract(saved,'$.currency'),paid_currency) AS currency
    FROM details ORDER BY stamp, job_id
    """,
    variables: [Variable(profileId)],
    readsFrom: {
      saleOutbox,
      localSales,
      storeOperatingEvents,
      submittedOrderJobs,
      registerCommands,
      registerOperators,
      heldBills,
      discardedBills,
    },
  ).map((row) => Map<String, dynamic>.from(row.data));

  Future<void> retryPendingBills(
    String profileId, {
    String? shiftId,
    String? billId,
    String? reviewedJobId,
    String? reviewedSource,
  }) => transaction(() async {
    final queue = await pendingBillJobs(profileId).get();
    final blockedBills = queue
        .where(isBillSyncConflict)
        .map((j) => j['bill_id'])
        .toSet();
    final jobs = queue.where(
      (row) =>
          row['actionable'] == 1 &&
          (reviewedJobId == null
              ? !blockedBills.contains(row['bill_id'])
              : row['job_id'] == reviewedJobId &&
                    row['source'] == reviewedSource &&
                    isBillSyncConflict(row)) &&
          (shiftId == null || row['shift_id'] == shiftId) &&
          (billId == null || row['bill_id'] == billId),
    );
    final now = Value(DateTime.now().toUtc());
    for (final job in jobs) {
      final id = job['job_id'] as String;
      switch (job['source']) {
        case 'payment':
          await (update(saleOutbox)..where(
                (row) =>
                    row.saleId.equals(id) & row.status.equals('synced').not(),
              ))
              .write(
                SaleOutboxCompanion(
                  status: const Value('pending'),
                  retryAt: now,
                ),
              );
        case 'order':
          await (update(submittedOrderJobs)..where(
                (row) =>
                    row.commandId.equals(id) & row.profileId.equals(profileId),
              ))
              .write(
                SubmittedOrderJobsCompanion(
                  status: const Value('pending'),
                  retryAt: now,
                ),
              );
        case 'store':
          final head = await nextStoreEvent();
          if (head != null && head.commandId == id) {
            await _requeueStoreEvent(head);
          }
      }
    }
  });
}
