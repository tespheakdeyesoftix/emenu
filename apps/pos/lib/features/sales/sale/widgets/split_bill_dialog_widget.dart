import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../core/pricing.dart';
import '../../../../core/register_database.dart';
import '../../../../global.dart';
import '../../../../helpers/helper.dart';
import '../cart_line.dart';
import '../sale_history_entry.dart' show displaySaleReference;
import '../split_bill.dart';
import 'cart_summary.dart';

String _billTitle(int index) => index == 0
    ? 'split_original_bill'.tr
    : 'split_bill_number'.trParams({'number': '${index + 1}'});

String _quantity(int units) => normalizedQuantity(units / 1000).toString();

class SplitBillDialogWidget extends StatefulWidget {
  const SplitBillDialogWidget({
    super.key,
    required this.lines,
    required this.config,
    required this.discount,
    required this.currency,
    required this.originalTotal,
    this.isRepeatSplit = false,
    this.guestCover,
    this.table,
    this.customer,
    this.tableBills = const [],
    this.readOnlyBills = const [],
    this.onReviewGroup,
    this.onRequestBill,
  });

  final List<CartLine> lines;
  final Json config;
  final BillDiscount? discount;
  final String currency;
  final int originalTotal;
  final bool isRepeatSplit;
  final int? guestCover;
  final String? table, customer;
  final List<HeldBill> tableBills, readOnlyBills;
  final VoidCallback? onReviewGroup;
  final VoidCallback? onRequestBill;

  @override
  State<SplitBillDialogWidget> createState() => _SplitBillDialogWidgetState();
}

class _DraftBill {
  _DraftBill(this.quantities);

  final key = GlobalKey();
  final List<int> quantities;
  final selection = <int, int>{};

  bool get hasItems => quantities.any((units) => units > 0);
}

enum _SelectionAction { quantity, all, divide }

class _SplitBillDialogWidgetState extends State<SplitBillDialogWidget> {
  late final _tableSources = [
    for (final bill in widget.tableBills)
      tableSplitSource(jsonObjectFromString(bill.payload)),
  ];
  late final _lines = _tableSources.isEmpty
      ? widget.lines
      : _tableSources.expand((source) => source.lines).toList();
  late final _bills = _initialBills();
  _DraftBill get _original => _bills.first;
  bool get _isTableSplit => _tableSources.isNotEmpty;

  List<_DraftBill> _initialBills() {
    if (!_isTableSplit) {
      return [
        _DraftBill([
          for (final line in _lines) splitQuantityUnits(line.quantity),
        ]),
        _emptyBill(),
      ];
    }
    var offset = 0;
    return _tableSources.map((source) {
      final bill = _emptyBill();
      for (final line in source.lines) {
        bill.quantities[offset++] = splitQuantityUnits(line.quantity);
      }
      return bill;
    }).toList();
  }

  _DraftBill _emptyBill() => _DraftBill(List.filled(_lines.length, 0));

  bool _canDeleteBill(_DraftBill bill) {
    final index = _bills.indexOf(bill);
    return index > 0 && index >= widget.tableBills.length;
  }

  Future<void> _deleteBill(_DraftBill bill) async {
    if (!_canDeleteBill(bill)) return;
    final confirmed = await app.onConfirm(
      'split_delete_bill_confirm'.trParams({
        'bill': _draftTitle(_bills.indexOf(bill)),
      }),
    );
    if (!mounted || !confirmed || !_canDeleteBill(bill)) return;
    setState(() {
      for (var line = 0; line < bill.quantities.length; line++) {
        _original.quantities[line] += bill.quantities[line];
      }
      _original.selection.clear();
      _bills.remove(bill);
    });
  }

  String _draftTitle(int index) =>
      index == 0 && (widget.isRepeatSplit || _isTableSplit)
      ? 'split_current_bill'.tr
      : _billTitle(index);

  void _selectQuantity(_DraftBill bill, int line, int units) {
    setState(() {
      if (units == 0) {
        bill.selection.remove(line);
      } else {
        bill.selection[line] = units;
      }
    });
  }

  void _cycleQuantity(_DraftBill bill, int line) {
    final selected = bill.selection[line] ?? 0;
    final available = bill.quantities[line];
    _selectQuantity(
      bill,
      line,
      selected == available ? 0 : (selected + 1000).clamp(0, available),
    );
  }

  Future<void> _editSelection(_DraftBill bill, int line) async {
    final quantity = await app.input_number(
      title: 'split_select_quantity'.tr,
      isFloat: true,
      decimalPlaces: 3,
      value: (bill.selection[line] ?? 0) / 1000,
      min: 0,
      max: bill.quantities[line] / 1000,
    );
    if (mounted && quantity != null && _bills.contains(bill)) {
      _selectQuantity(bill, line, splitQuantityUnits(quantity));
    }
  }

  void _receiveItems(_DraftBill destination) {
    for (final source in _bills) {
      if (!identical(source, destination)) {
        for (final entry in source.selection.entries) {
          source.quantities[entry.key] -= entry.value;
          destination.quantities[entry.key] += entry.value;
        }
      }
      source.selection.clear();
    }
  }

  void _divideLine(int line) {
    final units = splitQuantityUnits(_lines[line].quantity);
    final step = units % 1000 == 0 ? 1000 : 1;
    final count = units ~/ step;
    setState(() {
      for (final (index, bill) in _bills.indexed) {
        final share =
            count ~/ _bills.length + (index < count % _bills.length ? 1 : 0);
        bill.quantities[line] = share * step;
        bill.selection.remove(line);
      }
    });
  }

  void _addBills(
    int count, {
    required bool showBill,
    bool receiveSelection = false,
  }) {
    final added = List.generate(count, (_) => _emptyBill());
    setState(() {
      _bills.addAll(added);
      if (receiveSelection) _receiveItems(added.first);
    });
    if (showBill) _reveal(added.first.key);
  }

  Future<void> _addMultiple({required bool showBill}) async {
    final limit = maxSplitBills - _bills.length;
    final count = await app.input_number(
      title: 'split_add_bills'.tr,
      value: limit < 2 ? 1 : 2,
      min: 1,
      max: limit,
    );
    if (mounted && count != null) {
      _addBills(count.toInt(), showBill: showBill);
    }
  }

  void _reveal(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = key.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _draftCard(int index, _DraftBill bill, SplitBillPart? preview) {
    final isOriginal = identical(bill, _original);
    final existing = index < widget.tableBills.length
        ? widget.tableBills[index]
        : null;
    final saved = existing == null
        ? null
        : jsonObjectFromString(existing.payload);
    final customer = saved?['customer_name'] as String?;
    final config = index < _tableSources.length
        ? _tableSources[index].config
        : widget.config;
    final canReceive = _bills.any(
      (source) => !identical(source, bill) && source.selection.isNotEmpty,
    );
    return _BillCard(
      key: bill.key,
      title: _draftTitle(index),
      subtitle: existing == null
          ? null
          : [
              displaySaleReference(existing.id, saved?['document_number']),
              if (customer != null && customer.isNotEmpty) customer,
            ].join(' · '),
      amount: preview?.totals.total.toMinorCurrency(widget.currency),
      emptyMessage: isOriginal
          ? 'split_keep_original'.tr
          : existing == null
          ? 'split_empty_bill'.tr
          : 'split_bill_closes'.tr,
      summary: preview == null
          ? null
          : CartSummary(
              amounts: preview.totals,
              taxRule: defaultTaxRule(config),
              currency: widget.currency,
              needsDiscountReview: false,
              billDiscount: preview.discount,
              billDiscountAmount: preview.billDiscount,
            ),
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_canDeleteBill(bill))
            IconButton(
              tooltip: 'split_delete_bill'.tr,
              onPressed: () => _deleteBill(bill),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton.filled(
              tooltip: 'split_receive_items'.tr,
              onPressed: canReceive
                  ? () => setState(() => _receiveItems(bill))
                  : null,
              icon: const Icon(Icons.move_to_inbox_outlined, size: 20),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
      items: [
        for (final (line, units) in bill.quantities.indexed)
          if (units > 0)
            _BillItemRow(
              line: _lines[line],
              units: units,
              currency: widget.currency,
              selectedUnits: bill.selection[line] ?? 0,
              onTap: () => _cycleQuantity(bill, line),
              action: PopupMenuButton<_SelectionAction>(
                tooltip: 'split_item_options'.tr,
                icon: const Icon(Icons.more_vert, size: 19),
                onSelected: (action) {
                  switch (action) {
                    case _SelectionAction.quantity:
                      _editSelection(bill, line);
                    case _SelectionAction.all:
                      _selectQuantity(bill, line, units);
                    case _SelectionAction.divide:
                      _divideLine(line);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _SelectionAction.quantity,
                    child: Text('split_select_quantity'.tr),
                  ),
                  PopupMenuItem(
                    value: _SelectionAction.all,
                    child: Text('split_select_all'.tr),
                  ),
                  if (isOriginal && _bills.length > 2)
                    PopupMenuItem(
                      value: _SelectionAction.divide,
                      child: Text('split_divide_item'.tr),
                    ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _readOnlyCard(HeldBill bill) {
    final saved = jsonObjectFromString(bill.payload);
    final currency = saved['currency'] as String? ?? widget.currency;
    return _BillCard(
      title: displaySaleReference(bill.id, saved['document_number']),
      subtitle: 'split_bill_read_only'.tr,
      amount: (saved['total_minor'] as int).toMinorCurrency(currency),
      items: [
        for (final line in CartLine.billLines(saved))
          _BillItemRow(
            line: line,
            units: splitQuantityUnits(line.quantity),
            currency: currency,
          ),
      ],
    );
  }

  Future<void> _save(
    List<List<int>> quantities, {
    bool requestBill = false,
  }) async {
    if (!_original.hasItems) return;
    if (requestBill && widget.onRequestBill == null) return;
    final closesBills =
        _isTableSplit &&
        quantities
            .take(_tableSources.length)
            .any((row) => row.every((units) => units == 0));
    if (closesBills && !await app.onConfirm('split_close_bills_confirm'.tr))
      return;
    if (!mounted) return;
    if (requestBill) widget.onRequestBill!();
    Navigator.pop(context, quantities);
  }

  Widget _toolbar({required bool wide, required int selectedUnits}) {
    final atLimit = _bills.length == maxSplitBills;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.tonalIcon(
            onPressed: atLimit
                ? null
                : () => _addBills(
                    1,
                    showBill: wide || selectedUnits > 0,
                    receiveSelection: selectedUnits > 0,
                  ),
            icon: const Icon(Icons.add_rounded),
            label: Text('split_add_bill'.tr),
          ),
          IconButton.outlined(
            onPressed: atLimit ? null : () => _addMultiple(showBill: wide),
            tooltip: 'split_add_bills'.tr,
            icon: const Icon(Icons.playlist_add_rounded),
          ),
          DropdownButton<_DraftBill>(
            hint: Text('split_go_to_bill'.tr),
            items: [
              for (final (index, bill) in _bills.indexed)
                DropdownMenuItem(value: bill, child: Text(_draftTitle(index))),
            ],
            onChanged: (bill) {
              if (bill != null) _reveal(bill.key);
            },
          ),
          if (selectedUnits > 0) ...[
            Text(
              'split_quantity_selected'.trParams({
                'count': _quantity(selectedUnits),
              }),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            IconButton(
              tooltip: 'split_clear_selection'.tr,
              onPressed: () => setState(() {
                for (final bill in _bills) {
                  bill.selection.clear();
                }
              }),
              icon: const Icon(Icons.clear_rounded, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          ] else
            Text('split_select_instruction'.tr),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeBills = _bills.where((bill) => bill.hasItems).toList();
    final hasRemainder = _original.hasItems;
    final hasTableChanges =
        _isTableSplit &&
        _bills.indexed.any((entry) {
          final (index, bill) = entry;
          return index >= _tableSources.length
              ? bill.hasItems
              : !tableSplitUnchanged(index, bill.quantities, _tableSources);
        });
    final selectedUnits = _bills
        .expand((bill) => bill.selection.values)
        .fold<int>(0, (sum, units) => sum + units);
    final destinations = [
      for (final (index, bill) in _bills.indexed)
        if (index < _tableSources.length || bill.hasItems) bill,
    ];
    final quantities = [for (final bill in destinations) bill.quantities];
    final hasTooManyLines =
        _isTableSplit &&
        quantities.any((row) => row.where((units) => units > 0).length > 60);
    final canSave =
        hasRemainder &&
        (_isTableSplit
            ? hasTableChanges && !hasTooManyLines
            : activeBills.length > 1);
    final previews = <_DraftBill, SplitBillPart>{};
    if (_isTableSplit) {
      final parts = priceTableSplit(_tableSources, quantities, 'preview');
      for (final (index, part) in parts.indexed) {
        if (part != null) previews[destinations[index]] = part;
      }
    } else if (activeBills.length > 1) {
      final parts = priceSplitBill(
        widget.lines,
        quantities,
        widget.config,
        widget.discount,
        widget.originalTotal,
        widget.guestCover,
      );
      for (final (index, bill) in activeBills.indexed) {
        previews[bill] = parts[index];
      }
    } else if (activeBills.isNotEmpty) {
      final amounts = CartLine.billTotals(
        widget.lines,
        widget.config,
        widget.discount,
      );
      previews[activeBills.single] = (
        lines: widget.lines,
        discount: widget.discount,
        totals: amounts.totals,
        billDiscount: amounts.billDiscount,
        guests: widget.guestCover,
      );
    }
    final metadata = [
      widget.table,
      widget.customer,
    ].nonNulls.where((text) => text.isNotEmpty);
    final originalCard = _draftCard(0, _original, previews[_original]);
    final cards = [
      for (var index = 1; index < _bills.length; index++)
        if (index < widget.tableBills.length)
          _draftCard(index, _bills[index], previews[_bills[index]]),
      for (final bill in widget.readOnlyBills) _readOnlyCard(bill),
      for (var index = 1; index < _bills.length; index++)
        if (index >= widget.tableBills.length)
          _draftCard(index, _bills[index], previews[_bills[index]]),
    ];
    final total = _isTableSplit
        ? _tableSources.fold<int>(0, (amount, bill) => amount + bill.total)
        : widget.originalTotal;

    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('split_bill'.tr),
              if (metadata.isNotEmpty)
                Text(
                  metadata.join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
          leading: const CloseButton(),
          actions: [
            if (widget.onReviewGroup != null)
              IconButton(
                tooltip: 'split_bills'.tr,
                onPressed: canSave || hasTableChanges || selectedUnits > 0
                    ? null
                    : widget.onReviewGroup,
                icon: const Icon(Icons.receipt_long_outlined),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (_, bounds) {
              final wide = bounds.maxWidth >= 760;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _toolbar(wide: wide, selectedUnits: selectedUnits),
                  const Divider(height: 1),
                  Expanded(
                    child: ColoredBox(
                      color: theme.colorScheme.surfaceContainer,
                      child: wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: (bounds.maxWidth * .32).clamp(
                                    315.0,
                                    410.0,
                                  ),
                                  child: _BillBoard(cards: [originalCard]),
                                ),
                                const VerticalDivider(width: 1),
                                Expanded(child: _BillBoard(cards: cards)),
                              ],
                            )
                          : _BillBoard(cards: [originalCard, ...cards]),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          hasTooManyLines
                              ? 'SPLIT_LINE_LIMIT'.tr
                              : hasRemainder
                              ? '${'total'.tr} · ${total.toMinorCurrency(widget.currency)}'
                              : 'split_keep_original'.tr,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: hasRemainder
                                ? null
                                : theme.colorScheme.error,
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            OutlinedButton.icon(
                              onPressed:
                                  widget.onRequestBill != null &&
                                      hasRemainder &&
                                      !hasTooManyLines &&
                                      selectedUnits == 0
                                  ? () => _save(quantities, requestBill: true)
                                  : null,
                              icon: const Icon(Icons.print_outlined),
                              label: Text('split_save_print_bill'.tr),
                            ),
                            FilledButton(
                              onPressed: canSave && selectedUnits == 0
                                  ? () => _save(quantities)
                                  : null,
                              child: Text(
                                _isTableSplit
                                    ? 'split_save_changes'.tr
                                    : canSave
                                    ? 'split_save'.trParams({
                                        'count': '${quantities.length}',
                                      })
                                    : 'split_bill'.tr,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BillBoard extends StatefulWidget {
  const _BillBoard({required this.cards});

  final List<Widget> cards;

  @override
  State<_BillBoard> createState() => _BillBoardState();
}

class _BillBoardState extends State<_BillBoard> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, bounds) {
      const gap = 12.0;
      final width = bounds.maxWidth - gap * 2;
      final columns = ((width + gap) ~/ (292 + gap)).clamp(1, 4);
      final cardWidth = ((width - gap * (columns - 1)) / columns)
          .floorToDouble();
      return ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: Scrollbar(
          controller: _scroll,
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.all(gap),
            child: SizedBox(
              width: width,
              child: Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final card in widget.cards)
                    SizedBox(width: cardWidth, child: card),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _BillCard extends StatelessWidget {
  const _BillCard({
    super.key,
    required this.title,
    required this.items,
    this.amount,
    this.subtitle,
    this.selected = false,
    this.emptyMessage,
    this.onSelect,
    this.action,
    this.summary,
  });

  final String title;
  final String? amount, subtitle, emptyMessage;
  final bool selected;
  final VoidCallback? onSelect;
  final Widget? action, summary;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: selected
                ? colors.primaryContainer
                : colors.surfaceContainerLow,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: onSelect,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Row(
                        spacing: 8,
                        children: [
                          Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.receipt_long_outlined,
                            size: 18,
                            color: selected
                                ? colors.onPrimaryContainer
                                : colors.onSurfaceVariant,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title, style: theme.textTheme.titleSmall),
                                if (subtitle != null)
                                  Text(
                                    subtitle!,
                                    style: theme.textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ?action,
                if (onSelect != null && action == null)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.chevron_right_rounded, size: 18),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                emptyMessage ?? 'cart_empty'.tr,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final (index, item) in items.indexed) ...[
              if (index > 0)
                const Divider(height: 1, indent: 10, endIndent: 10),
              item,
            ],
          if (summary != null) ...[
            const Divider(height: 1),
            ExpansionTile(
              dense: true,
              tilePadding: const EdgeInsets.symmetric(horizontal: 12),
              title: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Text(
                      'bill_preview_summary'.tr,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  if (amount != null)
                    Text(amount!, style: theme.textTheme.titleSmall),
                ],
              ),
              shape: const Border(),
              children: [summary!],
            ),
          ],
          if (amount != null && summary == null) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Text('total'.tr, style: theme.textTheme.titleSmall),
                  ),
                  Text(amount!, style: theme.textTheme.titleSmall),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BillItemRow extends StatelessWidget {
  const _BillItemRow({
    required this.line,
    required this.units,
    required this.currency,
    this.selectedUnits = 0,
    this.onTap,
    this.action,
  });

  final CartLine line;
  final int units;
  final String currency;
  final int selectedUnits;
  final VoidCallback? onTap;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final code = (line.product['code'] as String?)?.trim();
    final name = line.name(Get.locale?.languageCode ?? 'km');
    final details = [
      if (line.isFree) 'cart_free'.tr else line.unit.toMinorCurrency(currency),
      if (line.portion case final portion?) catalogLabel(portion),
      ...line.modifiers.map(catalogLabel),
      ?line.note,
    ].where((detail) => detail.isNotEmpty).join(' · ');
    final selected = selectedUnits > 0;
    return Material(
      color: selected ? colors.primaryContainer : Colors.transparent,
      child: Semantics(
        selected: onTap == null ? null : selected,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        code == null || code.isEmpty ? name : '$code · $name',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        details,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected
                        ? colors.primary
                        : colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    child: Text(
                      selected
                          ? '${_quantity(selectedUnits)} / ${_quantity(units)}'
                          : '×${_quantity(units)}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: selected ? colors.onPrimary : colors.onSurface,
                      ),
                    ),
                  ),
                ),
                ?action,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum SplitGroupAction { open, split, restore }

typedef SplitGroupChoice = ({String? billId, SplitGroupAction action});

class SplitBillGroupDialogWidget extends StatelessWidget {
  const SplitBillGroupDialogWidget({
    super.key,
    required this.bills,
    required this.activeBillId,
    required this.canRestore,
    required this.canSplitAgain,
    required this.currency,
  });

  final List<HeldBill> bills;
  final String activeBillId, currency;
  final bool canRestore, canSplitAgain;

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    child: Scaffold(
      appBar: AppBar(
        title: Text('split_bills'.tr),
        leading: const CloseButton(),
      ),
      body: SafeArea(
        top: false,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainer,
          child: _BillBoard(
            cards: [
              for (final (index, bill) in bills.indexed)
                _savedBill(context, bill, index),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              if (!canRestore) Text('SPLIT_RESTORE_CHANGED'.tr),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.merge_type),
                onPressed: canRestore
                    ? () => Navigator.pop<SplitGroupChoice>(context, (
                        billId: null,
                        action: SplitGroupAction.restore,
                      ))
                    : null,
                label: Text('split_restore'.tr),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _savedBill(BuildContext context, HeldBill bill, int index) {
    final data = jsonObjectFromString(bill.payload);
    final lines = CartLine.billLines(data);
    final quote = jsonObject(data['quote_context'] ?? {});
    final profile = jsonObject(quote['profile'] ?? {});
    final config = jsonObject(profile['config'] ?? {});
    final discount = readBillDiscount(data['bill_discount']);
    final amounts = CartLine.billTotals(lines, config, discount);
    final customer = data['customer_name'] as String?;
    final table = data['table_label'] as String?;
    final canSplit =
        data['status'] == 'submitted' &&
        lines.isNotEmpty &&
        lines.every((line) => line.submitted) &&
        lines.fold<int>(
              0,
              (units, line) => units + splitQuantityUnits(line.quantity),
            ) >
            1;
    return _BillCard(
      key: ValueKey(bill.id),
      title: _billTitle(data['split_index'] as int? ?? index),
      subtitle: [
        displaySaleReference(bill.id, data['document_number']),
        if (table != null && table.isNotEmpty) table,
        if (customer != null && customer.isNotEmpty) customer,
      ].join(' · '),
      amount: (data['total_minor'] as int).toMinorCurrency(currency),
      selected: bill.id == activeBillId,
      onSelect: () => Navigator.pop<SplitGroupChoice>(context, (
        billId: bill.id,
        action: SplitGroupAction.open,
      )),
      action: canSplit
          ? IconButton(
              tooltip:
                  (canSplitAgain ? 'split_again' : 'SERVER_UPGRADE_REQUIRED')
                      .tr,
              onPressed: canSplitAgain
                  ? () => Navigator.pop<SplitGroupChoice>(context, (
                      billId: bill.id,
                      action: SplitGroupAction.split,
                    ))
                  : null,
              icon: const Icon(Icons.call_split_rounded, size: 20),
            )
          : null,
      summary: CartSummary(
        amounts: amounts.totals,
        taxRule: defaultTaxRule(config),
        currency: currency,
        needsDiscountReview: false,
        billDiscount: discount,
        billDiscountAmount: amounts.billDiscount,
      ),
      items: [
        for (final line in lines)
          _BillItemRow(
            line: line,
            units: splitQuantityUnits(line.quantity),
            currency: currency,
          ),
      ],
    );
  }
}
