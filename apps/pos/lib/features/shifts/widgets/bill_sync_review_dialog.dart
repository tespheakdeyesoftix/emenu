import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../../core/sale_reference.dart';
import '../../../shared/detail_dialog.dart';
import '../../register/register_controller.dart';
import '../bill_sync_recovery.dart';

Future<void> showBillSyncReview(
  BuildContext context,
  RegisterController register,
  Json job,
) async {
  final recovery = BillSyncRecovery(register, job);
  final result = await showResponsiveDialog<BillRecoveryAction>(
    context: context,
    barrierDismissible: false,
    builder: (_) => BillSyncReviewDialog(
      job: job,
      inspect: recovery.inspect,
      apply: recovery.apply,
    ),
  );
  if (context.mounted && result != null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          (switch (result) {
            BillRecoveryAction.reload => 'sync_review_reloaded',
            BillRecoveryAction.archiveDuplicate => 'sync_review_archived',
            _ => 'sync_review_queued',
          }).tr,
        ),
      ),
    );
  }
}

class BillSyncReviewDialog extends StatefulWidget {
  const BillSyncReviewDialog({
    super.key,
    required this.job,
    required this.inspect,
    required this.apply,
  });
  final Json job;
  final Future<BillSyncReview> Function() inspect;
  final Future<void> Function(BillSyncReview, BillRecoveryAction) apply;
  @override
  State<BillSyncReviewDialog> createState() => _BillSyncReviewDialogState();
}

class _BillSyncReviewDialogState extends State<BillSyncReviewDialog> {
  BillSyncReview? review;
  BillRecoveryAction? selectedAction;
  String? error;
  String? requestId;
  bool busy = false, applying = false, confirmed = false;
  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check({bool apply = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      applying = apply;
      error = null;
      requestId = null;
      confirmed = false;
    });
    try {
      if (apply) {
        final r = review!;
        final action = selectedAction ?? r.action!;
        await widget.apply(r, action);
        if (mounted) Navigator.pop(context, action);
      } else {
        final r = await widget.inspect();
        if (mounted) {
          setState(() {
            review = r;
            selectedAction = null;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          review = null;
          requestId = e is PosApiError ? e.requestId : null;
          error = switch (e) {
            PosApiError(transient: true) => 'sync_review_read_error',
            PosApiError() => e.code,
            FormatException() => e.message,
            _ => 'sync_review_read_error',
          };
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          applying = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = review;
    final job = widget.job;
    final reference = displaySaleReference(
      job['bill_id'] as String,
      job['number'],
    );
    final choose =
        r?.canArchiveDuplicate == true &&
        r?.action == BillRecoveryAction.separate;
    final action = choose ? selectedAction : r?.action;
    final confirm = switch (action) {
      BillRecoveryAction.separate =>
        r?.closedStoreBill == true
            ? 'sync_review_closed_bill_confirm'
            : 'sync_review_distinct',
      BillRecoveryAction.reload => 'sync_review_replace_confirm',
      BillRecoveryAction.payment => 'sync_review_payment_confirm',
      BillRecoveryAction.archiveDuplicate => 'sync_review_duplicate_confirm',
      BillRecoveryAction.retry => 'sync_review_distinct',
      _ => null,
    };
    final actionLabel = switch (action) {
      BillRecoveryAction.separate =>
        r?.closedStoreBill == true
            ? 'sync_review_closed_bill_send'
            : 'sync_review_separate',
      BillRecoveryAction.reload => 'sync_review_reload',
      BillRecoveryAction.payment => 'sync_review_send_payment',
      BillRecoveryAction.archiveDuplicate => 'sync_review_archive',
      BillRecoveryAction.retryOriginal => 'sync_review_retry_saved',
      _ => 'queue_send',
    };
    final table = job['table_name'];
    return ResponsiveFormDialog(
      title: Text('sync_review'.tr),
      canPop: !applying,
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              [
                reference,
                if (table != null) "${context.seatingText('table')} $table",
              ].join(' · '),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              (job['last_error'] == 'TABLE_OCCUPIED'
                      ? 'sync_review_table_intro'
                      : 'sync_review_bill_intro')
                  .tr,
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!.tr,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (r != null) ...[
              _BillSummary('sync_review_local'.tr, r.local),
              if (r.server case final server?)
                _BillSummary('sync_review_server'.tr, server),
              for (final bill in r.tableBills)
                _BillSummary(context.seatingText('sync_review_on_table'), bill),
              Text(
                'sync_review_next'.tr,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(r.guidance.tr),
              if (r.lookupError != null &&
                  r.action != BillRecoveryAction.retryOriginal &&
                  r.guidance != 'sync_review_lookup_unavailable')
                Text('sync_review_partial_details'.tr),
              if (choose)
                DropdownButtonFormField<BillRecoveryAction>(
                  initialValue: selectedAction,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'sync_review_choose'.tr,
                  ),
                  items: [
                    for (final (value, key) in [
                      (BillRecoveryAction.separate, 'sync_review_separate'),
                      (
                        BillRecoveryAction.archiveDuplicate,
                        'sync_review_archive',
                      ),
                    ])
                      DropdownMenuItem(value: value, child: Text(key.tr)),
                  ],
                  onChanged: busy
                      ? null
                      : (value) => setState(() {
                          selectedAction = value;
                          confirmed = false;
                        }),
                ),
              if (confirm != null)
                CheckboxListTile(
                  value: confirmed,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(confirm.tr),
                  onChanged: busy
                      ? null
                      : (v) => setState(() => confirmed = v == true),
                ),
            ],
            if (!busy)
              TextButton.icon(
                icon: const Icon(Icons.copy_outlined, size: 16),
                label: Text('sync_review_copy'.tr),
                onPressed: () async {
                  final details = [
                    reference,
                    if (table != null) "${context.seatingText('table')} $table",
                    job['last_error'],
                    job['kind'],
                    job['bill_id'],
                    job['job_id'],
                    r?.lookupError?.code,
                    requestId ?? r?.lookupError?.requestId,
                    if (r?.server case final bill?)
                      displaySaleReference(
                        bill['id'] as String,
                        bill['document_number'],
                      ),
                    for (final row in r?.tableBills ?? const <Json>[])
                      displaySaleReference(
                        row['id'] as String,
                        row['document_number'],
                      ),
                  ];
                  await Clipboard.setData(
                    ClipboardData(text: details.whereType<String>().join('\n')),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('sync_review_copied'.tr)),
                    );
                  }
                },
              ),
            if (!busy && job['source'] == 'store')
              Text('sync_review_store_queue_order'.tr),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('sync_review_multiple'.tr),
              children: [
                for (final step in [
                  'sync_review_setup_first',
                  'sync_review_setup_main',
                  'pairing_show_hint',
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(step.tr),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: applying ? null : () => Navigator.pop(context),
          child: Text('sync_review_leave_queued'.tr),
        ),
        if (action != null && r?.lookupError != null)
          TextButton(
            onPressed: busy ? null : () => _check(),
            child: Text('sync_review_check'.tr),
          ),
        if (action == null)
          FilledButton(
            onPressed: busy ? null : () => _check(),
            child: Text('sync_review_check'.tr),
          )
        else
          FilledButton(
            onPressed: busy || (confirm != null && !confirmed)
                ? null
                : () => _check(apply: true),
            child: Text(actionLabel.tr),
          ),
      ],
    );
  }
}

class _BillSummary extends StatelessWidget {
  const _BillSummary(this.label, this.bill);
  final String label;
  final Json bill;
  @override
  Widget build(BuildContext context) {
    final amount = bill['total_minor'], currency = bill['currency'];
    final status = switch (bill['status']) {
      'bill_requested' => 'table_bill_requested',
      'submitted' => 'sales_submitted',
      'paid' => 'closed',
      'cancelled' => 'sales_void',
      'open' => 'table_hold',
      _ => null,
    };
    final lines = jsonRows(bill['lines']);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        enabled: lines.isNotEmpty || jsonRows(bill['payments']).isNotEmpty,
        title: Text(label),
        subtitle: Text(
          [
            displaySaleReference(bill['id'] as String, bill['document_number']),
            if (amount is int && currency is String)
              amount.toMinorCurrency(currency),
            if (status != null) status.tr,
          ].join(' · '),
        ),
        children: [
          for (final line in lines)
            ListTile(
              dense: true,
              title: Text(
                '${line['quantity']} × ${line['product_name'] ?? line['product']?['name'] ?? line['product_id']}',
              ),
              subtitle: _lineDetails(line),
              trailing: line['total_minor'] is int && currency is String
                  ? Text((line['total_minor'] as int).toMinorCurrency(currency))
                  : null,
            ),
          for (final p in jsonRows(bill['payments']))
            ListTile(
              dense: true,
              title: Text(
                p['payment_type_name'] as String? ?? 'queue_payment'.tr,
              ),
              trailing: p['amount_minor'] is int && p['currency'] is String
                  ? Text(
                      (p['amount_minor'] as int).toMinorCurrency(
                        p['currency'] as String,
                      ),
                    )
                  : null,
            ),
        ],
      ),
    );
  }

  Widget? _lineDetails(Json line) {
    final parts = [
      line['portion_name'],
      for (final m in jsonRows(line['modifiers'])) m['label'] ?? m['name'],
      line['note'],
    ].whereType<String>().where((v) => v.isNotEmpty);
    return parts.isEmpty ? null : Text(parts.join(' · '));
  }
}
