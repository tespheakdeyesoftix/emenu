import 'dart:convert';

import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/pos_api.dart';
import '../../core/register_history_scope.dart';
import '../../core/sale_types.dart';
import '../sales/sale/sale_history_entry.dart';
import '../shifts/shift_report_ticket.dart' show formatShiftReportDate;

enum HistoryColumn {
  reference('sales_reference', 146),
  activity('sales_time', 186),
  table('history_table', 110),
  customer('customer', 150),
  status('sales_status', 174),
  quantity('sales_items', 76),
  total('total', 110),
  type('sale_type', 140),
  discount('sales_discount', 110),
  tax('receipt_tax', 100),
  subtotal('cart_subtotal', 110),
  timeIn('history_time_in', 186),
  timeOut('history_time_out', 186);

  const HistoryColumn(this.label, this.width);
  final String label;
  final double width;
  bool get numeric =>
      const {quantity, total, subtotal, discount, tax}.contains(this);
}

class ColumnLayout {
  ColumnLayout(this.order, this.visible);
  factory ColumnLayout.defaults() =>
      ColumnLayout(HistoryColumn.values, HistoryColumn.values.take(7).toSet());
  final List<HistoryColumn> order;
  final Set<HistoryColumn> visible;
  String encode() => jsonEncode({
    'order': order.map((c) => c.name).toList(),
    'visible': visible.map((c) => c.name).toList(),
  });
  factory ColumnLayout.decode(String? raw) {
    if (raw == null) return ColumnLayout.defaults();
    final data = jsonDecode(raw);
    if (data is! Map || data['order'] is! List || data['visible'] is! List) {
      return ColumnLayout.defaults();
    }
    final byName = {for (final c in HistoryColumn.values) c.name: c};
    final order = {
      ...(data['order'] as List).map((v) => byName[v]).nonNulls,
      ...HistoryColumn.values,
    }.toList();
    final shown = (data['visible'] as List)
        .map((v) => byName[v])
        .nonNulls
        .toSet();
    return shown.isEmpty ? ColumnLayout.defaults() : ColumnLayout(order, shown);
  }
}

enum HistoryField {
  type('sale_type'),
  shift('history_shift'),
  day('history_day'),
  table('history_table'),
  group('history_group'),
  customer('customer'),
  payment('payment_type'),
  company('delivery_company');

  const HistoryField(this.label);
  final String label;
}

class HistoryFilters {
  const HistoryFilters({this.dates, this.fields = const {}});
  final HistoryDates? dates;
  final Map<HistoryField, String> fields;
  int get count => fields.length + (dates == null ? 0 : 1);
}

enum HistorySync {
  all('sales_all'),
  synced('synced'),
  unsynced('history_unsynced');

  const HistorySync(this.label);
  final String label;
}

enum HistorySort {
  newest('history_newest'),
  oldest('history_oldest'),
  high('history_high'),
  low('history_low'),
  referenceAsc('history_ref_asc'),
  referenceDesc('history_ref_desc');

  const HistorySort(this.label);
  final String label;
  int compare(HistoryRow a, HistoryRow b) {
    final first = switch (this) {
      newest => b.entry.activity.compareTo(a.entry.activity),
      oldest => a.entry.activity.compareTo(b.entry.activity),
      high => b.entry.amount.compareTo(a.entry.amount),
      low => a.entry.amount.compareTo(b.entry.amount),
      referenceAsc => a.entry.reference.compareTo(b.entry.reference),
      referenceDesc => b.entry.reference.compareTo(a.entry.reference),
    };
    return first == 0 ? a.entry.id.compareTo(b.entry.id) : first;
  }
}

String? historySyncStatus(SaleHistoryEntry e) =>
    e.sync?.status ?? e.orderSyncStatus ?? (e.serverOnly ? 'synced' : null);
String historyDate(DateTime d) => d.toIso8601String().split('T').first;

String historyDateRangeLabel(HistoryDates range) =>
    '${formatShiftReportDate(DateTime.parse(range.from))} – '
    '${formatShiftReportDate(DateTime.parse(range.to))}';

class HistoryRow {
  HistoryRow(
    this.entry,
    Json context,
    Map<String, Json> tables,
    ProfileSaleTypes types,
    tz.Location zone,
  ) {
    final data = entry.data;
    final draft = historyObject(data['draft']);
    final receipt = historyObject(data['receipt']);
    final snapshot = historyObject(data['quote_context']);
    final operating = historyObject(
      data['operating_context'] ?? draft['expected_context'],
    );
    final settled = decodeHistoryObject(entry.sale?.settlement);
    Object? value(String key) =>
        data[key] ??
        receipt[key] ??
        draft[key] ??
        operating[key] ??
        settled[key];
    final table = tables[value('table_id') ?? entry.bill?.tableId];
    String? number(String field, String section) {
      final id = value('${field}_id');
      for (final source in [snapshot, context]) {
        final period = historyObject(source[section]);
        if (id != null &&
            period['id'] == id &&
            period['document_number'] is String) {
          return period['document_number'];
        }
      }
      return null;
    }

    final code = value('sale_type') as String?;
    final name =
        value('sale_type_name') as String? ??
        (code == null ? null : types.typeName(code));
    type = switch (name) {
      null => 'order_unspecified_type'.tr,
      'Dine In' || 'Take Away' || 'Pickup' => name.tr,
      'Delivery' => 'order_delivery'.tr,
      _ => name,
    };
    final company = value('delivery_company') as String?;
    final names = historyObject(receipt['payment_type_names']);
    final hostedPayments = data['history_payment_names'];
    final tenders = {
      if (hostedPayments is String)
        ...((jsonDecode(hostedPayments) as List).whereType<String>()),
      if (hostedPayments is List) ...hostedPayments.whereType<String>(),
      for (final p in jsonRows(
        settled['payments'] ?? data['payments'] ?? draft['payments'],
      ))
        if (p['entry_type'] != 'change')
          (p['payment_type_name'] ??
                  names[p['payment_type_id']] ??
                  p['payment_type_id'])
              ?.toString(),
    }..remove(null);
    fields = {
      HistoryField.type: [type, ?code],
      HistoryField.shift: [
        ?(value('shift_number') ?? number('shift', 'cashier_shift'))
            ?.toString(),
        ?value('shift_id')?.toString(),
      ],
      HistoryField.day: [
        ?(value('working_day_number') ?? number('working_day', 'working_day'))
            ?.toString(),
        ?value('working_day_id')?.toString(),
      ],
      HistoryField.customer: [
        ?entry.customer,
        ?value('customer_id')?.toString(),
      ],
      HistoryField.table: [
        entry.table ?? 'counter'.tr,
        ?value('table_code')?.toString(),
      ],
      HistoryField.group: [
        ?(value('table_group_name') ?? table?['group_name'])?.toString(),
      ],
      HistoryField.company: [
        ?(value('delivery_company_name') ??
                (company == null ? null : types.companyName(company)))
            ?.toString(),
        ?company,
      ],
      HistoryField.payment: tenders.whereType<String>().toList(),
    };
    final totals = historyObject(data['bill_totals']);
    // Earlier offline checkouts saved the quoted line amounts before bill_totals existed.
    final quote = totals.isEmpty ? jsonRows(data['quote']) : const <Json>[];
    int? amount(String key) {
      final saved = totals[key] ?? value(key);
      if (saved is int) return saved;
      if (quote.isEmpty || quote.any((line) => line[key] is! int)) return null;
      return quote.fold<int>(0, (sum, line) => sum + (line[key] as int));
    }

    subtotal = amount('subtotal_minor');
    discount = amount('discount_minor');
    tax = amount('tax_minor') ?? amount('total_tax_amount');
    timeIn = DateTime.tryParse(value('created_at')?.toString() ?? '');
    timeOut =
        DateTime.tryParse(value('settled_at')?.toString() ?? '') ??
        (entry.status == SaleHistoryStatus.closed ||
                entry.status == SaleHistoryStatus.voided
            ? entry.activity
            : null);
    businessDate =
        data['posting_date']?.toString() ??
        value('business_date')?.toString() ??
        historyDate(tz.TZDateTime.from(entry.activity, zone));
    identifiers = [
      entry.id,
      entry.reference,
      entry.displayReference,
      '#${saleHistoryReference(entry.id)}',
      settled['id'],
      draft['id'],
      decodeHistoryObject(entry.sync?.serverDraft)['id'],
    ].whereType<String>().join(' ').toLowerCase();
  }
  final SaleHistoryEntry entry;
  late final String identifiers, type, businessDate;
  late final DateTime? timeIn, timeOut;
  late final int? subtotal, discount, tax;
  late final Map<HistoryField, List<String>> fields;
  bool matches(String search, HistorySync sync, HistoryFilters filters) {
    if (!identifiers.contains(search)) return false;
    if (sync != HistorySync.all &&
        (historySyncStatus(entry) == 'synced') !=
            (sync == HistorySync.synced)) {
      return false;
    }
    final dates = filters.dates;
    if (dates != null &&
        (businessDate.compareTo(dates.from) < 0 ||
            businessDate.compareTo(dates.to) > 0)) {
      return false;
    }
    return filters.fields.entries.every(
      (f) => fields[f.key]!.any(
        (v) => v.toLowerCase().contains(f.value.toLowerCase()),
      ),
    );
  }
}
