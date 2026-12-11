import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../shared/seating_labels.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../../../core/sale_item_grouping.dart';
import '../../../shared/note_dialog_widget.dart';
import '../../../shared/detail_dialog.dart';
import '../../../helpers/helper.dart' show catalogLabel;
import '../../bookings/widgets/booking_sale_reference.dart';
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
  return '${local.day.toString().padLeft(2, '0')}/'
      '${local.month.toString().padLeft(2, '0')}/'
      '${local.year.toString().padLeft(4, '0')} · '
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
    this.loadBooking,
    this.readOnly = false,
  });

  final SaleHistoryEntry entry;
  final SaleService service;
  final String operatorId;
  final tz.Location timeZone;
  final bool Function() isCurrent;
  final VoidCallback afterChange;
  final Future<Json> Function()? loadServer;
  final Future<Json> Function()? loadBooking;
  final bool readOnly;

  Future<void> openFromDesk(BuildContext context) async {
    final load = loadServer!;
    final route = ModalRoute.of(context);
    bool current() =>
        context.mounted && isCurrent() && (route == null || route.isCurrent);
    try {
      late Json bill;
      while (true) {
        if (!current()) return;
        if (service.heldBills.any((local) => local.id == entry.id)) {
          await service.openPendingOrder(entry.id);
          return;
        }
        try {
          bill = await load();
          break;
        } on PosApiError catch (error) {
          if (!context.mounted || !current()) return;
          if (!error.transient) rethrow;
          final retry = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text('${'sales_details'.tr} ${entry.displayReference}'),
              content: Text('pending_bill_connection_retry'.tr),
              actions: dialogActions([
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text('close'.tr),
                ),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  icon: const Icon(Icons.refresh),
                  label: Text('retry'.tr),
                ),
              ]),
            ),
          );
          if (retry != true) return;
        }
      }
      if (!context.mounted || !current()) return;
      if (service.heldBills.any((local) => local.id == entry.id)) {
        await service.openPendingOrder(entry.id);
        return;
      }
      await service.resumeHostedBill(bill, entry.id, operatorId);
    } catch (error) {
      if (current()) service.register.showError(error);
    }
  }

  @override
  State<SaleDetailDialogWidget> createState() => _SaleDetailDialogWidgetState();
}

class _SaleDetailDialogWidgetState extends State<SaleDetailDialogWidget> {
  late Future<Json>? _server = widget.loadServer?.call();
  late final Future<Json>? _booking = widget.loadBooking?.call();
  bool _opening = false;
  bool _printing = false;

  SaleHistoryEntry get _entry => widget.entry;
  SaleService get _service => widget.service;

  Future<void> _openServerSale() async {
    final load = widget.loadServer;
    if (_opening || load == null || !widget.isCurrent()) return;
    setState(() => _opening = true);
    final sales = _service;
    try {
      if (sales.heldBills.any((bill) => bill.id == _entry.id)) {
        if (await sales.openPendingOrder(_entry.id) && mounted) {
          Navigator.pop(context);
        }
        return;
      }
      final bill = await load();
      if (!mounted || !widget.isCurrent()) return;
      final opened = await sales.resumeHostedBill(
        bill,
        _entry.id,
        widget.operatorId,
      );
      if (opened && mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted && widget.isCurrent()) sales.register.showError(error);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _resume() async {
    if (_opening || !widget.isCurrent()) return;
    setState(() => _opening = true);
    try {
      final opened = await _service.openHeldBillFromHistory(_entry.bill!);
      if (opened && mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted && widget.isCurrent()) _service.register.showError(error);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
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

  Future<void> _reopen(Json paid) async {
    if (_opening || !widget.isCurrent()) return;
    final expected = _service.operatingContext;
    final actor = _service.operator.value?.id;
    setState(() => _opening = true);
    var reopened = false;
    try {
      await NoteDialogWidget.edit(context, database: _service.database,
        noteKey: 'reopen_order:${paid['profile_id']}', title: 'reopen_order'.tr,
        initial: null, requireReason: true,
        description: 'reopen_payment_notice'.tr,
        apply: (reason) async {
          if (!mounted || !widget.isCurrent() || _service.operator.value?.id != actor) return false;
          reopened = await _service.reopenPaidBill(paid, _entry.sale, reason, expected);
          return reopened;
        });
      if (reopened && mounted) {
        Navigator.pop(context);
        widget.afterChange();
      }
    } catch (error) {
      if (mounted) _service.register.showError(error);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _reverseHosted(Json paid) async {
    if (!widget.isCurrent()) return;
    final expected = _service.operatingContext;
    await NoteDialogWidget.edit(
      context,
      database: _service.database,
      noteKey: 'reverse_sale:${paid['profile_id']}',
      title: 'reverse_sale'.tr,
      description: 'reversal_external'.tr,
      initial: null,
      requireReason: true,
      apply: (reason) async {
        if (!mounted || !widget.isCurrent()) return false;
        final saved = await _service.reverseHostedPaidBill(
          paid,
          reason,
          expected,
        );
        if (saved && mounted) {
          Navigator.pop(context);
          widget.afterChange();
        }
        return saved;
      },
    );
  }

  Widget _paidCorrectionMenu(Json? hosted) {
    final sale = _entry.sale;
    final paid = hosted ?? _service.paidBillForReopen(sale);
    final canReopen =
        _entry.reversalStatus == null &&
        paid != null &&
        _service.canReopenPaidBill(paid, sale);
    final canReverse = hosted == null
        ? _entry.reversalStatus == null && _service.canReverseSale(sale!)
        : _service.mayCorrectPaidBill(hosted, 'allow_void_closed_bill') &&
              !_service.storeOperations &&
              !_service.paired.value &&
              _service.online.value;
    if (!canReopen && !canReverse) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: PopupMenuButton<VoidCallback>(
        enabled: !_opening && !_printing && widget.isCurrent(),
        icon: const Icon(Icons.more_horiz),
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          if (canReopen)
            PopupMenuItem(
              value: () => _reopen(paid),
              child: Text('reopen_order'.tr),
            ),
          if (canReverse)
            PopupMenuItem(
              value: hosted == null ? _reverse : () => _reverseHosted(hosted),
              child: Text('reverse_sale'.tr),
            ),
        ],
      ),
    );
  }

  Widget _paidSaleActions({required bool fullScreen, Json? hosted}) => Row(
    mainAxisSize: fullScreen ? MainAxisSize.max : MainAxisSize.min,
    children: [
      Flexible(
        fit: fullScreen ? FlexFit.tight : FlexFit.loose,
        child: _reprintButton(hosted: hosted),
      ),
      if (!widget.readOnly &&
          (hosted != null
              ? _entry.status == SaleHistoryStatus.closed
              : _entry.reversalStatus == null))
        Obx(() => _paidCorrectionMenu(hosted)),
    ],
  );

  Widget _reprintButton({Json? hosted}) => FilledButton.icon(
    onPressed: _printing || !widget.isCurrent()
        ? null
        : () async {
            if (_printing || !widget.isCurrent()) return;
            setState(() => _printing = true);
            try {
              if (hosted == null) {
                await _service.printCompletedSale(_entry.sale!);
              } else {
                await _service.printHostedPaidSale(hosted);
              }
            } finally {
              if (mounted) setState(() => _printing = false);
            }
          },
    icon: const Icon(Icons.receipt_long_outlined),
    label: Text('receipt_reprint'.tr),
  );

  @override
  Widget build(BuildContext context) {
    final sale = _entry.sale;
    final colors = Theme.of(context).colorScheme;
    final fullScreen = usesFullScreenDetail(context);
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
              return _details(snapshot.requireData);
            },
          );
    return DetailDialog(
      title: '${'sales_details'.tr} ${_entry.displayReference}',
      child: SizedBox(
        width: 880,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!fullScreen)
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
            if (_entry.serverOnly && !widget.readOnly)
              _pendingBillControl(banner: true),
            if (fullScreen)
              Expanded(
                child: ColoredBox(
                  color: colors.surface,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: content,
                  ),
                ),
              )
            else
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
            if (!fullScreen ||
                _entry.serverOnly ||
                _entry.bill != null ||
                sale != null) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: DialogActionBar(
                  children: [
                    if (_entry.serverOnly && !widget.readOnly)
                      _pendingBillControl(banner: false),
                    if (_entry.bill != null && !widget.readOnly) ...[
                      Obx(
                        () => TextButton(
                          onPressed: _service.canVoidBills ? _voidBill : null,
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .error,
                          ),
                          child: Text('sale_void_bill'.tr),
                        ),
                      ),
                      FilledButton(
                        onPressed: _opening ? null : _resume,
                        child: Text('sales_resume'.tr),
                      ),
                    ],
                    if (_entry.serverOnly)
                      FutureBuilder<Json>(
                        future: _server,
                        builder: (_, result) {
                          final paid = result.data;
                          if (paid == null ||
                              paid['id'] != _entry.id ||
                              paid['status'] != 'paid') {
                            return const SizedBox.shrink();
                          }
                          return _paidSaleActions(
                            fullScreen: fullScreen,
                            hosted: paid,
                          );
                        },
                      ),
                    if (sale != null) _paidSaleActions(fullScreen: fullScreen),
                    if (!fullScreen)
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text('close'.tr),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pendingBillControl({required bool banner}) => FutureBuilder<Json>(
    future: _server,
    builder: (_, result) {
      final bill = result.data;
      if (result.connectionState != ConnectionState.done ||
          bill == null ||
          bill['id'] != _entry.id ||
          !const {
            'open',
            'submitted',
            'bill_requested',
          }.contains(bill['status'])) {
        return const SizedBox.shrink();
      }
      if (!banner) {
        return FilledButton.icon(
          onPressed:
              _opening ||
                  !widget.isCurrent() ||
                  _service.hostedBillBlocker(bill) != null
              ? null
              : _openServerSale,
          icon: const Icon(Icons.point_of_sale_outlined),
          label: Text('open_bill_in_sales'.tr),
        );
      }
      final colors = ColorScheme.fromSeed(
        seedColor: const Color(0xff2459ab),
        brightness: Theme.of(context).brightness,
      );
      return Semantics(
        liveRegion: true,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.primary.withValues(alpha: .45)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 22,
                color: colors.onPrimaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  (_service.hostedBillBlocker(bill) ??
                          (bill['status'] == 'bill_requested'
                              ? 'server_bill_printed_notice'
                              : 'server_bill_resume_reason'))
                      .tr,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget _header(Json data) {
    final tender = historyObject(data['receipt']);
    final status = !_entry.serverOnly
        ? _entry.status
        : switch (data['status']) {
            'open' => SaleHistoryStatus.hold,
            'submitted' => SaleHistoryStatus.submitted,
            'bill_requested' => SaleHistoryStatus.billRequested,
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
    final businessName =
        (tender['business_name'] ??
                business['name'] ??
                _service.business['name'] ??
                'ePOS')
            .toString();
    if (usesFullScreenDetail(context)) {
      final theme = Theme.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(businessName, style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            salesActivityLabel(context, _entry.activity, widget.timeZone),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          _detailRow('sales_status'.tr, labels.join(' · ')),
          _detailRow(
            'bill_preview_bill_to'.tr,
            customer ?? 'default_customer'.tr,
          ),
          if (operatorName != null)
            _detailRow('bill_preview_cashier'.tr, operatorName),
          _detailRow(context.seatingText('table'), table ?? 'counter'.tr),
          if (cover is int && cover > 0) _detailRow('guest_cover'.tr, '$cover'),
        ],
      );
    }
    final issuer = _SaleInfoGroup(
      title: businessName,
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
    final currencyRounding = (data['currency_rounding_minor'] as int?) ?? 0;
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

    final compact = usesFullScreenDetail(context);
    final itemRows = <Widget>[];
    final catalogUnits = {
      for (final product in jsonRows(_service.catalog['products']))
        product['id']: product['unit'],
    };
    Json detailLine(Json saved) {
      if (saved['product'] is! Map) {
        return {
          ...saved,
          'unit': saved['unit'] ?? catalogUnits[saved['product_id']],
        };
      }
      final cart = CartLine.fromHeldSnapshot(saved);
      return {
        ...cart.quote(historyObject(config)),
        'product_name': cart.saleProductName,
        'unit': cart.product['unit'],
        'portion_name': cart.portion == null
            ? null
            : catalogLabel(cart.portion!, language: language),
        'modifiers': cart.ticketModifiers,
      };
    }

    final items = groupSaleItems([
      for (final saved in lines) detailLine(saved),
      for (final saved in jsonRows(data['voided_lines']))
        {...detailLine(saved), 'status': 'void'},
    ], language: language);
    for (final line in items) {
      final voided = line['status'] == 'void';
      final name = saleItemDisplayName(line, language) ?? '—';
      final details = {
        for (final field in ['unit', 'portion_name'])
          if (line[field] is String &&
              (line[field] as String).trim().isNotEmpty)
            (line[field] as String).trim(),
      };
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
      final modifiers = ticketModifierText(line['modifiers'], language);
      for (final field in const [
        'subtotal_minor',
        'discount_minor',
        'tax_minor',
        'tax_1_amount',
        'tax_2_amount',
        'tax_3_amount',
      ]) {
        if (line[field] case final int amount when !voided) {
          totals.update(field, (sum) => sum + amount, ifAbsent: () => amount);
        }
      }
      final notes = [
        if (modifiers.isNotEmpty) modifiers,
        if (note != null && note.isNotEmpty) note,
        if (line['is_free'] == true || freeReason != null)
          ['cart_free'.tr, ?freeReason].join(' · '),
        if (discountDetails.isNotEmpty)
          ['cart_discount'.tr, ...discountDetails].join(' · '),
        ?voidReason,
      ];
      final quantity = '${line['quantity'] ?? '—'}';
      final price = line['unit_price_minor'] is int
          ? (line['unit_price_minor'] as int).toMinorCurrency(currency)
          : '—';
      final discount = line['discount_minor'] is int
          ? (line['discount_minor'] as int).toMinorCurrency(currency)
          : '—';
      final amount = voided
          ? 'sales_void'.tr
          : line['total_minor'] is int
          ? (line['total_minor'] as int).toMinorCurrency(currency)
          : '—';
      itemRows.add(
        compact
            ? _CompactSaleItem(
                name: name.toString(),
                amount: amount,
                voided: voided,
                pricing: ['$quantity × $price', ...details].join(' · '),
                notes: [
                  ...notes,
                  if ((line['discount_minor'] as int? ?? 0) != 0 &&
                      line['discount_bps'] == null)
                    '${'cart_discount'.tr} · $discount',
                ],
              )
            : _SaleItemRow(
                number: '${line['line_number']}',
                description: [
                  [name, ...details].join(' · '),
                  ...notes,
                ].join('\n'),
                quantity: quantity,
                price: price,
                discount: discount,
                voided: voided,
                amount: amount,
              ),
      );
    }
    final savedBillTotals = historyObject(data['bill_totals']);
    final settlement = decodeHistoryObject(_entry.sale?.settlement);
    final savedConfig = historyObject(config);
    final legacyTax = legacyTaxSettings(savedConfig);
    final taxLabel = 'receipt_tax'.tr;
    final taxLines = saleTaxLines(
      {
        'tax_rule':
            data['tax_rule'] ??
            settlement['tax_rule'] ??
            defaultTaxRule(savedConfig),
        for (final key in ['tax_mode', 'tax_rate_bps'])
          key: data[key] ?? receipt[key] ?? settlement[key] ?? legacyTax[key],
        for (final key in [
          'tax_minor',
          'tax_1_amount',
          'tax_2_amount',
          'tax_3_amount',
        ])
          key:
              savedBillTotals[key] ??
              data[key] ??
              settlement[key] ??
              totals[key],
      },
      taxLabel: taxLabel,
      unitemizedLabel: taxLabel,
      labelWithRate: (label, percent) => '$label ($percent%)',
    );
    final names = historyObject(receipt['payment_type_names']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(data),
        BookingSaleReference(
          bookingId: data['booking_id'] as String?,
          booking: data['booking'],
          loadSale: _booking,
        ),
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
        if (compact) ...itemRows else _SaleItems(children: itemRows),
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
                for (final tax in taxLines)
                  _detailRow(
                    tax['label'] as String,
                    (tax['amount_minor'] as int).toMinorCurrency(currency),
                  ),
                if (tip != 0 || currencyRounding != 0) ...[
                  _detailRow(
                    'payment_bill_total'.tr,
                    total.toMinorCurrency(currency),
                  ),
                  if (tip != 0)
                    _detailRow('payment_tip'.tr, tip.toMinorCurrency(currency)),
                  if (currencyRounding != 0)
                    _detailRow(
                      'currency_rounding'.tr,
                      currencyRounding.toMinorCurrency(currency),
                    ),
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
                    (total + tip + currencyRounding).toMinorCurrency(currency),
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
        if (_entry.sync?.lastError case final error?
            when error != 'SELECTION_CHANGED')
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
          Flexible(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Text(value, textAlign: TextAlign.end, style: style),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactSaleItem extends StatelessWidget {
  const _CompactSaleItem({
    required this.name,
    required this.amount,
    required this.voided,
    required this.pricing,
    required this.notes,
  });
  final String name, amount, pricing;
  final bool voided;
  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Text(name, style: theme.textTheme.titleSmall),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.topEnd,
                child: Text(
                  amount,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: voided ? theme.colorScheme.error : null,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          pricing,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        for (final note in notes) Text(note, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        const Divider(height: 1),
      ],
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
                  text: '${context.seatingText(label)}: ',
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
