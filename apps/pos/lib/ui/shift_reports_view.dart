import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/currency_format.dart';
import '../core/api_endpoint.dart';
import '../core/pos_api.dart';
import '../core/pricing.dart';
import '../core/register_shift_reports.dart'
    show RegisterShiftReports, shiftCountKey;
import '../features/register/register_controller.dart';
import '../features/sales/sale/sale_history_entry.dart'
    show displaySaleReference, saleHistoryReference;
import '../features/shifts/thermal_report_paper.dart';
import '../features/shifts/sale_products_summary.dart';
import '../shared/app_theme.dart';
import '../shared/detail_dialog.dart';
import '../shared/forms/app_selection_field.dart';
import '../shared/surface_card.dart';
import 'shared_widgets.dart';

String shiftTimestamp(
  BuildContext context,
  Object? value,
  String timezone, {
  String? businessDate,
}) {
  final parsed = DateTime.tryParse(value?.toString() ?? '');
  if (parsed == null) return 'shift_unavailable'.tr;
  final date = tz.TZDateTime.from(parsed, tz.getLocation(timezone));
  final material = MaterialLocalizations.of(context);
  final time = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(date),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  final localDate = date.toIso8601String().substring(0, 10);
  return localDate == businessDate
      ? time
      : '${material.formatMediumDate(date)} · $time';
}

String shiftPerson(Json data, String key) =>
    (data['${key}_name'] ?? data[key] ?? 'shift_unavailable'.tr).toString();

String shiftAmount(Json row, String field) =>
    ((row[field] as int?) ?? 0).toMinorCurrency(row['currency'] as String);

String shiftBusinessDate(BuildContext context, Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  return date == null
      ? 'shift_unavailable'.tr
      : MaterialLocalizations.of(context).formatMediumDate(date);
}

String shiftVariance(Json row) {
  final value = row['variance_minor'] as int;
  if (value == 0) return 'shift_balanced'.tr;
  final label = value < 0 ? 'shift_short' : 'shift_over';
  return '${label.tr} ${(value.abs()).toMinorCurrency(row['currency'] as String)}';
}

class ShiftTotals {
  ShiftTotals(Json report, Json business)
    : currency = (report['base_currency'] ?? business['currency']) as String,
      _fallbackRate = business['secondary_exchange_rate'].toString() {
    final saleRows = jsonRows(report['sales']);
    paidBills = saleRows.fold(
      0,
      (total, row) => total + (row['paid_bills'] as int),
    );
    netSales = _sum(saleRows, 'amount_minor');
    tips = _sum(saleRows, 'tip_minor');
    currencyRounding = _sum(saleRows.map((row) => <String, dynamic>{
      ...row, 'currency_rounding_minor': row['currency_rounding_minor'] ?? 0,
    }).toList(), 'currency_rounding_minor');
    _breakdown = {
      for (final key in [
        'billed_minor',
        'refunds_minor',
        'discount_minor',
        'tax_minor',
      ])
        key: saleRows.any((row) => row[key] is! int)
            ? null
            : _sum(saleRows, key),
    };
    refundCount = saleRows.fold(
      0,
      (total, row) => total + (row['refund_count'] as int? ?? 0),
    );
    taxLines = _taxLines(jsonRows(report['tax_rows']));
  }

  final String currency;
  final String _fallbackRate;
  late final int paidBills;
  late final int refundCount;
  late final int? netSales;
  late final int? tips;
  late final int? currencyRounding;
  late final Map<String, int?> _breakdown;
  late final Map<String, int> taxLines;
  bool estimated = false;

  int? get refunds => _breakdown['refunds_minor'];
  int? get averageBill => paidBills == 0 || _breakdown['billed_minor'] == null
      ? null
      : (_breakdown['billed_minor']! / paidBills).round();

  List<(String, int?)> get salesBreakdown => [
    ('shift_sales_before_refunds', _breakdown['billed_minor']),
    ('shift_refunds', refunds),
    ('shift_sales_discounts', _breakdown['discount_minor']),
    ('shift_sales_tax', _breakdown['tax_minor']),
    ('shift_tips', tips),
    ('currency_rounding', currencyRounding),
  ];

  Map<String, int> _taxLines(List<Json> snapshots) {
    final byCurrency = <(String, String?), Map<String, int>>{};
    for (final row in snapshots) {
      final key = (row['currency'] as String, row['exchange_rate']?.toString());
      final amounts = byCurrency.putIfAbsent(key, () => {});
      for (final line in saleTaxLines(
        row,
        taxLabel: 'receipt_tax'.tr,
        unitemizedLabel: 'shift_unitemized_tax'.tr,
        labelWithRate: (name, percent) => '$name ($percent%)',
      )) {
        final label = line['label'] as String;
        amounts[label] = (amounts[label] ?? 0) + (line['amount_minor'] as int);
      }
    }
    final totals = <String, int>{};
    for (final group in byCurrency.entries) {
      final (source, rate) = group.key;
      var native = 0, converted = 0;
      // Convert running subtotals so rounded components add up to the net tax.
      for (final line in group.value.entries) {
        native += line.value;
        final next = _convert(native, source, rate);
        if (next == null) return {};
        totals[line.key] = (totals[line.key] ?? 0) + next - converted;
        converted = next;
      }
    }
    return totals;
  }

  int? _sum(Iterable<Json> rows, String amountField) {
    var total = 0;
    for (final row in rows) {
      final amount = _convert(row[amountField] as int? ?? 0,
          row['currency'] as String, row['exchange_rate']?.toString());
      if (amount == null) return null;
      total += amount;
    }
    return total;
  }

  int? _convert(int amount, String source, String? rate) {
    if (amount == 0 || source == currency) return amount;
    if (rate == null) estimated = true;
    try {
      return rate == null
          ? secondaryToPrimary(amount, currency, _fallbackRate)
          : primaryToSecondary(amount, source, rate);
    } on FormatException {
      return null;
    }
  }

  String amount(int? value) =>
      value == null ? 'shift_unavailable'.tr : value.toMinorCurrency(currency);
}

class ShiftMetric extends StatelessWidget {
  const ShiftMetric(
    this.label,
    this.value, {
    this.icon,
    this.emphasized = false,
    this.embedded = false,
    super.key,
  });

  final String label;
  final String value;
  final IconData? icon;
  final bool emphasized;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = emphasized ? colors.onPrimary : colors.onSurface;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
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
    const padding = EdgeInsets.fromLTRB(16, 12, 16, 14);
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

class ShiftDayReview extends StatelessWidget {
  const ShiftDayReview(
    this.details,
    this.business, {
    required this.connected,
    required this.unsent,
    this.onReports,
    this.allowClose = true,
    this.incomplete = false,
    this.register,
    super.key,
  });

  final Json details;
  final Json business;
  final bool connected;
  final bool unsent;
  final bool allowClose, incomplete;
  final VoidCallback? onReports;
  final String? register;

  @override
  Widget build(BuildContext context) {
    final shifts = jsonRows(details['shifts']);
    final active = shifts.where((row) => row['closed_at'] == null);
    final bills = jsonRows(details['open_bills']);
    final blocked = active.isNotEmpty || bills.isNotEmpty || unsent;
    final totals = ShiftTotals(details, business);
    final timezone = business['timezone'] as String? ?? 'UTC';
    final date = details['business_date'] as String?;
    final fullScreen = usesFullScreenDetail(context);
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
          spacing: 8,
          children: [
            Text(
              shiftBusinessDate(context, date),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (details['sales'] != null) ...[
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
              _ShiftValue('currency_rounding'.tr, totals.amount(totals.currencyRounding)),
              if (totals.estimated) Text('shift_estimated_currency'.tr),
              Text(
                '${details['register_count']} ${'shift_registers'.tr} · ${shifts.length} ${'shift_shifts'.tr}',
              ),
            ],
            const Divider(),
            ShiftStatusPill(
              (incomplete
                      ? 'shift_day_incomplete'
                      : blocked
                      ? 'shift_day_blocked'
                      : 'shift_day_ready')
                  .tr,
              incomplete || blocked
                  ? Icons.info_outline
                  : Icons.check_circle_outline,
              tone: incomplete || blocked
                  ? ShiftStatusTone.warning
                  : ShiftStatusTone.positive,
            ),
            if (shifts.isNotEmpty)
              Text(
                'cashier_shift'.tr,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            for (final row in shifts)
              _ShiftValue(
                (row['profile_name'] ?? 'shift_register'.tr).toString(),
                (row['closed_at'] == null ? 'open' : 'closed').tr,
                detail:
                    "${shiftPerson(row, 'opened_by')} · ${shiftTimestamp(context, row['opened_at'], timezone, businessDate: date)}",
              ),
            if (bills.isNotEmpty)
              Text(
                'shift_resolve_open_bill'.tr,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            for (final row in bills)
              _ShiftValue(
                "${row['profile_name'] ?? 'shift_register'.tr} · ${row['table_label'] ?? row['table_code'] ?? row['id']}",
                row['total_minor'] is int && row['currency'] is String
                    ? shiftAmount(row, 'total_minor')
                    : 'shift_unavailable'.tr,
                detail: row['customer_name'] as String?,
              ),
            if (unsent)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.sync_problem),
                title: Text(register ?? 'shift_register'.tr),
                subtitle: Text('UNSYNCED_DAY_SALES'.tr),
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
        if (allowClose)
          RegisterButton(
            'close_day',
            onPressed: blocked || !connected
                ? null
                : () => Navigator.pop(context, true),
          ),
      ],
    );
  }
}

List<String> shiftSummaryNotes(Json report) => [
  if (report['local_only'] == true)
    'shift_local_summary'
  else if (report['pending_sync'] == true)
    'shift_pending_summary',
  if (report['stale'] == true) 'shift_report_stale',
];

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
                          child: _ShiftValue(line.key, totals.amount(line.value)),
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
    return CustomScrollView(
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
                child: Text((days ? 'report_no_days' : 'shift_no_history').tr),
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
                  child: Text((error != null ? 'retry' : 'shift_load_more').tr),
                ),
              ),
            ),
          ),
      ],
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
    super.key,
  });

  final RegisterController controller;
  final String id;
  final bool branch, day;
  final Json? initialReport;

  @override
  State<ShiftReportDialog> createState() => _ShiftReportDialogState();
}

class _ShiftReportDialogState extends State<ShiftReportDialog> {
  final generatedAt = DateTime.now().toUtc();
  _ReportType type = _ReportType.sales;
  late final report = _loadReport(products: false);
  late final productReport = _loadReport(products: true);
  bool printing = false;
  String? status;

  Future<Json> _loadReport({required bool products}) async {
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

  Future<void> _print(List<ThermalReportPage> pages) async {
    if (printing) return;
    setState(() {
      printing = true;
      status = null;
    });
    try {
      final sent = await ThermalReportPage.printPages(
        pages,
        "${type.label.tr} · ${widget.id}",
      );
      if (sent && mounted) setState(() => status = 'PRINT_SENT');
    } catch (_) {
      if (mounted) setState(() => status = 'PRINT_FAILED');
    } finally {
      if (mounted) setState(() => printing = false);
    }
  }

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
    future: type == _ReportType.products ? productReport : report,
    builder: (context, snapshot) {
      final data = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      final business = jsonObject(widget.controller.context['business']);
      final title = (widget.day ? 'report_day_end' : 'shift_report').tr;
      final pages = data == null
          ? <ThermalReportPage>[]
          : ThermalReportPage.paginate(
              _ticketLines(
                context,
                data,
                business,
                type,
                day: widget.day,
                generatedAt: generatedAt,
                register: widget.controller.context['profile']?['name']
                    ?.toString(),
                branch: widget.controller.context['profile']?['branch_name']
                    ?.toString(),
                manager: const {
                  'owner',
                  'manager',
                }.contains(widget.controller.operator.value?.role),
              ),
              identifier: data['document_number'] as String? ?? '#${widget.id}',
            );
      return ResponsiveFormDialog(
        scrollable: true,
        title: Text(title),
        content: SizedBox(
          width: 430,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              AppSelectionField<_ReportType>(
                initialValue: type,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'report_type'.tr),
                items: [
                  for (final item in _ReportType.values)
                    DropdownMenuItem(
                      value: item,
                      child: Text(item.label.tr, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: printing
                    ? null
                    : (item) {
                        if (item == null) return;
                        setState(() {
                          type = item;
                          status = null;
                        });
                      },
              ),
              if (data == null && snapshot.hasError)
                const RegisterNotice('SHIFT_DETAILS_UNAVAILABLE')
              else if (data == null)
                const LinearProgressIndicator()
              else
                Container(
                  padding: const EdgeInsets.all(10),
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  child: Column(
                    spacing: 6,
                    children: [for (final page in pages) page.preview()],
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
          if (data != null &&
              (type != _ReportType.products || data['product_rows'] is List))
            RegisterButton(
              'shift_print',
              icon: Icons.print_outlined,
              onPressed: printing ? null : () => _print(pages),
            ),
        ],
      );
    },
  );
}

enum _ReportType {
  sales('report_sales_summary'),
  products('report_sale_products'),
  drawer('report_drawer_reconciliation');

  const _ReportType(this.label);
  final String label;
}

List<TicketLine> _billListLines(Object? data, String Function(Object?) stamp) {
  final rows = jsonRows(data)
    ..sort((a, b) {
      final time = DateTime.parse(a['at'] as String)
          .compareTo(DateTime.parse(b['at'] as String));
      return time != 0
          ? time
          : (a['id'] as String).compareTo(b['id'] as String);
    });
  final lines = <TicketLine>[];
  for (final voided in [false, true]) {
    final title = (voided ? 'report_void_bills' : 'shift_paid_bills').tr;
    final bills = rows
        .where(
          (row) =>
              (row['status'] == 'cancelled' ||
                  row['reverses_sale_id'] != null) ==
              voided,
        )
        .toList();
    lines.add(
      TicketLine.section(data is List ? '$title (${bills.length})' : title),
    );
    if (data is! List) {
      lines.add(TicketLine('shift_unavailable'.tr));
      continue;
    }
    for (final bill in bills) {
      final table = (bill['table_label'] ?? bill['table_code']) as String?;
      final reason = bill['reason'] as String?;
      final details = [
        '${displaySaleReference(bill['id'] as String, bill['document_number'])} · ${stamp(bill['at'])}',
        if (table != null && table.isNotEmpty) "${'table'.tr} $table",
        if (bill['reverses_sale_id'] case final String original)
          "${'reversal'.tr} · #${saleHistoryReference(original)}",
        if (voided && reason != null && reason.trim().isNotEmpty) reason.trim(),
      ];
      final amount = bill['total_minor'];
      final currency = bill['currency'];
      lines.add(
        TicketLine(
          details.join('\n'),
          amount is int && currency is String
              ? amount.toMinorCurrency(currency)
              : 'shift_unavailable'.tr,
        ),
      );
    }
  }
  return lines;
}

List<TicketLine> _ticketLines(
  BuildContext context,
  Json data,
  Json business,
  _ReportType type, {
  required bool day,
  required bool manager,
  required DateTime generatedAt,
  String? register,
  String? branch,
}) {
  final totals = ShiftTotals(data, business);
  final date = data['business_date'] as String?;
  final zone =
      data['timezone'] as String? ?? business['timezone'] as String? ?? 'UTC';
  final closed = data['closed_at'] != null;
  final shifts = jsonRows(data['shifts']);
  final payments = jsonRows(data['payments']);
  final cash = jsonRows(data['cash']);
  final counts = jsonRows(data['closing_counts']);
  String stamp(Object? value) =>
      shiftTimestamp(context, value, zone, businessDate: date);
  String tender(Json row) =>
      (row['payment_type_name'] ??
              row['payment_type_id'] ??
              'shift_unavailable'.tr)
          .toString();

  final lines = [
    TicketLine.title((business['name'] ?? 'ePOS').toString()),
    TicketLine.title((day ? 'report_day_end' : 'shift_report').tr),
    TicketLine.title(type.label.tr),
    TicketLine('shift_business_date'.tr, shiftBusinessDate(context, date)),
    if (branch != null) TicketLine('shift_branch'.tr, branch),
    if (!day)
      TicketLine(
        'shift_register'.tr,
        (data['profile_name'] ?? register ?? 'shift_unavailable'.tr).toString(),
      ),
    TicketLine((closed ? 'report_final' : 'report_interim').tr),
    TicketLine('report_generated_at'.tr, stamp(generatedAt)),
    for (final event in ['opened', if (closed) 'closed'])
      if (data['${event}_at'] != null)
        TicketLine(
          "${('shift_${event}_by').tr} · ${shiftPerson(data, '${event}_by')}",
          stamp(data['${event}_at']),
        ),
    if (data['id'] != null)
      TicketLine(data['document_number'] as String? ?? '#${data['id']}'),
    for (final note in shiftSummaryNotes(data)) TicketLine(note.tr),
  ];
  if (type == _ReportType.sales) {
    lines.addAll([
      TicketLine.section('shift_sales_breakdown'.tr),
      if (data['sales'] == null)
        TicketLine('shift_unavailable'.tr)
      else ...[
        TicketLine('shift_paid_bills'.tr, '${totals.paidBills}'),
        if (totals.averageBill != null)
          TicketLine(
            'shift_average_bill'.tr,
            totals.amount(totals.averageBill),
          ),
        for (final (key, value) in totals.salesBreakdown)
          if (value != null &&
              (key != 'shift_tips' ||
                  jsonRows(data['sales']).every((r) => r['tip_minor'] is int))) ...[
            if (key == 'shift_sales_tax')
              for (final line in totals.taxLines.entries)
                TicketLine(line.key, totals.amount(line.value)),
            TicketLine(key.tr, totals.amount(value)),
          ],
        TicketLine(
          'shift_net_sales'.tr,
          totals.amount(totals.netSales),
          TicketStyle.total,
        ),
        if (totals.estimated) TicketLine('shift_estimated_currency'.tr),
      ],
      if (day) ...[
        TicketLine.section('working_day'.tr),
        if (data['register_count'] != null)
          TicketLine('shift_registers'.tr, '${data['register_count']}'),
        TicketLine('shift_shifts'.tr, '${shifts.length}'),
        for (final row in shifts)
          TicketLine(
            "${row['profile_name'] ?? row['profile_id']} · ${shiftPerson(row, 'opened_by')}",
            (row['closed_at'] == null ? 'open' : 'closed').tr,
          ),
        TicketLine(
          'report_unpaid_bills'.tr,
          '${jsonRows(data['open_bills']).length}',
        ),
        TicketLine(
          'shift_variance'.tr,
          'shift_count_variances'.trParams({
            'count': '${jsonRows(data['discrepancies']).length}',
          }),
        ),
      ],
      TicketLine.section('report_payment_breakdown'.tr),
    ]);
    if (payments.isEmpty) {
      lines.add(
        TicketLine(
          (data['payments'] == null ? 'shift_unavailable' : 'shift_no_payments')
              .tr,
        ),
      );
    }
    for (final currency
        in (payments.map((p) => p['currency'] as String).toSet().toList()
          ..sort())) {
      final group = payments.where((p) => p['currency'] == currency).toList()
        ..sort((a, b) => tender(a).compareTo(tender(b)));
      var total = 0;
      for (final row in group) {
        total += row['amount_minor'] as int;
        lines.add(TicketLine(tender(row), shiftAmount(row, 'amount_minor')));
        if ((row['reversals_minor'] as int? ?? 0) != 0) {
          lines.add(
            TicketLine('shift_refunds'.tr, shiftAmount(row, 'reversals_minor')),
          );
        }
      }
      lines.add(
        TicketLine(
          "${'total'.tr} · $currency",
          total.toMinorCurrency(currency),
          TicketStyle.total,
        ),
      );
    }
    lines.addAll(_billListLines(data['bill_rows'], stamp));
  }
  if (type == _ReportType.products) {
    lines.addAll(saleProductsSummary(data, totals.currency));
    if (data['product_rows'] is List &&
        jsonRows(data['sales']).map((row) => row['currency']).toSet().length >
            1) {
      lines.add(
        TicketLine(
          "${'shift_net_sales'.tr} · ${totals.currency}",
          totals.amount(totals.netSales),
          TicketStyle.total,
        ),
      );
      if (totals.estimated) {
        lines.add(TicketLine('shift_estimated_currency'.tr));
      }
    }
  }
  if (type == _ReportType.drawer) {
    lines.add(TicketLine.section('shift_cash_drawer'.tr));
    final currencies = {
      for (final row in [
        ...cash,
        ...payments.where((p) => p['payment_kind'] == 'cash'),
      ])
        row['currency'] as String,
    };
    if (data['cash'] == null) {
      lines.add(TicketLine('shift_cash_unavailable'.tr));
    } else {
      if (currencies.isEmpty) currencies.add(totals.currency);
      for (final currency in currencies.toList()..sort()) {
        lines.add(TicketLine(currency, null, TicketStyle.total));
        for (final (kind, label) in [
          if (manager) ('opening', 'shift_opening_total'),
          ('cash_in', 'cash_in'),
          ('cash_out', 'cash_out'),
        ]) {
          final amount = cash
              .where(
                (row) => row['kind'] == kind && row['currency'] == currency,
              )
              .fold<int>(0, (sum, row) => sum + (row['amount_minor'] as int));
          lines.add(TicketLine(label.tr, amount.toMinorCurrency(currency)));
        }
        if (data['payments'] != null) {
          final net = payments
              .where(
                (row) =>
                    row['payment_kind'] == 'cash' &&
                    row['currency'] == currency,
              )
              .fold<int>(0, (sum, row) => sum + (row['amount_minor'] as int));
          lines.add(
            TicketLine(
              'report_net_cash_payments'.tr,
              net.toMinorCurrency(currency),
            ),
          );
        }
      }
    }
    if (!closed && manager && !day) {
      for (final row in jsonRows(data['drawer_counts']).where(
        (r) => r['payment_kind'] == 'cash' && r['expected_minor'] is int,
      )) {
        lines.add(
          TicketLine(
            "${'expected'.tr} · ${tender(row)}",
            shiftAmount(row, 'expected_minor'),
            TicketStyle.total,
          ),
        );
      }
    }
    if (closed || counts.isNotEmpty) {
      lines.add(TicketLine.section('shift_closing_counts'.tr));
      if (counts.isEmpty) {
        lines.add(
          TicketLine(
            (data['closing_counts'] == null
                    ? 'shift_unavailable'
                    : 'report_no_counts')
                .tr,
          ),
        );
      }
      Object? previousShift;
      for (final row in counts) {
        if (day && row['shift_id'] != previousShift) {
          previousShift = row['shift_id'];
          final shift = shifts
              .where((s) => s['id'] == previousShift)
              .firstOrNull;
          if (shift != null) {
            lines.add(
              TicketLine(
                "${shift['profile_name'] ?? shift['profile_id']} · ${shiftPerson(shift, 'opened_by')} · ${stamp(shift['opened_at'])}",
                null,
                TicketStyle.total,
              ),
            );
          }
        }
        lines.addAll([
          TicketLine(
            "${tender(row)} · ${row['currency']}",
            null,
            TicketStyle.total,
          ),
          if (row['expected_minor'] is int)
            TicketLine('expected'.tr, shiftAmount(row, 'expected_minor')),
          if (row['declared_minor'] is int)
            TicketLine('shift_declared'.tr, shiftAmount(row, 'declared_minor')),
          if (row['variance_minor'] is int)
            TicketLine('shift_variance'.tr, shiftVariance(row)),
          if (row['note'] case final String note when note.trim().isNotEmpty)
            TicketLine('${'cart_note'.tr}: $note'),
        ]);
      }
    }
    final recent = jsonRows(data['movements']);
    if (!day && recent.isNotEmpty) {
      lines.add(TicketLine.section('shift_recent_activity'.tr));
      for (final row in recent) {
        lines.add(
          TicketLine(
            "${(row['kind'] as String).tr} · ${stamp(row['created_at'])}",
            shiftAmount(row, 'amount_minor'),
          ),
        );
        lines.add(
          TicketLine(
            [
              shiftPerson(row, 'created_by'),
              if (row['reason'] != null) row['reason'],
            ].join(' · '),
          ),
        );
      }
    }
  }
  if (data['note'] case final String note when note.trim().isNotEmpty) {
    lines.addAll([TicketLine.section('cart_note'.tr), TicketLine(note)]);
  }
  return lines;
}
