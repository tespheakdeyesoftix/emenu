import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;
import '../shared/seating_labels.dart';
import '../shared/mobile_pull_to_refresh.dart';
export '../features/shifts/shift_report_ticket.dart';
import '../features/shifts/shift_report_language.dart';
import '../features/shifts/shift_report_ticket.dart';
import '../features/shifts/summary_report_settings.dart';

import '../core/currency_format.dart';
import '../core/api_endpoint.dart';
import '../core/pos_api.dart';
import '../core/register_shift_reports.dart'
    show RegisterShiftReports, shiftCountKey;
import '../features/register/register_controller.dart';
import '../features/printing/receipt_printer.dart';
import '../features/shifts/thermal_report_paper.dart';
import '../features/shifts/shift_report_printing.dart';
import '../shared/app_theme.dart';
import '../shared/detail_dialog.dart';
import '../shared/dialog_action_bar.dart';
import '../shared/forms/app_selection_field.dart';
import '../shared/surface_card.dart';
import 'shared_widgets.dart';

class ShiftMetric extends StatelessWidget {
  const ShiftMetric(
    this.label,
    this.value, {
    this.icon,
    this.emphasized = false,
    this.embedded = false,
    this.compact = false,
    super.key,
  });

  final String label;
  final String value;
  final IconData? icon;
  final bool emphasized;
  final bool embedded;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = emphasized ? colors.onPrimary : colors.onSurface;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: compact ? 4 : 7,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (icon != null) Icon(icon, size: 17, color: foreground),
            Expanded(
              child: Text(
                label.tr,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: emphasized ? foreground : colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        Text(
          value,
          style:
              (embedded
                      ? theme.textTheme.headlineSmall
                      : theme.textTheme.titleLarge)
                  ?.copyWith(color: foreground),
        ),
      ],
    );
    final padding = compact
        ? const EdgeInsets.fromLTRB(12, 9, 12, 10)
        : const EdgeInsets.fromLTRB(16, 12, 16, 14);
    if (embedded) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: emphasized ? colors.primary : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: content,
      );
    }
    return SurfaceCard(
      color: emphasized ? colors.primary : null,
      padding: padding,
      child: content,
    );
  }
}

Widget shiftPanels(List<Widget> panels, {required double minWidth}) =>
    LayoutBuilder(
      builder: (context, constraints) {
        if (panels.isEmpty) return const SizedBox.shrink();
        const gap = 12.0;
        final columns = ((constraints.maxWidth + gap) ~/ (minWidth + gap))
            .clamp(1, panels.length);
        final width = ((constraints.maxWidth - (columns - 1) * gap) / columns)
            .floorToDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final panel in panels) SizedBox(width: width, child: panel),
          ],
        );
      },
    );

enum ShiftStatusTone { neutral, positive, warning, danger }

class ShiftStatusPill extends StatelessWidget {
  const ShiftStatusPill(
    this.label,
    this.icon, {
    this.tone = ShiftStatusTone.neutral,
    super.key,
  });

  final String label;
  final IconData icon;
  final ShiftStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (tone) {
      ShiftStatusTone.neutral => theme.colorScheme.onSurfaceVariant,
      ShiftStatusTone.positive => AppColors.success,
      ShiftStatusTone.warning => AppColors.warning,
      ShiftStatusTone.danger => theme.colorScheme.error,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(icon, size: 15, color: color),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

enum ShiftDayReviewAction { close, checkAgain, openQueue }

Future<bool> confirmWorkingDayClose(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('shift_confirm_close_day'.tr),
      content: Text('shift_confirm_close_day_help'.tr),
      scrollable: true,
      actions: dialogActions([
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text('cancel'.tr),
        ),
        RegisterButton(
          'close_working_day',
          onPressed: () => Navigator.pop(dialogContext, true),
        ),
      ]),
    ),
  );
  return confirmed == true;
}

class ShiftDayReview extends StatelessWidget {
  const ShiftDayReview(
    this.details,
    this.business, {
    required this.unsent,
    this.onReports,
    this.onOpenBill,
    this.allowClose = true,
    this.incomplete = false,
    this.availabilityHelp,
    this.register,
    super.key,
  });

  final Json details;
  final Json business;
  final bool unsent;
  final bool allowClose, incomplete;
  final VoidCallback? onReports;
  final void Function(BuildContext, Json)? onOpenBill;
  final String? register, availabilityHelp;

  bool get _blocked =>
      unsent ||
      incomplete ||
      availabilityHelp != null ||
      jsonRows(details['shifts']).any((row) => row['closed_at'] == null) ||
      jsonRows(details['open_bills']).isNotEmpty;

  Future<ShiftDayReviewAction?> show(
    BuildContext context, {
    required bool closeRequested,
  }) async {
    if (closeRequested && allowClose && !_blocked) {
      return await confirmWorkingDayClose(context)
          ? ShiftDayReviewAction.close
          : null;
    }
    return showResponsiveDialog<ShiftDayReviewAction>(
      context: context,
      builder: (_) => this,
    );
  }

  @override
  Widget build(BuildContext context) {
    final shifts = jsonRows(details['shifts']);
    final active = shifts.where((row) => row['closed_at'] == null);
    final closed = shifts.where((row) => row['closed_at'] != null);
    final bills = jsonRows(details['open_bills']);
    final blocked = _blocked;
    final totals = ShiftTotals(details, business);
    final timezone = business['timezone'] as String? ?? 'UTC';
    final date = details['business_date'] as String?;
    final fullScreen = usesFullScreenDetail(context);
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    _ShiftValue shiftRow(Json row, {required bool open}) => _ShiftValue(
      (row['profile_name'] ?? 'shift_register'.tr).toString(),
      (open ? 'open' : 'closed').tr,
      detail:
          "${shiftPerson(row, 'opened_by')} · ${shiftTimestamp(context, row['opened_at'], timezone, businessDate: date)}",
    );
    final metrics = [
      ShiftMetric(
        'shift_net_sales',
        totals.amount(totals.netSales),
        emphasized: true,
      ),
      ShiftMetric('shift_paid_bills', totals.paidBills.toString()),
      if (totals.refunds != null)
        ShiftMetric('shift_refunds', totals.amount(totals.refunds)),
    ];
    return ResponsiveFormDialog(
      title: Text('shift_day_report'.tr),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  shiftBusinessDate(context, date),
                  style: theme.textTheme.titleMedium,
                ),
                if (details['document_number'] case final String number)
                  Text(number, style: secondary),
              ],
            ),
            if (blocked || !allowClose)
              _DayCloseIssue(
                icon: Icons.info_outline,
                title: 'shift_day_blocked'.tr,
                guidance:
                    (blocked
                        ? 'shift_day_blocked_help'
                        : 'shift_day_close_permission')
                    .tr,
                highlighted: true,
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ShiftStatusPill(
                  'shift_day_ready'.tr,
                  Icons.check_circle_outline,
                  tone: ShiftStatusTone.positive,
                ),
              ),
            if (incomplete || availabilityHelp != null)
              _DayCloseIssue(
                icon: Icons.sync_problem_outlined,
                title:
                    (incomplete
                        ? 'shift_day_incomplete'
                        : 'shift_day_register_unavailable')
                    .tr,
                guidance: (availabilityHelp ?? 'shift_day_reload_details').tr,
              ),
            if (unsent)
              _DayCloseIssue(
                icon: Icons.outbox_outlined,
                title: 'shift_day_unsent_bills'.tr,
                guidance: 'shift_day_send_bills_help'.tr,
                details: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () =>
                        Navigator.pop(context, ShiftDayReviewAction.openQueue),
                    child: Text('shift_pending_bills'.tr),
                  ),
                ),
              ),
            if (bills.isNotEmpty)
              _DayCloseIssue(
                icon: Icons.receipt_long_outlined,
                title: "${'shift_day_open_bills'.tr} (${bills.length})",
                guidance: 'shift_resolve_open_bill'.tr,
                details: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final row in bills) ...[
                        const Divider(height: 12),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          title: Text(_shiftDayBillLabel(context, row)),
                          subtitle: Text([
                            (row['profile_name'] ?? register ?? 'shift_register'.tr)
                                .toString(),
                            if (row['customer_name'] case final String name
                                when name.trim().isNotEmpty)
                              name,
                          ].join(' · ')),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              Text(
                                row['total_minor'] is int &&
                                        row['currency'] is String
                                    ? shiftAmount(row, 'total_minor')
                                    : 'shift_unavailable'.tr,
                                style: theme.textTheme.titleSmall,
                              ),
                              if (onOpenBill != null && row['id'] is String)
                                const Icon(Icons.chevron_right),
                            ],
                          ),
                          onTap: onOpenBill == null || row['id'] is! String
                              ? null
                              : () => onOpenBill!(context, row),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (active.isNotEmpty)
              _DayCloseIssue(
                icon: Icons.point_of_sale_outlined,
                title: "${'shift_day_open_shifts'.tr} (${active.length})",
                guidance: 'shift_resolve_open_shift'.tr,
                details: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final row in active) ...[
                      const Divider(height: 12),
                      shiftRow(row, open: true),
                    ],
                  ],
                ),
              ),
            if (details['sales'] != null) ...[
              Text('shift_sales_breakdown'.tr, style: theme.textTheme.titleSmall),
              if (fullScreen)
                shiftPanels(metrics, minWidth: 150)
              else
                Row(
                  spacing: 12,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final metric in metrics) Expanded(child: metric),
                  ],
                ),
              _ShiftValue('shift_tips'.tr, totals.amount(totals.tips)),
              _ShiftValue(
                'currency_rounding'.tr,
                totals.amount(totals.currencyRounding),
              ),
              if (totals.estimated) Text('shift_estimated_currency'.tr),
              if (details['register_count'] case final int count)
                Text(
                  "${'shift_registers'.tr} ($count) · ${'shift_shifts'.tr} (${shifts.length})",
                  style: secondary,
                ),
            ],
            if (closed.isNotEmpty)
              SurfaceCard(
                padding: EdgeInsets.zero,
                child: ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: const Icon(Icons.history),
                  title: Text(
                    "${'shift_day_closed_shifts'.tr} (${closed.length})",
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  children: [
                    for (final row in closed) shiftRow(row, open: false),
                  ],
                ),
              ),
            for (final row in jsonRows(details['discrepancies']))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.balance),
                title: Text(
                  '${row['payment_type_name']} · ${shiftVariance(row)}',
                ),
                subtitle: Text(
                  (shifts
                              .where((item) => item['id'] == row['shift_id'])
                              .firstOrNull?['profile_name'] ??
                          row['shift_id'])
                      .toString(),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (!fullScreen)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('back'.tr),
          ),
        if (onReports != null && !incomplete && details['sales'] != null)
          OutlinedButton.icon(
            onPressed: onReports,
            icon: const Icon(Icons.receipt_long_outlined),
            label: Text('shift_reports'.tr),
          ),
        if (blocked)
          OutlinedButton.icon(
            onPressed: () =>
                Navigator.pop(context, ShiftDayReviewAction.checkAgain),
            icon: const Icon(Icons.refresh),
            label: Text('shift_day_check_again'.tr),
          ),
        if (allowClose)
          RegisterButton(
            'close_day',
            onPressed: blocked
                ? null
                : () async {
                    final confirmed = await confirmWorkingDayClose(context);
                    if (confirmed &&
                        context.mounted &&
                        ModalRoute.of(context)?.isCurrent == true) {
                      Navigator.pop(context, ShiftDayReviewAction.close);
                    }
                  },
          ),
      ],
    );
  }
}

String _shiftDayBillLabel(BuildContext context, Json row) {
  final label = row['table_label']?.toString().trim() ?? '';
  final table = label.isNotEmpty ? label : row['table_code'];
  if (table is String && table.trim().isNotEmpty) {
    return "${context.seatingText('table')} $table";
  }
  final id = row['id'];
  return id is String
      ? shiftReportReference(id, row['document_number'])
      : 'table_pending_bills'.tr;
}

class _DayCloseIssue extends StatelessWidget {
  const _DayCloseIssue({
    required this.icon,
    required this.title,
    required this.guidance,
    this.details,
    this.highlighted = false,
  });

  final IconData icon;
  final String title, guidance;
  final Widget? details;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      color: highlighted ? AppColors.warning.withValues(alpha: .08) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Icon(
                icon,
                size: 19,
                color: highlighted
                    ? AppColors.warning
                    : theme.colorScheme.onSurfaceVariant,
              ),
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
            ],
          ),
          Text(
            guidance,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          ?details,
        ],
      ),
    );
  }
}

class ShiftActivity extends StatelessWidget {
  const ShiftActivity(this.data, {required this.business, super.key});

  final Json data, business;

  @override
  Widget build(BuildContext context) {
    final totals = ShiftTotals(data, business);
    final local = data['local_only'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        shiftPanels([
          _ReportPanel(
            title: 'shift_sales_breakdown',
            icon: Icons.receipt_long_outlined,
            child: Column(
              children: [
                for (final (label, value) in totals.salesBreakdown)
                  if (value != null) ...[
                    if (label == 'shift_sales_tax')
                      for (final line in totals.taxLines.entries)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 12),
                          child: _ShiftValue(
                            line.key,
                            totals.amount(line.value),
                          ),
                        ),
                    _ShiftValue(
                      label.tr,
                      totals.amount(value),
                      strong: label == 'shift_sales_tax',
                      detail: label == 'shift_refunds' && totals.refundCount > 0
                          ? 'shift_refunded_bills'.trParams({
                              'count': '${totals.refundCount}',
                            })
                          : null,
                    ),
                  ],
                const Divider(height: 15),
                _ShiftValue(
                  'shift_net_sales'.tr,
                  totals.amount(totals.netSales),
                  strong: true,
                ),
                if (totals.estimated)
                  Text(
                    'shift_estimated_currency'.tr,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          _ReportPanel(
            title: 'shift_payments',
            icon: Icons.credit_card_outlined,
            child: _PaymentRows(data, includeUnused: !local),
          ),
        ], minWidth: 390),
      ],
    );
  }
}

class ShiftCashActivity extends StatelessWidget {
  const ShiftCashActivity(
    this.data, {
    required this.currency,
    required this.timezone,
    required this.manager,
    this.actions = const [],
    this.loading = false,
    super.key,
  });

  final Json data;
  final String currency, timezone;
  final bool manager, loading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => shiftPanels([
    _ReportPanel(
      title: 'shift_cash_drawer',
      icon: Icons.account_balance_wallet_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (actions.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 6, children: actions),
          if (loading)
            const LinearProgressIndicator(minHeight: 2)
          else if (data['cash'] == null)
            Text('shift_cash_unavailable'.tr)
          else
            _DrawerRows(data, currency: currency, manager: manager),
        ],
      ),
    ),
    if (data['cash'] != null)
      _ReportPanel(
        title: 'shift_recent_activity',
        icon: Icons.swap_vert_rounded,
        child: _CashMovementRows(data, timezone),
      ),
  ], minWidth: 390);
}

class _ReportPanel extends StatelessWidget {
  const _ReportPanel({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => SurfaceCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          spacing: 9,
          children: [
            Icon(icon, size: 20),
            Expanded(
              child: Text(
                title.tr,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
        child,
      ],
    ),
  );
}

class _ShiftValue extends StatelessWidget {
  const _ShiftValue(
    this.label,
    this.value, {
    this.detail,
    this.strong = false,
    this.color,
  });

  final String label, value;
  final String? detail;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = strong
        ? theme.textTheme.titleSmall
        : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(label, style: style),
                if (detail != null)
                  Text(
                    detail!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          Flexible(
            flex: 2,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: style?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentRows extends StatelessWidget {
  const _PaymentRows(this.data, {this.includeUnused = true});

  final Json data;
  final bool includeUnused;

  @override
  Widget build(BuildContext context) {
    final payments = {
      if (includeUnused)
        for (final row in jsonRows(data['tenders'])) shiftCountKey(row): row,
      for (final row in jsonRows(data['payments'])) shiftCountKey(row): row,
    }.values;
    final currencies = payments.map((row) => row['currency'] as String).toSet();
    if (payments.isEmpty) return Text('shift_no_payments'.tr);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, currency) in currencies.indexed) ...[
          if (index > 0) const Divider(height: 18),
          _ShiftValue(
            currency,
            (payments
                    .where((row) => row['currency'] == currency)
                    .fold<int>(
                      0,
                      (sum, row) => sum + (row['amount_minor'] as int? ?? 0),
                    ))
                .toMinorCurrency(currency),
            strong: true,
          ),
          for (final row in payments.where(
            (row) => row['currency'] == currency,
          ))
            _ShiftValue(
              (row['payment_type_name'] ?? row['payment_type_id']).toString(),
              shiftAmount(row, 'amount_minor'),
              detail: (row['reversals_minor'] as int? ?? 0) == 0
                  ? null
                  : "${'shift_refunds'.tr} ${shiftAmount(row, 'reversals_minor')}",
            ),
        ],
      ],
    );
  }
}

class _DrawerRows extends StatelessWidget {
  const _DrawerRows(this.data, {required this.currency, required this.manager});

  final Json data;
  final String currency;
  final bool manager;

  @override
  Widget build(BuildContext context) {
    final cash = jsonRows(data['cash']);
    final drawer = jsonRows(data['drawer_counts'])
        .where((row) => row['payment_kind'] == 'cash');
    final currencies = {
      for (final row in cash) row['currency'] as String,
      if (manager)
        for (final row in drawer) row['currency'] as String,
    };
    if (currencies.isEmpty) currencies.add(currency);
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, currency) in currencies.indexed) ...[
          if (index > 0) const Divider(height: 18),
          Text(currency, style: Theme.of(context).textTheme.titleSmall),
          for (final (label, kind) in [
            if (manager) ('shift_opening_total', 'opening'),
            ('cash_in', 'cash_in'),
            ('cash_out', 'cash_out'),
          ])
            _ShiftValue(
              label.tr,
              (cash
                      .where(
                        (row) =>
                            row['currency'] == currency && row['kind'] == kind,
                      )
                      .fold<int>(
                        0,
                        (sum, row) => sum + (row['amount_minor'] as int),
                      ))
                  .toMinorCurrency(currency),
              color: switch (kind) {
                'cash_in' => AppColors.success,
                'cash_out' => colors.error,
                _ => null,
              },
              strong: kind != 'opening',
            ),
          if (manager)
            for (final row in drawer.where(
              (row) => row['currency'] == currency,
            ))
              if (row['expected_minor'] != null)
                _ShiftValue(
                  'shift_expected_drawer'.tr,
                  shiftAmount(row, 'expected_minor'),
                  detail: row['payment_type_name']?.toString(),
                  strong: true,
                ),
        ],
      ],
    );
  }
}

class _CashMovementRows extends StatelessWidget {
  const _CashMovementRows(this.data, this.timezone);

  final Json data;
  final String timezone;

  @override
  Widget build(BuildContext context) {
    final movements = jsonRows(data['movements']);
    if (movements.isEmpty) return Text('shift_no_cash_activity'.tr);
    final names = {
      for (final row in jsonRows(data['tenders']))
        shiftCountKey(row): row['payment_type_name'],
    };
    return Column(
      children: [
        for (final (index, row) in movements.indexed) ...[
          if (index > 0) const Divider(height: 12),
          _ShiftValue(
            (row['kind'] as String).tr,
            shiftAmount(row, 'amount_minor'),
            color: row['kind'] == 'cash_in'
                ? AppColors.success
                : Theme.of(context).colorScheme.error,
            detail: [
              shiftTimestamp(
                context,
                row['created_at'],
                timezone,
                businessDate: data['business_date'] as String?,
              ),
              shiftPerson(row, 'created_by'),
              if (names[shiftCountKey(row)] case final String name) name,
              if (row['reason_code'] != null && row['reason_code'] != 'other')
                'shift_reason_${row['reason_code']}'.tr,
              if (row['reason'] != null && row['reason'] != row['reason_code'])
                row['reason'].toString(),
            ].join(' · '),
          ),
        ],
      ],
    );
  }
}

class ShiftHistoryView extends StatefulWidget {
  const ShiftHistoryView(this.controller, {super.key});

  final RegisterController controller;

  @override
  State<ShiftHistoryView> createState() => _ShiftHistoryViewState();
}

class _ShiftHistoryViewState extends State<ShiftHistoryView> {
  final rows = <Object?, Json>{};
  final registers = <Object?, Json>{};
  final operators = <Object?, Json>{};
  bool branch = false, days = false, loading = false, more = false;
  String? error, date, register, operator;
  int page = 0, request = 0;

  RegisterController get controller => widget.controller;
  bool get manager =>
      const {'owner', 'manager'}.contains(controller.operator.value?.role);
  Json get _business => jsonObject(controller.context['business']);

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    final ticket = ++request;
    setState(() {
      loading = true;
      error = null;
      if (reset) {
        rows.clear();
        page = 0;
        more = false;
      }
    });
    final next = page + 1;
    try {
      final reply = await controller.readShiftManagement({
        'kind': days ? 'day_history' : 'history',
        'page': next,
        if (!days && branch) 'scope': 'branch',
        if (date != null) 'business_date': date,
        if (!days && register != null) 'profile_id': register,
        if (!days && operator != null) 'opened_by': operator,
      });
      if (!mounted || ticket != request) return;
      setState(() {
        for (final row in jsonRows(
          reply[days ? 'working_days' : 'cashier_shifts'],
        )) {
          if (row['closed_at'] == null) continue;
          rows[row['id']] = row;
          if (days) continue;
          registers[row['profile_id']] = {
            'id': row['profile_id'],
            'name': row['profile_name'],
          };
          operators[row['opened_by']] = {
            'id': row['opened_by'],
            'name': shiftPerson(row, 'opened_by'),
          };
        }
        for (final row in jsonRows(reply['registers'])) {
          registers[row['id']] = row;
        }
        for (final row in jsonRows(reply['operators'])) {
          operators[row['id']] = row;
        }
        page = next;
        more = reply['has_more'] == true;
      });
    } catch (failure) {
      if (mounted && ticket == request) {
        setState(() {
          error = failure is PosApiError
              ? failure.code
              : 'SHIFT_DETAILS_UNAVAILABLE';
        });
      }
    } finally {
      if (mounted && ticket == request) setState(() => loading = false);
    }
  }

  Future<void> _date() async {
    final zone = tz.getLocation(_business['timezone'] as String);
    final today = tz.TZDateTime.now(zone);
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
      initialDate: DateTime.tryParse(date ?? '') ?? today,
    );
    if (selected == null || !mounted) return;
    setState(() => date = selected.toIso8601String().substring(0, 10));
    await _load(reset: true);
  }

  Future<void> _report(Json row) async {
    final reopened = await showResponsiveDialog<bool>(
      context: context,
      builder: (_) => ShiftReportDialog(
        controller,
        row['id'] as String,
        branch: branch && !days,
        day: days,
      ),
    );
    if (reopened == true && mounted) await _load(reset: true);
  }

  Widget _filter(
    String label,
    String? current,
    Iterable<Json> entries,
    ValueChanged<String?> change,
  ) => SizedBox(
    width: 200,
    child: AppSelectionField<String>(
      initialValue: current ?? '',
      decoration: InputDecoration(labelText: label.tr),
      items: [
        DropdownMenuItem(value: '', child: Text('shift_all'.tr)),
        for (final entry in entries)
          if (entry['id'] is String)
            DropdownMenuItem(
              value: entry['id'] as String,
              child: Text(
                (entry['name'] ?? entry['id']).toString(),
                overflow: TextOverflow.ellipsis,
              ),
            ),
      ],
      onChanged: (value) {
        change(value == '' ? null : value);
        _load(reset: true);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sorted = rows.values.toList()
      ..sort(
        (a, b) =>
            (b['opened_at'] as String).compareTo(a['opened_at'] as String),
      );
    return MobilePullToRefresh(
      onRefresh: () async {
        if (!loading) await _load(reset: true);
      },
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
            sliver: SliverToBoxAdapter(
              child: SurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    if (manager)
                      SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: false,
                            label: Text('shift_history'.tr),
                          ),
                          ButtonSegment(
                            value: true,
                            label: Text('report_day_end'.tr),
                          ),
                        ],
                        selected: {days},
                        onSelectionChanged: (value) {
                          days = value.single;
                          _load(reset: true);
                        },
                      )
                    else
                      Text(
                        'shift_history'.tr,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _date,
                          icon: const Icon(Icons.date_range_outlined),
                          label: Text(
                            date == null
                                ? 'shift_business_date'.tr
                                : shiftBusinessDate(context, date),
                          ),
                        ),
                        if (date != null)
                          IconButton(
                            onPressed: () {
                              date = null;
                              _load(reset: true);
                            },
                            tooltip: 'shift_clear_date'.tr,
                            icon: const Icon(Icons.clear),
                          ),
                        if (manager && !days)
                          FilterChip(
                            label: Text('shift_branch'.tr),
                            selected: branch,
                            onSelected: (value) {
                              branch = value;
                              register = null;
                              operator = null;
                              registers.clear();
                              operators.clear();
                              _load(reset: true);
                            },
                          ),
                        if (branch && !days)
                          _filter(
                            'shift_register',
                            register,
                            registers.values,
                            (value) => register = value,
                          ),
                        if (branch && !days)
                          _filter(
                            'shift_opened_by',
                            operator,
                            operators.values,
                            (value) => operator = value,
                          ),
                        IconButton.outlined(
                          onPressed: loading ? null : () => _load(reset: true),
                          tooltip: 'refresh'.tr,
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                    if (loading) const LinearProgressIndicator(minHeight: 2),
                  ],
                ),
              ),
            ),
          ),
          if (error != null) SliverToBoxAdapter(child: RegisterNotice(error)),
          if (!loading && error == null && sorted.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Center(
                  child: Text(
                    (days ? 'report_no_days' : 'shift_no_history').tr,
                  ),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.builder(
              itemCount: sorted.length,
              itemBuilder: (context, index) => _historyRow(sorted[index]),
            ),
          ),
          if (more || error != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: OutlinedButton(
                    onPressed: loading ? null : () => _load(),
                    child: Text(
                      (error != null ? 'retry' : 'shift_load_more').tr,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _historyRow(Json row) {
    final timezone = _business['timezone'] as String? ?? 'UTC';
    final date = row['business_date'] as String?;
    final variance = row['variance_rows'] as int?;
    final hasCounts = (row['count_rows'] as int? ?? 0) > 0 && variance != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SurfaceCard(
        padding: EdgeInsets.zero,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          leading: const Icon(Icons.receipt_long_outlined),
          title: Text(
            days
                ? shiftBusinessDate(context, date)
                : "${row['profile_name'] ?? 'shift_register'.tr} · ${shiftBusinessDate(context, date)}",
            style: Theme.of(context).textTheme.titleSmall,
          ),
          subtitle: Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (row['document_number'] case final String number) Text(number),
              Text(shiftPerson(row, 'opened_by')),
              Text(
                "${shiftTimestamp(context, row['opened_at'], timezone, businessDate: date)} – "
                "${shiftTimestamp(context, row['closed_at'], timezone, businessDate: date)}",
              ),
              if (hasCounts)
                ShiftStatusPill(
                  variance == 0
                      ? 'shift_balanced'.tr
                      : 'shift_count_variances'.trParams({
                          'count': '$variance',
                        }),
                  variance == 0 ? Icons.check_circle_outline : Icons.balance,
                  tone: variance == 0
                      ? ShiftStatusTone.positive
                      : ShiftStatusTone.warning,
                ),
            ],
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _report(row),
        ),
      ),
    );
  }
}

class ShiftReportDialog extends StatefulWidget {
  const ShiftReportDialog(
    this.controller,
    this.id, {
    this.branch = false,
    this.initialReport,
    this.day = false,
    this.printingService,
    super.key,
  });

  final RegisterController controller;
  final String id;
  final bool branch, day;
  final Json? initialReport;
  final ShiftReportPrinting? printingService;

  @override
  State<ShiftReportDialog> createState() => _ShiftReportDialogState();
}

class _ShiftReportDialogState extends State<ShiftReportDialog>
    with SingleTickerProviderStateMixin {
  SummaryReportSettings settings = const SummaryReportSettings();
  late final savedSettings = widget.controller.database.reportSettings(widget.controller.installation.value?.profileId ?? '');
  final generatedAt = DateTime.now().toUtc();
  ShiftReportType type = ShiftReportType.sales;
  ShiftReportLanguage previewLanguage = ShiftReportLanguage.pos;
  late final report = _loadReport(products: false);
  late final productReport = _loadReport(products: true);
  bool printing = false;
  String? status;
  late final TabController tabs;
  ShiftReportPrinting get printService =>
      widget.printingService ?? ShiftReportPrinting.instance;

  @override
  void initState() {
    super.initState();
    tabs = TabController(length: ShiftReportType.values.length, vsync: this)
      ..addListener(_tabChanged);
  }

  void _tabChanged() {
    final selected = ShiftReportType.values[tabs.index];
    if (selected == type) return;
    setState(() {
      type = selected;
      status = null;
    });
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  Future<Json> _loadReport({required bool products}) async {
    final preferences = await savedSettings;
    settings = widget.day ? preferences.day : preferences.shift;
    final cached = widget.initialReport;
    try {
      if (cached != null && cached['local_only'] == true && !widget.day) {
        final controller = widget.controller;
        final local = await RegisterShiftReports(controller.database)
            .readLocalSummary(
              controller.installation.value!.profileId,
              cached,
              controller.paymentTypes,
              includeBills: !products,
              includeProducts: products,
            );
        return {...cached, ...local};
      }
      final data = await widget.controller.readShiftManagement({
        'kind': widget.day ? 'day' : 'summary',
        'id': widget.id,
        'historical': true,
        if (products) 'include_products': true else 'include_bills': true,
        if (widget.branch) 'scope': 'branch',
      });
      return {
        ...data,
        if (cached?['pending_sync'] == true) 'pending_sync': true,
        if (widget.day && cached != null)
          'open_bills': {
            for (final row in jsonRows(data['open_bills'])) row['id']: row,
            for (final bill in widget.controller.heldBills)
              if (bill.workingDayId == widget.id) bill.id: {'id': bill.id},
          }.values.toList(),
      };
    } on Exception {
      if (cached == null) rethrow;
      return {...cached, 'stale': true};
    }
  }

  Future<void> _print(ShiftReportType item, Json data) async {
    if (printing) return;
    setState(() {
      printing = true;
      status = null;
    });
    try {
      var printLanguage = settings.printLanguage;
      final method = await showDialog<_ReportPrintMethod>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text('report_print_method'.tr),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
              child: ShiftReportLanguageField(
                initialValue: printLanguage,
                onChanged: (language) => printLanguage = language,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.print_outlined),
              title: Text('report_print_system'.tr),
              subtitle: Text('report_print_system_hint'.tr),
              onTap: () => Navigator.pop(ctx, _ReportPrintMethod.system),
            ),
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text('report_print_thermal'.tr),
              subtitle: Text('report_print_thermal_hint'.tr),
              onTap: () => Navigator.pop(ctx, _ReportPrintMethod.thermal),
            ),
          ],
        ),
      );
      if (method == null || !mounted) return;
      final language = printLanguage.resolved;
      final material = await language.loadMaterialLocalizations();
      if (!mounted) return;
      final pages = _pagesFor(
        item,
        data,
        material: material,
        translate: language.translate,
      );
      final title = '${language.translate(item.label)} · ${widget.id}';
      final bool sent;
      if (method == _ReportPrintMethod.system) {
        sent = await printService.printSystem(pages, title);
      } else {
        final devices = await printService.thermalPrinters(
          widget.controller.installation.value,
          jsonRows(widget.controller.context['printers']),
        );
        if (devices.isEmpty) {
          throw const FormatException('printer_not_assigned');
        }
        if (!mounted) return;
        final preferred = devices.where((p) => p.identity == settings.printerId).firstOrNull;
        final device = preferred ?? await showDialog<ReceiptPrinterSettings>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text('report_print_thermal'.tr),
            children: [
              for (final device in devices)
                ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(device.displayName),
                  onTap: () => Navigator.pop(ctx, device),
                ),
            ],
          ),
        );
        if (device == null || !mounted) return;
        sent = await printService.printThermal(pages, title, device);
      }
      if (sent && mounted) setState(() => status = 'PRINT_SENT');
    } on FormatException catch (error) {
      if (mounted) setState(() => status = error.message);
    } catch (_) {
      if (mounted) setState(() => status = 'PRINT_FAILED');
    } finally {
      if (mounted) setState(() => printing = false);
    }
  }

  Future<Json> _reportFor(ShiftReportType item) =>
      item == ShiftReportType.products ? productReport : report;

  List<ThermalReportPage> _pagesFor(
    ShiftReportType item,
    Json data, {
    required MaterialLocalizations material,
    required String Function(String) translate,
  }) => ThermalReportPage.paginate(
    shiftReportLines(
      material,
      data,
      jsonObject(widget.controller.context['business']),
      item,
      day: widget.day,
      settings: settings,
      use24: MediaQuery.alwaysUse24HourFormatOf(context),
      generatedAt: generatedAt,
      register: widget.controller.context['profile']?['name']?.toString(),
      branch: widget.controller.context['profile']?['branch_name']?.toString(),
      manager: const {
        'owner',
        'manager',
      }.contains(widget.controller.operator.value?.role),
      dateFormat: formatShiftReportDate,
      translate: translate,
    ),
  );

  Widget _preview(
    ShiftReportType item,
    ShiftReportLanguage language,
  ) => FutureBuilder<Json>(
    future: _reportFor(item),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const RegisterNotice('SHIFT_DETAILS_UNAVAILABLE');
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final pages = _pagesFor(
        item,
        snapshot.data!,
        material: MaterialLocalizations.of(context),
        translate: language.translate,
      );
      return SingleChildScrollView(
        key: PageStorageKey('shift-report-scroll-${item.name}'),
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
        child: Container(
          key: ValueKey('shift-report-preview-${item.name}'),
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [for (final page in pages) page.preview()],
          ),
        ),
      );
    },
  );

  Widget _languageMenu() => PopupMenuButton<ShiftReportLanguage>(
    tooltip: 'language'.tr,
    icon: const Icon(Icons.language),
    initialValue: previewLanguage,
    enabled: !printing,
    onSelected: (language) => setState(() => previewLanguage = language),
    itemBuilder: (_) => [
      for (final language in ShiftReportLanguage.values)
        CheckedPopupMenuItem(
          value: language,
          checked: language == previewLanguage,
          child: Text('report_language_${language.name}'.tr),
        ),
    ],
  );

  Future<void> _reopen() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const ReasonDialog('reopen_shift'),
    );
    if (reason == null || !mounted) return;
    final saved = await widget.controller.operation(
      ApiEndpoint.reopenCashierShiftFor(widget.id),
      {'reason': reason},
    );
    if (saved && mounted) Navigator.pop(context, true);
    if (!saved && mounted) {
      setState(() => status = widget.controller.message.value);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: _reportFor(type),
    builder: (context, snapshot) {
      final data = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      final language = previewLanguage.resolved;
      final title = language.translate(
        widget.day ? 'report_day_end' : 'shift_report',
      );
      return ResponsiveFormDialog(
        title: Row(
          children: [
            Expanded(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            _languageMenu(),
          ],
        ),
        content: SizedBox(
          width: 500,
          height: usesFullScreenDetail(context)
              ? double.infinity
              : (MediaQuery.sizeOf(context).height - 220).clamp(160.0, 760.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              AbsorbPointer(
                absorbing: printing,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                    final scrollable = box.maxWidth < 460 * scale;
                    return TabBar(
                      controller: tabs,
                      isScrollable: scrollable,
                      tabAlignment: scrollable
                          ? TabAlignment.start
                          : TabAlignment.fill,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                      tabs: [
                        for (final item in ShiftReportType.values)
                          Tab(text: language.translate(item.tabLabel)),
                      ],
                    );
                  },
                ),
              ),
              Expanded(
                child: Localizations.override(
                  context: context,
                  locale: language.locale,
                  delegates: const [GlobalMaterialLocalizations.delegate],
                  child: TabBarView(
                    controller: tabs,
                    physics: printing
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    children: [
                      for (final item in ShiftReportType.values)
                        _preview(item, language),
                    ],
                  ),
                ),
              ),
              if (status != null) RegisterNotice(status),
            ],
          ),
        ),
        actions: [
          if (!usesFullScreenDetail(context))
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('back'.tr),
            ),
          if (data?['can_reopen'] == true)
            OutlinedButton(
              onPressed: printing || widget.controller.commandPending.value
                  ? null
                  : _reopen,
              child: Text('reopen_shift'.tr),
            ),
          if (data != null && type.hasPrintData(data))
            RegisterButton(
              'shift_print',
              icon: Icons.print_outlined,
              onPressed: printing ? null : () => _print(type, data),
            ),
        ],
      );
    },
  );
}

enum _ReportPrintMethod { system, thermal }
