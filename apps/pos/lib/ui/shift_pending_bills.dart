import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../shared/seating_labels.dart';
import '../core/currency_format.dart';
import '../shared/mobile_pull_to_refresh.dart';
import '../auths/login_service.dart';
import '../auths/widgets/switch_user_dialog_widget.dart';
import '../core/pos_api.dart';
import '../core/register_database.dart' show isBillSyncConflict;
import '../features/sales/sale/sale_history_entry.dart'
    show displaySaleReference;
import '../shared/surface_card.dart';

class ShiftPendingBills extends StatefulWidget {
  const ShiftPendingBills({
    super.key,
    required this.jobs,
    required this.failed,
    required this.online,
    required this.shiftId,
    required this.allShifts,
    required this.currency,
    required this.timestamp,
    required this.onScopeChanged,
    required this.onSend,
    required this.onReview,
    required this.onRefresh,
    this.storeAttention,
  });

  final List<Json>? jobs;
  final bool failed, online, allShifts;
  final String? shiftId, currency;
  final String Function(Object?) timestamp;
  final ValueChanged<bool> onScopeChanged;
  final Future<void> Function(String? shiftId, String? billId) onSend;
  final Future<void> Function(Json job) onReview;
  final Future<void> Function() onRefresh;
  final Widget? storeAttention;

  @override
  State<ShiftPendingBills> createState() => _ShiftPendingBillsState();
}

class _ShiftPendingBillsState extends State<ShiftPendingBills> {
  String? sending;

  Future<void> _send(String? id) async {
    if (sending != null) return;
    setState(() => sending = id ?? '');
    try {
      await widget.onSend(widget.allShifts ? null : widget.shiftId, id);
    } finally {
      if (mounted) setState(() => sending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bills = <String, List<Json>>{};
    for (final job in widget.jobs ?? const <Json>[]) {
      if (!widget.allShifts && job['shift_id'] != widget.shiftId) continue;
      bills.putIfAbsent(job['bill_id'] as String, () => []).add(job);
    }
    final theme = Theme.of(context);
    final canSend = widget.online && !widget.failed && sending == null;
    bool needsAttention(List<Json> jobs) =>
        jobs.any((job) => job['status'] == 'attention');
    final ordered = [
      ...bills.entries.where((entry) => needsAttention(entry.value)),
      ...bills.entries.where((entry) => !needsAttention(entry.value)),
    ];
    final sendable = ordered.any(
      (bill) =>
          !bill.value.any(isBillSyncConflict) &&
          bill.value.any((job) => job['actionable'] == 1),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              if (widget.shiftId != null)
                Wrap(
                  spacing: 6,
                  children: [
                    for (final (all, label) in [
                      (false, 'shift_current'),
                      (true, 'queue_all_shifts'),
                    ])
                      ChoiceChip(
                        label: Text(label.tr),
                        selected: widget.allShifts == all,
                        onSelected: (_) => widget.onScopeChanged(all),
                      ),
                  ],
                )
              else
                Text('queue_all_shifts'.tr, style: theme.textTheme.titleMedium),
              FilledButton.icon(
                onPressed: canSend && sendable ? () => _send(null) : null,
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text('queue_send_all'.tr),
              ),
            ],
          ),
        ),
        if (sending != null) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: MobilePullToRefresh(
            onRefresh: widget.onRefresh,
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
              itemCount: ordered.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.storeAttention != null) widget.storeAttention!,
                      if (!widget.online)
                        _QueueNotice(
                          Icons.cloud_off_outlined,
                          'queue_offline'.tr,
                        ),
                      if (widget.failed)
                        _QueueNotice(
                          Icons.sync_problem,
                          'queue_unavailable'.tr,
                          action: TextButton(
                            onPressed: widget.onRefresh,
                            child: Text('retry'.tr),
                          ),
                        )
                      else if (widget.jobs == null)
                        const Padding(
                          padding: EdgeInsets.all(28),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (ordered.isEmpty)
                        _QueueNotice(
                          Icons.check_circle_outline,
                          'queue_empty'.tr,
                        ),
                    ],
                  );
                }
                final bill = ordered[index - 1];
                return Padding(
                  key: ValueKey(bill.key),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _PendingBillCard(
                    jobs: bill.value,
                    currency: widget.currency,
                    stamp: widget.timestamp,
                    sending: sending == bill.key,
                    canSend: canSend,
                    onSend: () => _send(bill.key),
                    onReview: widget.onReview,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _QueueNotice extends StatelessWidget {
  const _QueueNotice(this.icon, this.message, {this.action});
  final IconData icon;
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SurfaceCard(
      child: Row(
        spacing: 10,
        children: [
          Icon(icon),
          Expanded(child: Text(message)),
          ?action,
        ],
      ),
    ),
  );
}

class _PendingBillCard extends StatelessWidget {
  const _PendingBillCard({
    required this.jobs,
    required this.currency,
    required this.stamp,
    required this.sending,
    required this.canSend,
    required this.onSend,
    required this.onReview,
  });
  final List<Json> jobs;
  final String? currency;
  final String Function(Object?) stamp;
  final bool sending, canSend;
  final VoidCallback onSend;
  final Future<void> Function(Json job) onReview;

  String _time(Object? seconds) => seconds is int
      ? stamp(DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true))
      : '';

  String _kind(Json job) => (switch (job['kind']) {
    'checkout' => 'queue_payment',
    'reversal' => 'reverse_sale',
    'reopen_sale' => 'reopen_order',
    'request_bill' => 'table_bill_requested',
    'cancel_sale' => 'sale_void_bill',
    'cancel_print_bill' => 'cancel_print_bill',
    'split_bill' => 'split_bill',
    'start_service' => 'therapist_start_service',
    'finish_service' => 'therapist_finish_service',
    _ => 'sales_submitted',
  }).tr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final latest = jobs.last;
    Object? detail(String field) =>
        jobs.reversed.map((j) => j[field]).nonNulls.firstOrNull;
    final amount = detail('amount');
    final code = detail('currency') as String? ?? currency;
    final attention = jobs.any((job) => job['status'] == 'attention');
    final actionable = jobs.any((job) => job['actionable'] == 1);
    final conflicts = jobs.where(
      (j) => isBillSyncConflict(j) && j['actionable'] == 1,
    );
    final conflict =
        conflicts.where((j) => j['source'] == 'order').firstOrNull ??
        conflicts.firstOrNull;
    final signIn = jobs.any(
      (job) =>
          job['status'] == 'attention' &&
          job['last_error'] == 'SIGN_IN_REQUIRED',
    );
    final lastError = jobs.reversed
        .map((job) => job['last_error'])
        .whereType<String>()
        .firstOrNull;
    final title = displaySaleReference(
      latest['bill_id'] as String,
      detail('number'),
    );
    final color = attention
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    final meta = [
      if (detail('table_name') case final String table when table.isNotEmpty)
        "${context.seatingText('table')} $table",
      if (detail('customer') case final String customer
          when customer.isNotEmpty)
        customer,
      if (detail('cashier') case final String name when name.isNotEmpty) name,
      _time(latest['stamp']),
    ].where((text) => text.isNotEmpty).join('  ·  ');
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            title: Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                if (amount is int && code != null)
                  Text(
                    amount.toMinorCurrency(code),
                    style: theme.textTheme.titleMedium,
                  ),
              ],
            ),
            subtitle: meta.isEmpty ? null : Text(meta),
            children: [
              const Divider(height: 1),
              for (final job in jobs)
                ListTile(
                  dense: true,
                  leading: Icon(
                    job['status'] == 'attention'
                        ? Icons.sync_problem
                        : Icons.schedule,
                    size: 18,
                  ),
                  title: Text(_kind(job)),
                  subtitle: Text(
                    [
                      _time(job['stamp']),
                      if (job['cashier'] case final String name) name,
                      if (job['line_count'] case final int count)
                        'queue_lines'.trParams({'count': '$count'}),
                      if (job['attempts'] != 0)
                        "${'queue_attempts'.tr} ${job['attempts']}",
                      if (job['last_error'] case final String error) error.tr,
                      if (job['status'] == 'pending' &&
                          job['last_error'] != null &&
                          job['retry_at'] is int)
                        "${'queue_next_retry'.tr} ${_time(job['retry_at'])}",
                    ].where((s) => s.isNotEmpty).join('  ·  '),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 8),
            child: Row(
              spacing: 8,
              children: [
                Icon(
                  attention ? Icons.sync_problem : Icons.schedule,
                  color: color,
                  size: 16,
                ),
                Expanded(
                  child: Text(
                    [
                      (attention ? 'shift_sync_attention' : 'pending').tr,
                      if (!actionable)
                        'queue_earlier'.tr
                      else if (conflict != null)
                        (conflict['last_error'] as String).tr
                      else if (lastError != null)
                        lastError.tr
                      else
                        _kind(latest),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: conflict != null && !sending
                      ? () => onReview(conflict)
                      : !canSend || !actionable
                      ? null
                      : signIn
                      ? () => showDialog<void>(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) => SwitchUserDialogWidget(
                            service: Get.find<LoginService>(),
                            usePassword: true,
                          ),
                        )
                      : onSend,
                  icon: sending
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          conflict != null
                              ? Icons.fact_check_outlined
                              : signIn
                              ? Icons.login
                              : attention
                              ? Icons.refresh_rounded
                              : Icons.send_outlined,
                          size: 16,
                        ),
                  label: Text(
                    (conflict != null
                            ? 'sync_review'
                            : signIn
                            ? 'sign_in'
                            : attention
                            ? 'retry'
                            : 'queue_send')
                        .tr,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
