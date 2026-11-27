import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../../sales/sale/cart_line.dart';
import '../../sales/sale/sale_history_entry.dart';
import '../../sales/sale/sale_service.dart';
import '../../sales/sale/widgets/receipt_dialog.dart' show ReversalDialog;
import '../../sales/sale/widgets/void_bill_note.dart';

String salesActivityLabel(
  BuildContext context,
  DateTime time,
  tz.Location zone,
) {
  final local = tz.TZDateTime.from(time, zone);
  final format = MaterialLocalizations.of(context);
  return '${format.formatShortDate(local)} · '
      '${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

class SaleDetailDialogWidget extends StatefulWidget {
  const SaleDetailDialogWidget({
    super.key,
    required this.entry,
    required this.service,
    required this.operatorId,
    required this.timeZone,
    required this.isCurrent,
    required this.afterChange,
    this.loadServer,
  });

  final SaleHistoryEntry entry;
  final SaleService service;
  final String operatorId;
  final tz.Location timeZone;
  final bool Function() isCurrent;
  final VoidCallback afterChange;
  final Future<Json> Function()? loadServer;

  @override
  State<SaleDetailDialogWidget> createState() => _SaleDetailDialogWidgetState();
}

class _SaleDetailDialogWidgetState extends State<SaleDetailDialogWidget> {
  late Future<Json>? _server = widget.loadServer?.call();

  SaleHistoryEntry get _entry => widget.entry;
  SaleService get _service => widget.service;

  void _resume() {
    if (!widget.isCurrent()) return;
    Navigator.pop(context);
    _service.openHeldBillFromHistory(_entry.bill!);
  }

  Future<void> _voidBill() async {
    final voided = await confirmVoidBill(
      context,
      service: _service,
      bill: _entry.bill!,
      isCurrent: widget.isCurrent,
    );
    if (!voided || !mounted || !widget.isCurrent()) return;
    Navigator.pop(context);
    widget.afterChange();
  }

  Future<void> _reverse() async {
    final sale = _entry.sale!;
    if (!widget.isCurrent() || !_service.canReverseSale(sale)) return;
    final expected = _service.operatingContext;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => ReversalDialog(
        sale: sale,
        offlineOperations: _service.storeOperations,
      ),
    );
    if (reason == null || !mounted || !widget.isCurrent()) return;
    Navigator.pop(context);
    await _service.reverseSale(sale, reason, expected);
    widget.afterChange();
  }

  Future<void> _receipt() => _service.printCompletedSale(_entry.sale!);

  @override
  Widget build(BuildContext context) {
    final sale = _entry.sale;
    final colors = Theme.of(context).colorScheme;
    final content = _server == null
        ? _details(_entry.data)
        : FutureBuilder<Json>(
            future: _server,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _header(_entry.data),
                    const SizedBox(height: 12),
                    Text('sales_details_unavailable'.tr),
                    TextButton(
                      onPressed: !widget.isCurrent()
                          ? null
                          : () =>
                                setState(() => _server = widget.loadServer!()),
                      child: Text('refresh'.tr),
                    ),
                  ],
                );
              }
              return _details(snapshot.data!);
            },
          );
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: SizedBox(
        width: 880,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${'sales_details'.tr} ${_entry.displayReference}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'close'.tr,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ColoredBox(
                color: colors.surfaceContainerHigh,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: content,
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_entry.bill != null) ...[
                    Obx(
                      () => TextButton(
                        onPressed: _service.canVoidBills ? _voidBill : null,
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                        ),
                        child: Text('sale_void_bill'.tr),
                      ),
                    ),
                    FilledButton(
                      onPressed: _resume,
                      child: Text('sales_resume'.tr),
                    ),
                  ],
                  if (sale != null) ...[
                    if (_entry.reversalStatus == null &&
                        _service.canReverseSale(sale))
                      TextButton(
                        onPressed: _reverse,
                        child: Text('reverse_sale'.tr),
                      ),
                    FilledButton.icon(
                      onPressed: _receipt,
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: Text('receipt'.tr),
                    ),
                  ],
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('close'.tr),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(Json data) {
    final tender = historyObject(data['receipt']);
    final status = !_entry.serverOnly
        ? _entry.status
        : switch (data['status']) {
            'cancelled' => SaleHistoryStatus.voided,
            'paid' =>
              data['reverses_sale_id'] == null
                  ? SaleHistoryStatus.closed
                  : SaleHistoryStatus.voided,
            _ => _entry.status,
          };
    final customer = data['customer_name'] as String? ?? _entry.customer;
    final operatorName =
        tender['operator_name'] as String? ?? _entry.operatorName;
    final table = data['table_label'] as String? ?? _entry.table;
    final cover = data['guest_cover'] ?? tender['guest_cover'];
    final labels = [
      status.label.tr,
      if (_entry.carryover) 'sales_carryover'.tr,
      if (_entry.reversalStatus case final reversal?) reversal.tr,
      if (_entry.sync case final job? when job.status != 'synced')
        job.status.tr,
    ];
    final business = historyObject(
      historyObject(data['quote_context'])['business'],
    );
    final issuer = _SaleInfoGroup(
      title:
          (tender['business_name'] ??
                  business['name'] ??
                  _service.business['name'] ??
                  'eMenu POS')
              .toString(),
      fields: [
        if (operatorName != null) ('bill_preview_cashier', operatorName),
      ],
    );
    final recipient = _SaleInfoGroup(
      title: 'bill_preview_bill_to'.tr,
      name: customer ?? 'default_customer'.tr,
      fields: [
        ('table', table ?? 'counter'.tr),
        if (cover is int && cover > 0) ('guest_cover', '$cover'),
      ],
    );
    final details = _SaleInfoGroup(
      title: 'bill_preview_bill_details'.tr,
      fields: [
        ('sales_reference', _entry.displayReference),
        ('sales_status', labels.join(' · ')),
        (
          'sales_time',
          salesActivityLabel(context, _entry.activity, widget.timeZone),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, size) => size.maxWidth >= 620
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: issuer),
                const SizedBox(width: 20),
                Expanded(child: recipient),
                const SizedBox(width: 20),
                Expanded(flex: 2, child: details),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [issuer, recipient, details],
            ),
    );
  }

  Widget _details(Json data) {
    final receipt = historyObject(data['receipt']);
    final config = historyObject(
      historyObject(data['quote_context'])['profile'],
    )['config'];
    final isHeldSnapshot = !_entry.serverOnly && _entry.sale == null;
    final language = Get.locale?.languageCode ?? 'km';
    final lines = jsonRows(
      isHeldSnapshot || _entry.serverOnly ? data['lines'] : data['quote'],
    );
    final payments = jsonRows(data['payments']);
    final totals = <String, int>{};
    final currency = data['currency'] as String? ?? _entry.currency;
    final total = data['total_minor'] as int? ?? _entry.amount;
    final tip = (data['tip_minor'] as int?) ?? 0;
    final reason = data['reason'] as String?;
    final cancelPrintReason =
        (data['cancel_print_reason'] ?? receipt['cancel_print_reason'])
            as String?;
    final saleNote = data['note'] as String?;
    final billDiscount = historyObject(data['bill_discount']);
    final billDiscountNote = billDiscount['note'] as String?;
    final billDiscountAmount = data['bill_discount_amount_minor'] as int?;
    final original =
        data['reverses_sale_id'] as String? ?? _entry.sale?.reversesSaleId;
    final reversedBy = data['reversed_by_sale_id'] as String?;

    final itemRows = <Widget>[];
    var itemNumber = 0;
    final groups = <Object?, List<Json>>{};
    for (final line in [...lines, ...jsonRows(data['voided_lines'])]) {
      (groups[line['order_session']] ??= []).add(line);
    }
    for (final group in groups.values) {
      final first = group.first;
      final time = DateTime.tryParse(first['ordered_at'] as String? ?? '');
      if (time != null) {
        itemRows.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              [
                salesActivityLabel(context, time, widget.timeZone),
                ?first['ordered_by_name'],
              ].join(' · '),
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        );
      }
      for (final saved in group) {
        final voided = saved['status'] == 'void';
        final line = isHeldSnapshot || saved['product'] is Map
            ? CartLine.fromHeldSnapshot(saved).quote(historyObject(config))
            : saved;
        final name =
            line['name_$language'] ??
            line['product_name'] ??
            line['product_id'];
        final portion =
            line['portion_name'] ?? historyObject(saved['portion'])['label'];
        final note = line['note'] as String?;
        final freeReason = line['free_reason'] as String?;
        final discountDetails = [
          if (line['discount_bps'] case final int rate)
            displayDiscount(
              -(line['discount_minor'] as int? ?? 0),
              currency,
              rateBps: rate,
            ),
          if (line['discount_note'] case final String note) note,
        ];
        final voidReason = line['void_reason'] as String?;
        final modifiers = jsonRows(saved['modifiers'])
            .map(
              (modifier) =>
                  modifier['name_$language'] ??
                  modifier['label_$language'] ??
                  modifier['name'] ??
                  modifier['label'] ??
                  '',
            )
            .where((name) => name.toString().isNotEmpty)
            .join(', ');
        for (final field in const [
          'subtotal_minor',
          'discount_minor',
          'tax_minor',
        ]) {
          if (line[field] case final int amount when !voided) {
            totals.update(field, (sum) => sum + amount, ifAbsent: () => amount);
          }
        }
        itemRows.add(
          _SaleItemRow(
            number: '${++itemNumber}',
            description:
                '$name${portion == null ? '' : ' · $portion'}'
                '${modifiers.isEmpty ? '' : '\n+ $modifiers'}'
                '${note == null || note.isEmpty ? '' : '\n$note'}'
                '${freeReason == null ? '' : '\n${'cart_free'.tr} · $freeReason'}'
                '${discountDetails.isEmpty ? '' : '\n${'cart_discount'.tr} · ${discountDetails.join(' · ')}'}'
                '${voidReason == null ? '' : '\n$voidReason'}',
            quantity: '${line['quantity'] ?? '—'}',
            price: line['unit_price_minor'] is int
                ? (line['unit_price_minor'] as int).toMinorCurrency(currency)
                : '—',
            discount: line['discount_minor'] is int
                ? (line['discount_minor'] as int).toMinorCurrency(currency)
                : '—',
            voided: voided,
            amount: voided
                ? 'sales_void'.tr
                : line['total_minor'] is int
                ? (line['total_minor'] as int).toMinorCurrency(currency)
                : '—',
          ),
        );
      }
    }
    final savedBillTotals = historyObject(data['bill_totals']);
    final savedTax = savedBillTotals['tax_minor'] ?? data['tax_minor'];
    if (savedTax is int) totals['tax_minor'] = savedTax;
    final names = historyObject(receipt['payment_type_names']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(data),
        if (saleNote != null && saleNote.isNotEmpty)
          Text('${'sale_note'.tr} · $saleNote'),
        if (cancelPrintReason != null && cancelPrintReason.isNotEmpty)
          Text('${'cancel_print_reason'.tr} · $cancelPrintReason'),
        if (original != null)
          Text('${'original_receipt'.tr} #${saleHistoryReference(original)}'),
        if (reversedBy != null)
          Text('${'reversal'.tr} #${saleHistoryReference(reversedBy)}'),
        if (reason != null && reason.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('${'reason'.tr} · $reason'),
        ],
        const Divider(),
        Text('sales_items'.tr, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        _SaleItems(children: itemRows),
        const SizedBox(height: 18),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox(
            width: 390,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'bill_preview_summary'.tr,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (totals['subtotal_minor'] case final subtotal?)
                  _detailRow(
                    'cart_subtotal'.tr,
                    subtotal.toMinorCurrency(currency),
                  ),
                if (totals['discount_minor'] case final discount?
                    when discount != 0)
                  _detailRow(
                    'sales_discount'.tr,
                    discount.toMinorCurrency(currency),
                  ),
                if (billDiscountAmount != null && billDiscountNote != null)
                  _detailRow(
                    '${'cart_bill_discount'.tr} · $billDiscountNote',
                    displayDiscount(
                      -billDiscountAmount,
                      currency,
                      rateBps: billDiscount['percent_bps'] as int?,
                    ),
                  ),
                if (totals['tax_minor'] case final tax? when tax != 0)
                  _detailRow('receipt_tax'.tr, tax.toMinorCurrency(currency)),
                if (tip != 0) ...[
                  _detailRow(
                    'payment_bill_total'.tr,
                    total.toMinorCurrency(currency),
                  ),
                  _detailRow('payment_tip'.tr, tip.toMinorCurrency(currency)),
                ],
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: _detailRow(
                    'total'.tr,
                    (total + tip).toMinorCurrency(currency),
                    emphasized: true,
                  ),
                ),
                if (payments.isNotEmpty) ...[
                  const Divider(height: 24),
                  Text(
                    'shift_payments'.tr,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ],
                for (final payment in payments)
                  _detailRow(
                    payment['entry_type'] == 'change'
                        ? 'change'.tr
                        : (payment['payment_type_name'] ??
                                  names[payment['payment_type_id']] ??
                                  'payment_type'.tr)
                              as String,
                    (payment['amount_minor'] as int).toMinorCurrency(
                      payment['currency'] as String,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_entry.sync?.lastError case final error?)
          Text(
            error.tr,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  Widget _detailRow(String label, String value, {bool emphasized = false}) {
    final style = emphasized ? Theme.of(context).textTheme.titleMedium : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _SaleInfoGroup extends StatelessWidget {
  const _SaleInfoGroup({required this.title, required this.fields, this.name});
  final String title;
  final String? name;
  final List<(String, String)> fields;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(title, style: theme.textTheme.titleSmall),
        if (name != null) Text(name!, style: theme.textTheme.titleMedium),
        for (final (label, value) in fields)
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${label.tr}: ',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
                TextSpan(text: value),
              ],
            ),
          ),
      ],
    );
  }
}

class _SaleItems extends StatefulWidget {
  const _SaleItems({required this.children});
  final List<Widget> children;

  @override
  State<_SaleItems> createState() => _SaleItemsState();
}

class _SaleItemsState extends State<_SaleItems> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final wide = size.maxWidth >= 760;
      return Scrollbar(
        controller: _scroll,
        thumbVisibility: !wide,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.only(bottom: wide ? 0 : 12),
          child: SizedBox(
            width: wide ? size.maxWidth : 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SaleItemRow(
                  header: true,
                  number: 'bill_preview_number'.tr,
                  description: 'bill_preview_description'.tr,
                  quantity: 'bill_preview_quantity'.tr,
                  price: 'cart_price'.tr,
                  discount: 'cart_discount'.tr,
                  amount: 'amount'.tr,
                ),
                ...widget.children,
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _SaleItemRow extends StatelessWidget {
  const _SaleItemRow({
    required this.number,
    required this.description,
    required this.quantity,
    required this.price,
    required this.discount,
    required this.amount,
    this.header = false,
    this.voided = false,
  });
  final String number, description, quantity, price, discount, amount;
  final bool header, voided;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cell(String value, {TextAlign align = TextAlign.start}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Text(
        value,
        textAlign: align,
        style: header
            ? theme.textTheme.labelLarge
            : theme.textTheme.bodyMedium?.copyWith(
                color: voided ? theme.colorScheme.error : null,
              ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: header ? theme.colorScheme.surfaceContainerHigh : null,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 48, child: cell(number)),
          Expanded(flex: 4, child: cell(description)),
          SizedBox(width: 92, child: cell(quantity, align: TextAlign.end)),
          Expanded(flex: 2, child: cell(price, align: TextAlign.end)),
          Expanded(flex: 2, child: cell(discount, align: TextAlign.end)),
          Expanded(flex: 2, child: cell(amount, align: TextAlign.end)),
        ],
      ),
    );
  }
}
