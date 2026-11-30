import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../core/sale_reference.dart';
import '../../../global.dart';
import '../../../core/sale_item_grouping.dart';
import '../../../shared/note_dialog_widget.dart';
import '../sale_screen.dart';

import 'package:uuid/uuid.dart';

import '../sale_controller.dart';
import 'cart_line.dart';
import '../../printing/templates/pos_receipt.dart';
import 'sale_service.dart';
import 'widgets/payment_dialog.dart';

/// Checkout for an existing online order using the server's saved prices and revision.
class ServerBillSaleScreen extends StatefulWidget {
  const ServerBillSaleScreen({
    super.key,
    required this.sales,
    required this.id,
    required this.operatorId,
    required this.isCurrent,
    required this.load,
    this.initialBill,
    this.onOrderUpdated,
  });
  final SaleService sales;
  final String id;
  final String operatorId;
  final bool Function() isCurrent;
  final Future<Json> Function() load;
  final Json? initialBill;
  final VoidCallback? onOrderUpdated;

  @override
  State<ServerBillSaleScreen> createState() => _ServerBillSaleScreenState();
}

class _ServerBillSaleScreenState extends State<ServerBillSaleScreen> {
  late Future<Json> _read = widget.initialBill == null
      ? widget.load()
      : Future.value(widget.initialBill!);
  bool _paying = false;
  String? _error;

  bool get _current =>
      widget.sales.operator.value?.id == widget.operatorId &&
      widget.isCurrent();

  void _refresh() => setState(() {
    _error = null;
    _read = _reload();
  });

  final _draft = <CartLine>[];
  final _voids = <String, CartLine>{};
  int? _voidRevision;
  bool get _hasEdits => _draft.isNotEmpty || _voids.isNotEmpty;
  bool _choosing = false;
  String? _submittedSession;
  bool _confirmingExit = false;

  Future<void> _selectProduct(Json bill, Json product) async {
    if (_choosing || _paying || !_current) return;
    if (!widget.sales.canAddServerItem(bill)) {
      setState(() => _error = _editBlocker(bill));
      return;
    }
    _choosing = true;
    try {
      final line =
          product['is_open_product'] == true ||
              jsonRows(product['portions']).isNotEmpty ||
              jsonRows(product['modifier_groups']).isNotEmpty
          ? await Get.find<SaleController>().chooseOptions(
              context,
              product,
              null,
            )
          : CartLine(product);
      if (mounted &&
          _current &&
          line != null &&
          widget.sales.canAddServerItem(bill)) {
        setState(() {
          _draft.add(line);
          _error = null;
        });
      }
    } finally {
      _choosing = false;
    }
  }

  String _editBlocker(Json bill) {
    if (!widget.sales.canContinueServerOrder(bill)) {
      return widget.sales.serverOrderDetailsReason(bill);
    }
    return bill['status'] == 'bill_requested'
        ? 'BILL_REQUESTED'
        : 'SERVER_UPGRADE_REQUIRED';
  }

  Future<void> _quantity(int index) async {
    final line = _draft[index];
    final n = await app.input_number(
      title: line.name(Get.locale?.languageCode ?? 'km'),
      label: 'cart_qty'.tr,
      min: 0.001,
      max: 999,
      isFloat: true,
      decimalPlaces: 3,
      value: line.quantity,
    );
    if (mounted && _current && n != null) {
      setState(() => _draft[index] = line.withQuantity(n));
    }
  }

  Future<void> _lineNote(int index) => NoteDialogWidget.edit(
    context,
    database: widget.sales.database,
    noteKey: _draft[index].product['id'] as String,
    title: 'cart_note'.tr,
    initial: _draft[index].note,
    apply: (note) {
      if (!mounted || !_current) return false;
      final line = _draft[index];
      setState(
        () => _draft[index] = line.withLineEdits({
          ...line.lineEdits,
          'note': note,
        }),
      );
      return true;
    },
  );

  bool _hasOptions(Json product) =>
      product['is_open_product'] == true ||
      jsonRows(product['portions']).isNotEmpty ||
      jsonRows(product['modifier_groups']).isNotEmpty;

  Future<void> _editOptions(int index) async {
    final line = _draft[index];
    final next = await Get.find<SaleController>().chooseOptions(
      context,
      line.product,
      line,
    );
    if (mounted && _current && next != null) {
      setState(() => _draft[index] = widget.sales.withOptions(line, next));
    }
  }

  Future<void> _removeSaved(Json bill, Json row) async {
    final key = row['line_key'];
    if (_paying ||
        !_current ||
        key is! String ||
        !widget.sales.canVoidServerItems(bill)) {
      return;
    }
    if (_voids.containsKey(key)) {
      setState(() => _voids.remove(key));
      return;
    }
    await NoteDialogWidget.edit(
      context,
      database: widget.sales.database,
      noteKey: 'delete_item_reason',
      title: 'cart_delete_item'.tr,
      requireReason: true,
      initial: null,
      apply: (reason) {
        if (!mounted ||
            !_current ||
            reason.trim().isEmpty ||
            !widget.sales.canVoidServerItems(bill)) {
          return false;
        }
        if (reason.trim().length > 250) {
          setState(() => _error = 'INVALID_VOID_REASON');
          return false;
        }
        final product = jsonRows(widget.sales.catalog['products'])
            .where((p) => p['id'] == row['product_id'])
            .firstOrNull;
        setState(() {
          _voidRevision = bill['revision'] as int;
          _voids[key] = CartLine(
            {
              ...?product,
              'id': row['product_id'],
              'code': row['product_code'],
              'name':
                  row['product_name'] ??
                  row['product_code'] ??
                  row['product_id'],
            },
            portion: row['portion_name'] == null
                ? null
                : {'label': row['portion_name']},
            quantity: row['quantity'] as num,
            note: row['note'] as String?,
            modifiers: jsonRows(row['modifiers']),
            order: {
              'status': 'void',
              'line_key': key,
              'void_reason': reason.trim(),
            },
          );
        });
        return true;
      },
    );
  }

  Future<Json> _reload() async {
    final latest = await widget.load();
    if (mounted && _current && _submittedSession != null) {
      if (latest['receipt']?['last_item_edit_id'] == _submittedSession ||
          jsonRows(latest['lines'])
              .any((row) => row['order_session'] == _submittedSession)) {
        _draft.clear();
        _voids.clear();
        widget.onOrderUpdated?.call();
      }
      _submittedSession = null;
    }
    if (_voids.isNotEmpty && latest['revision'] != _voidRevision) {
      _voids.clear();
      _error = 'BILL_CHANGED';
    }
    return latest;
  }

  Future<void> _submit(Json bill) async {
    if (_paying ||
        !_current ||
        !_hasEdits ||
        !widget.sales.canAddServerItem(bill)) {
      return;
    }
    setState(() {
      _paying = true;
      _error = null;
    });
    try {
      final session = const Uuid().v4();
      _submittedSession = session;
      final updated = await widget.sales.saveServerItems(
        bill,
        List.of(_draft),
        _voids.values.toList(),
        widget.operatorId,
        session,
      );
      if (!mounted || !_current) return;
      setState(() {
        _draft.clear();
        _voids.clear();
        _submittedSession = null;
        _read = Future.value(updated);
      });
      widget.onOrderUpdated?.call();
      await widget.sales.register.refreshRegister();
    } catch (error) {
      if (mounted && _current) _reloadAfterError(error);
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  void _reloadAfterError(Object error) => setState(() {
    _error = switch (error) {
      FormatException(:final message) => message,
      PosApiError(:final code) => code,
      _ => 'sales_details_unavailable',
    };
    _read = _reload();
  });

  Future<void> _leave() async {
    if (_paying || _confirmingExit || !mounted) return;
    _confirmingExit = true;
    try {
      if (_hasEdits && !await app.onConfirm('server_bill_discard_edits'.tr)) {
        return;
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      _confirmingExit = false;
    }
  }

  Future<void> _pay(Json bill) async {
    final sales = widget.sales;
    if (_paying ||
        !_current ||
        sales.serverPaymentBlocker(
              bill,
              requireOpeningShift: widget.initialBill != null,
            ) !=
            null) {
      return;
    }
    final operating = sales.operatingContext;
    final customerId = bill['customer_id'] as String?;
    setState(() {
      _paying = true;
      _error = null;
    });
    try {
      final selection = await showDialog<PaymentSelection>(
        context: context,
        builder: (_) => PaymentDialog(
          total: bill['total_minor'] as int,
          currency: bill['currency'] as String,
          rate: bill['secondary_exchange_rate'].toString(),
          types: sales.quotePaymentTypes,
          defaultType: sales.config['default_payment_type_id'] as String?,
          tipsEnabled: sales.supportsSaleTips,
          receiptTemplates: PosReceiptSettings.templates(sales.config),
          customer:
              sales.customerDirectory.byId(customerId) ??
              (customerId == null
                  ? null
                  : {'id': customerId, 'name': bill['customer_name']}),
        ),
      );
      if (selection == null || !mounted || !_current) return;
      await sales.settleServerBill(
        bill,
        payments: selection.entries,
        tip: selection.tip,
        expectedContext: operating,
        operatorId: widget.operatorId,
        requireOpeningShift: widget.initialBill != null,
        printReceipt: selection.printReceipt,
        receiptTemplate: selection.receiptTemplate,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted && _current) {
        _reloadAfterError(error);
      }
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Widget _orderPanel(Json bill) {
    final currency = bill['currency'] as String;
    final language = widget.sales.screenSettings.value.languageCode(
      Get.locale?.languageCode ?? 'km',
    );
    final editable = widget.sales.canAddServerItem(bill);
    final paymentBlocker = widget.sales.serverPaymentBlocker(
      bill,
      requireOpeningShift: widget.initialBill != null,
    );
    final rows = jsonRows(bill['lines']);
    final busy = _paying;
    final reference = displaySaleReference(widget.id, bill['document_number']);
    final notice = _error ?? (!editable ? _editBlocker(bill) : paymentBlocker);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.receipt_long_outlined),
          title: Text(reference),
          subtitle: Text(
            [
              bill['customer_name'],
              bill['table_label'] ?? bill['table_code'],
            ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
          ),
          trailing: IconButton(
            onPressed: busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: 'refresh'.tr,
          ),
        ),
        if (bill['note'] case final String note when note.isNotEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(note)),
        Expanded(
          child: ListView(
            children: [
              for (final line in rows)
                Card(
                  child: ListTile(
                    title: Text(
                      [
                            saleItemDisplayName(line, language),
                            line['portion_name'],
                          ]
                          .whereType<String>()
                          .where((s) => s.isNotEmpty)
                          .join(' - '),
                      style: _voids.containsKey(line['line_key'])
                          ? const TextStyle(
                              decoration: TextDecoration.lineThrough,
                            )
                          : null,
                    ),
                    subtitle: Text(
                      [
                        '${line['quantity']} × ${(line['unit_price_minor'] as int).toMinorCurrency(currency)}',
                        ticketModifierText(line['modifiers'], language),
                        line['note'],
                      ].whereType<String>().where((s) => s.isNotEmpty).join('\n'),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          (line['total_minor'] as int).toMinorCurrency(
                            currency,
                          ),
                        ),
                        if (widget.sales.canVoidServerItems(bill) &&
                            line['line_key'] is String)
                          IconButton(
                            onPressed: busy
                                ? null
                                : () => _removeSaved(bill, line),
                            tooltip:
                                (_voids.containsKey(line['line_key'])
                                        ? 'undo'
                                        : 'cart_delete_item')
                                    .tr,
                            icon: Icon(
                              _voids.containsKey(line['line_key'])
                                  ? Icons.undo
                                  : Icons.delete_outline,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              for (final (index, line) in _draft.indexed)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.add_shopping_cart_outlined),
                    title: Text(
                      [
                        line.name(language),
                        line.portion?['label'],
                      ].whereType<String>().join(' - '),
                    ),
                    subtitle: Text(
                      [
                        "${'cart_new_line'.tr} · ${line.quantity} × ${line.unit.toMinorCurrency(currency)}",
                        ticketModifierText(line.ticketModifiers, language),
                        line.note,
                      ].whereType<String>().where((s) => s.isNotEmpty).join('\n'),
                    ),
                    onTap: busy ? null : () => _quantity(index),
                    trailing: PopupMenuButton<String>(
                      enabled: !busy,
                      onSelected: (action) {
                        if (action == 'cart_qty') {
                          _quantity(index);
                        } else if (action == 'cart_note') {
                          _lineNote(index);
                        } else if (action == 'cart_edit_options') {
                          _editOptions(index);
                        } else {
                          setState(() => _draft.removeAt(index));
                        }
                      },
                      itemBuilder: (_) => [
                        for (final key in [
                          'cart_qty',
                          'cart_note',
                          if (_hasOptions(line.product)) 'cart_edit_options',
                          'cart_delete_item',
                        ])
                          PopupMenuItem(value: key, child: Text(key.tr)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(notice.tr),
          ),
        ListTile(
          title: Text(
            (_hasEdits ? 'server_bill_saved_total' : 'payment_bill_total').tr,
          ),
          trailing: Text(
            (bill['total_minor'] as int).toMinorCurrency(currency),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (_hasEdits)
          FilledButton.icon(
            onPressed: busy || !editable ? null : () => _submit(bill),
            icon: const Icon(Icons.send_outlined),
            label: Text(
              "${'exit_submit_order'.tr} (${_draft.length + _voids.length})",
            ),
          )
        else
          FilledButton.icon(
            onPressed: busy || paymentBlocker != null ? null : () => _pay(bill),
            icon: const Icon(Icons.payments_outlined),
            label: Text('pay'.tr),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_paying && !_hasEdits,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _leave();
    },
    child: FutureBuilder<Json>(
      future: _read,
      builder: (context, snapshot) {
        Widget frame(Widget body, {Widget? search, Widget? trailing}) =>
            Scaffold(
              appBar: AppBar(
                leading: BackButton(onPressed: _leave),
                title: search ?? Text('sell'.tr),
              ),
              body: SafeArea(child: body),
            );
        if (snapshot.connectionState != ConnectionState.done) {
          return frame(const Center(child: CircularProgressIndicator()));
        }
        final bill = snapshot.data;
        return Obx(() {
          if (!_current || bill == null || bill['id'] != widget.id) {
            return frame(
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text((_error ?? 'sales_details_unavailable').tr),
                    if (_current)
                      TextButton(onPressed: _refresh, child: Text('retry'.tr)),
                  ],
                ),
              ),
            );
          }
          final quantities = <String, num>{};
          for (final line in jsonRows(bill['lines'])) {
            if (_voids.containsKey(line['line_key'])) continue;
            final id = line['product_id'] as String;
            quantities[id] = (quantities[id] ?? 0) + (line['quantity'] as num);
          }
          for (final line in _draft) {
            final id = line.product['id'] as String;
            quantities[id] = (quantities[id] ?? 0) + line.quantity;
          }
          return SaleScreen.order(
            layout: frame,
            orderPanel: _orderPanel(bill),
            orderQuantities: quantities,
            onProductSelected: (product) => _selectProduct(bill, product),
          );
        });
      },
    ),
  );
}
