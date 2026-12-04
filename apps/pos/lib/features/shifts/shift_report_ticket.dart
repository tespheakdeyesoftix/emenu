import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/currency_format.dart';
import '../../core/pos_api.dart';
import '../../core/pricing.dart';
import '../../core/register_shift_reports.dart' show shiftMergedBillId;
import '../sales/sale/sale_history_entry.dart' show saleHistoryReference;
import 'sale_products_summary.dart';
import 'thermal_report_paper.dart';
import 'summary_report_settings.dart';
export 'summary_report_settings.dart' show ShiftReportType;

String shiftTimestamp(
  BuildContext context,
  Object? value,
  String timezone, {
  String? businessDate,
}) => formatReportTimestamp(
  MaterialLocalizations.of(context),
  MediaQuery.alwaysUse24HourFormatOf(context),
  value,
  timezone,
  businessDate: businessDate,
);
String formatReportTimestamp(
  MaterialLocalizations material,
  bool use24,
  Object? value,
  String timezone, {
  String? businessDate,
  bool timeOnly = false,
  String Function(DateTime)? dateFormat,
}) {
  final parsed = DateTime.tryParse(value?.toString() ?? '');
  if (parsed == null) return 'shift_unavailable'.tr;
  final date = tz.TZDateTime.from(parsed, tz.getLocation(timezone));
  final time = material.formatTimeOfDay(
    TimeOfDay.fromDateTime(date),
    alwaysUse24HourFormat: use24,
  );
  final localDate = date.toIso8601String().substring(0, 10);
  return timeOnly || localDate == businessDate
      ? time
      : '${dateFormat?.call(date) ?? material.formatMediumDate(date)} · $time';
}

String shiftPerson(Json data, String key) =>
    (data['${key}_name'] ?? data[key] ?? 'shift_unavailable'.tr).toString();

String shiftReportReference(String id, Object? documentNumber) {
  final number = documentNumber is String ? documentNumber.trim() : '';
  final uuid = RegExp(
    r'^(?:possale_)?[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$',
    caseSensitive: false,
  );
  return number.isEmpty || uuid.hasMatch(number)
      ? '#${saleHistoryReference(number.isEmpty ? id : number)}'
      : number;
}

String shiftAmount(Json row, String field) =>
    ((row[field] as int?) ?? 0).toMinorCurrency(row['currency'] as String);

String shiftVoidReason(Json bill) {
  final reason = (bill['reason'] as String? ?? '').trim();
  final mergedId = shiftMergedBillId(bill);
  if (mergedId != null) {
    final message =
        (reason.startsWith('Merged back into ')
                ? 'report_merged_back_into'
                : 'report_merged_into')
            .trParams({
              'invoice': shiftReportReference(
                mergedId,
                bill['merged_into_document_number'],
              ),
            });
    return reason.isEmpty || shiftMergedBillId({'reason': reason}) != null
        ? message
        : '$message\n$reason';
  }
  if (reason == 'Merged in table split') return 'report_merged_table_split'.tr;
  return reason.isEmpty ? 'shift_unavailable'.tr : reason;
}

String shiftBusinessDate(BuildContext context, Object? value) =>
    formatReportDate(MaterialLocalizations.of(context), value);
String formatReportDate(
  MaterialLocalizations material,
  Object? value, {
  bool full = false,
}) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  return date == null
      ? 'shift_unavailable'.tr
      : full
      ? material.formatFullDate(date)
      : material.formatMediumDate(date);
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
    guests = saleRows.any((row) => row['guests'] is! int)
        ? null
        : saleRows.fold<int>(0, (total, row) => total + (row['guests'] as int));
    netSales = _sum(saleRows, 'amount_minor');
    tips = _sum(saleRows, 'tip_minor');
    currencyRounding = _sum(
      saleRows
          .map(
            (row) => <String, dynamic>{
              ...row,
              'currency_rounding_minor': row['currency_rounding_minor'] ?? 0,
            },
          )
          .toList(),
      'currency_rounding_minor',
    );
    _breakdown = {
      for (final key in [
        'subtotal_minor',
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
  late final int? guests;
  late final int refundCount;
  late final int? netSales;
  late final int? tips;
  late final int? currencyRounding;
  late final Map<String, int?> _breakdown;
  late final Map<String, int> taxLines;
  bool estimated = false;

  int? get refunds => _breakdown['refunds_minor'];
  int? get subtotal => _breakdown['subtotal_minor'];
  int? get discount => _breakdown['discount_minor'];
  int? get tax => _breakdown['tax_minor'];
  int? get revenue =>
      netSales == null || tips == null || currencyRounding == null
      ? null
      : netSales! + tips! + currencyRounding!;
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
      final amount = _convert(
        row[amountField] as int? ?? 0,
        row['currency'] as String,
        row['exchange_rate']?.toString(),
      );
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

List<String> shiftSummaryNotes(Json report) => [
  if (report['local_only'] == true)
    'shift_local_summary'
  else if (report['pending_sync'] == true)
    'shift_pending_summary',
  if (report['stale'] == true) 'shift_report_stale',
];

List<TicketLine> _billListLines(
  Object? data,
  String Function(Object?) closeTime,
  SummaryReportSettings settings,
) {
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
    if (!settings.shows(
      voided ? 'report_void_bills' : 'report_sale_transactions',
    )) {
      continue;
    }
    final title =
        (voided ? 'report_void_bills' : 'report_sale_transactions').tr;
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
    lines.add(const TicketLine.divider());
    if (data is! List) {
      lines.add(TicketLine('shift_unavailable'.tr));
      continue;
    }
    final widths = voided
        ? const [29.0, 22.0, 22.0, 27.0]
        : const [33.0, 21.0, 22.0, 24.0];
    final rightAligned = voided ? const {2} : const {2, 3};
    if (bills.isNotEmpty) {
      lines.add(
        TicketTableRow(
          [
            'report_invoice_number'.tr,
            'report_close_time'.tr,
            if (!voided) 'report_discount'.tr,
            'report_amount'.tr,
            if (voided) 'reason'.tr,
          ],
          widths: widths,
          header: true,
          rightAligned: rightAligned,
        ),
      );
    }
    for (final bill in bills) {
      final amount = bill['total_minor'];
      final currency = bill['currency'];
      final discount = bill['discount_minor'];
      final paidAmount = amount is int
          ? amount +
                (bill['tip_minor'] as int? ?? 0) +
                (bill['currency_rounding_minor'] as int? ?? 0)
          : null;
      lines.add(
        TicketTableRow(
          [
            shiftReportReference(bill['id'] as String, bill['document_number']),
            closeTime(bill['at']),
            if (!voided)
              discount is int && currency is String
                  ? discount.toMinorCurrency(currency)
                  : 'shift_unavailable'.tr,
            paidAmount != null && currency is String
                ? paidAmount.toMinorCurrency(currency)
                : 'shift_unavailable'.tr,
            if (voided) shiftVoidReason(bill),
          ],
          widths: widths,
          rightAligned: rightAligned,
        ),
      );
    }
    if (bills.isEmpty) lines.add(TicketLine('report_no_bills'.tr));
  }
  return lines;
}

List<TicketLine> shiftReportLines(
  MaterialLocalizations material,
  Json data,
  Json business,
  ShiftReportType type, {
  required bool day,
  required bool manager,
  required bool use24,
  required SummaryReportSettings settings,
  required DateTime generatedAt,
  String? register,
  String? branch,
  String Function(DateTime)? dateFormat,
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
  String stamp(Object? value) => formatReportTimestamp(
    material,
    use24,
    value,
    zone,
    businessDate: date,
    dateFormat: dateFormat,
  );
  String closeTime(Object? value) =>
      formatReportTimestamp(material, use24, value, zone, timeOnly: true);
  final businessDate = DateTime.tryParse(date ?? '');
  final formattedDate = dateFormat != null && businessDate != null
      ? dateFormat(businessDate)
      : formatReportDate(material, date, full: true);
  String tender(Json row) =>
      (row['payment_type_name'] ??
              row['payment_type_id'] ??
              'shift_unavailable'.tr)
          .toString();
  final profiles =
      ((data['profile_names'] as List?)?.cast<String>() ??
              shifts
                  .map((row) => row['profile_name'])
                  .whereType<String>()
                  .toSet()
                  .toList())
          .where((name) => name.trim().isNotEmpty)
          .join(', ');

  final lines = [
    TicketLine.title(
      (day ? 'report_working_day_title' : 'report_shift_title').tr,
    ),
    TicketLine.title(type.label.tr),
    if (type.needsBills) ...[
      TicketLine.title(
        shiftReportReference(
          data['id'] as String? ?? '',
          data['document_number'],
        ),
      ),
      const TicketLine.divider(),
      TicketLine('report_date'.tr, formattedDate),
      TicketLine(
        'report_branch'.tr,
        (data['branch_name'] ?? branch ?? 'shift_unavailable'.tr).toString(),
      ),
      TicketLine(
        'report_pos_profile'.tr,
        day
            ? (profiles.isEmpty ? 'shift_unavailable'.tr : profiles)
            : (data['profile_name'] ?? register ?? 'shift_unavailable'.tr)
                  .toString(),
      ),
      TicketLine('report_open_by'.tr, shiftPerson(data, 'opened_by')),
      TicketLine('report_open_at'.tr, stamp(data['opened_at'])),
      TicketLine('report_closed_by'.tr, shiftPerson(data, 'closed_by')),
      TicketLine(
        'report_closed_at'.tr,
        dateFormat == null
            ? closeTime(data['closed_at'])
            : stamp(data['closed_at']),
      ),
    ] else ...[
      TicketLine('shift_business_date'.tr, formattedDate),
      if (branch != null) TicketLine('shift_branch'.tr, branch),
      if (!day)
        TicketLine(
          'shift_register'.tr,
          (data['profile_name'] ?? register ?? 'shift_unavailable'.tr)
              .toString(),
        ),
      TicketLine((closed ? 'report_final' : 'report_interim').tr),
      TicketLine('report_generated_at'.tr, stamp(generatedAt)),
      for (final event in ['opened', if (closed) 'closed'])
        if (data['${event}_at'] != null)
          TicketLine(
            "${('shift_${event}_by').tr} · ${shiftPerson(data, '${event}_by')}",
            event == 'closed'
                ? closeTime(data['closed_at'])
                : stamp(data['opened_at']),
          ),
      if (data['id'] != null)
        TicketLine(data['document_number'] as String? ?? '#${data['id']}'),
    ],
    for (final note in shiftSummaryNotes(data)) TicketLine(note.tr),
  ];
  if (type == ShiftReportType.sales) {
    lines.addAll([
      if (settings.shows('report_sale_breakdown')) ...[
        TicketLine.section('report_sale_breakdown'.tr),
        const TicketLine.divider(),
        if (data['sales'] == null)
          TicketLine('shift_unavailable'.tr)
        else ...[
          TicketLine('report_total_transactions'.tr, '${totals.paidBills}'),
          TicketLine(
            'report_total_guests'.tr,
            totals.guests?.toString() ?? 'shift_unavailable'.tr,
          ),
          TicketLine(
            'report_average_paid_bill'.tr,
            totals.amount(totals.averageBill),
          ),
          TicketLine('report_subtotal'.tr, totals.amount(totals.subtotal)),
          TicketLine(
            'report_total_discount'.tr,
            totals.amount(totals.discount),
          ),
          for (final line in totals.taxLines.entries)
            TicketLine(line.key, totals.amount(line.value)),
          TicketLine(
            'report_total_tax'.tr,
            totals.amount(totals.tax),
            TicketStyle.total,
          ),
          TicketLine('report_total_tip'.tr, totals.amount(totals.tips)),
          TicketLine(
            'report_currency_rounding'.tr,
            totals.amount(totals.currencyRounding),
          ),
          TicketLine(
            'report_total_sale_revenue'.tr,
            totals.amount(totals.revenue),
            TicketStyle.total,
          ),
          if (totals.estimated) TicketLine('shift_estimated_currency'.tr),
        ],
      ],
      if (settings.shows('report_revenue_group_breakdown')) ...[
        TicketLine.section('report_revenue_group_breakdown'.tr),
        const TicketLine.divider(),
        if (data['revenue_rows'] is! List)
          TicketLine('shift_unavailable'.tr)
        else if (jsonRows(data['revenue_rows']).isEmpty)
          TicketLine('no_sales'.tr)
        else
          for (final row in jsonRows(data['revenue_rows']))
            TicketLine(switch (row['revenue_group']) {
              '__unassigned' => 'report_unassigned'.tr,
              '__adjustment' => 'report_revenue_adjustment'.tr,
              _ =>
                (row['name'] ?? row['revenue_group'] ?? 'report_unassigned'.tr)
                    .toString(),
            }, shiftAmount(row, 'amount_minor')),
      ],
    ]);
  }
  if (type == ShiftReportType.sales &&
      settings.shows('report_payment_breakdown')) {
    lines.addAll([
      TicketLine.section('report_payment_breakdown'.tr),
      const TicketLine.divider(),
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
  }
  if (type == ShiftReportType.products) {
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
  if (type == ShiftReportType.drawer || type == ShiftReportType.sales) {
    if (type == ShiftReportType.drawer ||
        settings.shows('report_cash_drawer_breakdown')) {
      lines.add(
        TicketLine.section(
          (type == ShiftReportType.sales
                  ? 'report_cash_drawer_breakdown'
                  : 'shift_cash_drawer')
              .tr,
        ),
      );
      lines.add(const TicketLine.divider());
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
          lines.add(
            TicketLine.groupStart(
              currency,
              null,
              style: TicketStyle.total,
              keepFollowing:
                  (manager ? 1 : 0) + 2 + (data['payments'] != null ? 1 : 0),
            ),
          );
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
    }
    if ((closed || counts.isNotEmpty) &&
        (type == ShiftReportType.drawer ||
            settings.shows('shift_closing_counts'))) {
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
    if (type == ShiftReportType.drawer && !day && recent.isNotEmpty) {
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
  if (type.needsBills) {
    lines.addAll(
      _billListLines(
        data['bill_rows'],
        closeTime,
        type == ShiftReportType.sales
            ? settings
            : const SummaryReportSettings(),
      ),
    );
  }
  if (data['note'] case final String note
      when note.trim().isNotEmpty &&
          (type != ShiftReportType.sales || settings.shows('cart_note'))) {
    lines.addAll([TicketLine.section('cart_note'.tr), TicketLine(note)]);
  }
  return lines;
}
