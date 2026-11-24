import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../core/pricing.dart';
import '../../../../global.dart';
import '../../../../helpers/helper.dart';
import '../../../../shared/app_theme.dart';
import '../../../../shared/forms/app_text_field.dart';
import '../../../../shared/forms/number_pad.dart';
import '../../../../ui/shared_widgets.dart';

typedef PaymentSelection = ({List<Json> entries, int tip, bool printReceipt});
typedef _PaymentMethod = ({Json type, String currency});

enum _AmountSource { balance, typed }

class PaymentDialog extends StatefulWidget {
  const PaymentDialog({
    super.key,
    required this.total,
    required this.currency,
    required this.rate,
    required this.types,
    required this.defaultType,
    this.tipsEnabled = false,
  });

  final int total;
  final String currency;
  final String rate;
  final List<Json> types;
  final String? defaultType;
  final bool tipsEnabled;

  @override
  State<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<PaymentDialog> {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _entries = <Json>[];
  late final _methods = [
    for (final type in widget.types)
      for (final currency in paymentCurrencies(type).toSet())
        if (currency == 'USD' || currency == 'KHR')
          (type: type, currency: currency),
  ];
  _PaymentMethod? _method;
  _AmountSource _amountSource = _AmountSource.balance;
  String? _error;
  bool _confirming = false;
  int _tip = 0;

  String get _currency => _method?.currency ?? widget.currency;
  String get _secondary => widget.currency == 'USD' ? 'KHR' : 'USD';
  bool get _cash => _method?.type['kind'] == 'cash';
  int get _payable => widget.total + _tip;
  bool get _canEnter => _method != null && _payable > 0;
  bool get _canTip =>
      widget.tipsEnabled &&
      widget.total < maxPosAmount &&
      _methods.any((method) => paymentTypeAcceptsTip(method.type));
  static final _amountPattern = RegExp(r'^\d{0,12}(\.\d{0,2})?$');

  @override
  void initState() {
    super.initState();
    final preferred = _methods.where(
      (method) => method.type['id'] == widget.defaultType,
    );
    _method =
        preferred
            .where((method) => method.currency == widget.currency)
            .firstOrNull ??
        preferred.firstOrNull ??
        _methods.firstOrNull;
    _fillBalance(0);
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  int? _netPayment(List<Json> entries) {
    try {
      return paymentTotal(
        entries: entries,
        paymentTypes: widget.types,
        primary: widget.currency,
        rate: widget.rate,
      );
    } on FormatException {
      return null;
    }
  }

  int? _convert(int minor, String currency) {
    if (minor == 0 || currency == widget.currency) return minor;
    try {
      return primaryToSecondary(minor, widget.currency, widget.rate);
    } on FormatException {
      return null;
    }
  }

  void _setAmount(int? minor) {
    final text = minor == null ? '' : amountInputValue(minor, _currency);
    _amount.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
  }

  void _fillBalance(int? paid) {
    _amountSource = _AmountSource.balance;
    _setAmount(
      paid == null
          ? null
          : _convert((_payable - paid).abs(), _currency),
    );
  }

  void _markTyped() {
    _amountSource = _AmountSource.typed;
    _error = null;
  }

  void _editAmount([String? digit]) {
    final value = _amount.value;
    final selection = value.selection;
    final end = selection.isValid ? selection.end : value.text.length;
    final start = selection.isValid && !selection.isCollapsed
        ? selection.start
        : end - (digit == null ? 1 : 0);
    if (start < 0) return;
    final replacement = digit ?? '';
    final text = value.text.replaceRange(start, end, replacement);
    if (!_amountPattern.hasMatch(text)) return;
    setState(() {
      _amount.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: start + replacement.length),
      );
      _markTyped();
    });
  }

  int? _enteredAmount(String currency) {
    var text = _amount.text;
    if (text.startsWith('.')) text = '0$text';
    if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    return parseAmount(text, currency);
  }

  List<Json>? _cashChange() => cashChangeEntries(
    entries: _entries,
    paymentTypes: widget.types,
    primary: widget.currency,
    rate: widget.rate,
    total: _payable,
  );

  Future<void> _editTip({int cashChange = 0}) async {
    final useChange = cashChange > 0;
    final scale = widget.currency == 'USD' ? 100 : 1;
    final limit = maxPosAmount - (useChange ? _payable : widget.total);
    final maxTip = useChange ? cashChange.clamp(0, limit) : limit;
    final amount = await app.input_number(
      title: (useChange ? 'payment_tip_from_change' : 'payment_tip').tr,
      label: widget.currency,
      value: (useChange ? maxTip : _tip) / scale,
      min: 0,
      max: maxTip / scale,
      isFloat: scale == 100,
      decimalPlaces: scale == 100 ? 2 : 0,
    );
    if (!mounted || amount == null || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() {
      _tip = (useChange ? _tip : 0) + (amount * scale).round();
      _fillBalance(_netPayment(_entries));
      _error = null;
    });
  }

  void _acceptPayment(_PaymentMethod method, {int? presetAmount}) {
    final previous = _netPayment(_entries);
    if (presetAmount != null && (previous == null || previous >= _payable)) {
      return;
    }
    final minor =
        presetAmount ??
        (_amountSource == _AmountSource.balance && previous != null
            ? _convert((_payable - previous).abs(), method.currency)
            : _enteredAmount(method.currency));
    if (minor == null || minor < 1 || minor > maxPosAmount) {
      setState(() => _error = 'payment_amount_invalid');
      return;
    }
    final reference = _reference.text.trim();
    final entry = {
      'payment_type_id': method.type['id'],
      'currency': method.currency,
      'amount_minor': minor,
      'entry_type': (previous ?? 0) > _payable ? 'change' : 'tender',
      if (method.type['kind'] != 'cash' && reference.isNotEmpty)
        'reference': reference,
    };
    final paid = _netPayment([..._entries, entry]);
    if (paid == null || _entries.length >= 60) {
      setState(() => _error = 'PAYMENT_TOTAL_MISMATCH');
      return;
    }
    setState(() {
      _method = method;
      _entries.add(entry);
      _reference.clear();
      _fillBalance(paid);
      _error = null;
    });
  }

  void _removePayment(int index) => setState(() {
    _entries.removeAt(index);
    final paid = _netPayment(_entries);
    _fillBalance(paid);
    _error = paid == null ? 'PAYMENT_TOTAL_MISMATCH' : null;
  });

  Future<void> _submit({required bool printReceipt}) async {
    if (_confirming || ModalRoute.of(context)?.isCurrent != true) return;
    final entries = List<Json>.of(_entries);
    final paid = _netPayment(entries);
    if (paid == null || paid < _payable) {
      setState(() => _error = 'PAYMENT_TOTAL_MISMATCH');
      return;
    }
    if (paid > _payable) {
      final change = _cashChange();
      if (change == null || entries.length + change.length > 60) {
        setState(() => _error = 'payment_change_unavailable');
        return;
      }
      entries.addAll(change);
    }
    try {
      validateCheckoutPayments(
        entries: entries,
        paymentTypes: widget.types,
        primary: widget.currency,
        rate: widget.rate,
        billTotal: widget.total,
        tip: _tip,
      );
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }

    final changeByCurrency = <String, int>{};
    for (final entry in entries.where((row) => row['entry_type'] == 'change')) {
      final currency = entry['currency'] as String;
      final amount = entry['amount_minor'] as int;
      changeByCurrency.update(
        currency,
        (total) => total + amount,
        ifAbsent: () => amount,
      );
    }
    _confirming = true;
    try {
      final change = changeByCurrency.entries
          .map((entry) => displayAmount(entry.value, entry.key))
          .join(' + ');
      final amount = displayAmount(_payable, widget.currency);
      final confirmation = _tip == 0
          ? (change.isEmpty
                    ? 'payment_settle_confirm'
                    : 'payment_settle_change_confirm')
              .trParams({'amount': amount, 'change': change})
          : [
              'payment_settle_tip_confirm'.trParams({
                'amount': amount,
                'bill': displayAmount(widget.total, widget.currency),
                'tip': displayAmount(_tip, widget.currency),
              }),
              if (change.isNotEmpty) '${'payment_change_due'.tr} · $change',
            ].join('\n');
      final confirmed = await app.onConfirm(confirmation);
      if (!confirmed || !mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      Navigator.pop<PaymentSelection>(context, (
        entries: entries,
        tip: _tip,
        printReceipt: printReceipt,
      ));
    } finally {
      _confirming = false;
    }
  }

  Widget _keypad(BuildContext context) {
    final enabled = _canEnter;
    final hasInput = _amount.text.isNotEmpty;
    final paid = _netPayment(_entries);
    final canAddPreset =
        paid != null && paid < _payable && _entries.length < 60;
    final label = ((paid ?? 0) > _payable ? 'change' : 'amount').tr;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        AppTextField(
          controller: _amount,
          enabled: enabled,
          autofocus: enabled && MediaQuery.sizeOf(context).width >= 720,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            TextInputFormatter.withFunction(
              (old, next) => _amountPattern.hasMatch(next.text) ? next : old,
            ),
          ],
          style: Theme.of(context).textTheme.headlineSmall,
          decoration: InputDecoration(
            labelText: _amountSource == _AmountSource.typed
                ? label
                : '$label · $_currency',
          ),
          onChanged: (_) => setState(_markTyped),
        ),
        NumberPad(
          enterDigit: enabled ? _editAmount : null,
          clear: enabled && hasInput
              ? () => setState(() {
                  _amount.clear();
                  _markTyped();
                })
              : null,
          backspace: enabled && hasInput ? _editAmount : null,
          clearLabel: 'payment_clear_amount',
          backspaceLabel: 'delete_digit',
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: enabled ? () => _editAmount('.') : null,
                child: const Text('.'),
              ),
            ),
            Expanded(
              child: OutlinedButton(
                onPressed: enabled && paid != null
                    ? () => setState(() {
                        _fillBalance(paid);
                        _error = null;
                      })
                    : null,
                child: Text('payment_exact_amount'.tr),
              ),
            ),
          ],
        ),
        if (enabled)
          for (final cashCurrency in ['USD', 'KHR'])
            if (_methods
                    .where(
                      (method) =>
                          method.type['kind'] == 'cash' &&
                          method.currency == cashCurrency,
                    )
                    .firstOrNull
                case final cash?)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final minor
                      in cashCurrency == 'USD'
                          ? const [
                              500,
                              1000,
                              1500,
                              2000,
                              2500,
                              3000,
                              4000,
                              5000,
                              10000,
                            ]
                          : const [5000, 10000, 20000, 50000, 100000])
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: canAddPreset
                          ? () => _acceptPayment(
                              _cash && _currency == cashCurrency
                                  ? _method!
                                  : cash,
                              presetAmount: minor,
                            )
                          : null,
                      child: Text(displayAmount(minor, cashCurrency)),
                    ),
                ],
              ),
      ],
    );
  }

  Widget _methodsPanel(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final changeDue = (_netPayment(_entries) ?? 0) > _payable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text('payment_methods'.tr, style: theme.textTheme.titleMedium),
        LayoutBuilder(
          builder: (context, box) {
            const gap = 8.0;
            final width = box.maxWidth >= 235
                ? (box.maxWidth - gap) / 2
                : box.maxWidth;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final method in _methods)
                  SizedBox(
                    width: width,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: method == _method
                            ? colors.primaryContainer
                            : colors.surface,
                        side: BorderSide(
                          color: method == _method
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                        minimumSize: const Size(0, 58),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                      onPressed: _payable > 0 &&
                              _entries.length < 60 &&
                              (!changeDue || method.type['kind'] == 'cash')
                          ? () => _acceptPayment(method)
                          : null,
                      child: Text(
                        paymentCurrencies(method.type).toSet().length > 1
                            ? "${method.type['name']} (${method.currency})"
                            : method.type['name'] as String,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (_canEnter && !changeDue &&
            _methods.any((method) => method.type['kind'] != 'cash'))
          AppTextField(
            controller: _reference,
            maxLength: 160,
            decoration: InputDecoration(
              labelText: 'reference'.tr,
              counterText: '',
            ),
          ),
      ],
    );
  }

  List<Widget> _paymentRows(BuildContext context) => [
    Text('payment_entries'.tr, style: Theme.of(context).textTheme.titleMedium),
    if (_entries.isEmpty) Text('shift_no_payments'.tr),
    for (final (index, entry) in _entries.indexed)
      Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 12, right: 4),
          title: Text(
            [
              widget.types.firstWhere(
                (type) => type['id'] == entry['payment_type_id'],
              )['name'],
              if (entry['entry_type'] == 'change') 'change'.tr,
            ].join(' · '),
          ),
          subtitle: switch (_paymentDetail(entry)) {
            final String detail => Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            _ => null,
          },
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                displayAmount(
                  (entry['entry_type'] == 'change' ? -1 : 1) *
                      (entry['amount_minor'] as int),
                  entry['currency'] as String,
                ),
              ),
              IconButton(
                tooltip: 'payment_remove'.tr,
                color: Theme.of(context).colorScheme.error,
                onPressed: () => _removePayment(index),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
              ),
            ],
          ),
        ),
      ),
  ];

  String? _paymentDetail(Json entry) {
    final detail = [
      if (entry['currency'] == _secondary)
        '1 ${widget.currency} = ${widget.rate} $_secondary',
      if (entry['reference'] case final String reference) reference,
    ];
    return detail.isEmpty ? null : detail.join(' · ');
  }

  Widget _invoiceTotal(BuildContext context) {
    final theme = Theme.of(context);
    final other = _convert(_payable, _secondary);
    final changeDue = (_netPayment(_entries) ?? 0) - _payable;
    final canTipFromChange =
        _canTip &&
        changeDue > 0 &&
        _payable < maxPosAmount &&
        _cashChange() != null;
    return _panel(
      theme.colorScheme.primaryContainer,
      children: [
        if (_canTip) ...[
          Text(
            '${'payment_bill_total'.tr} · ${displayAmount(widget.total, widget.currency)}',
          ),
          Text('${'payment_tip'.tr} · ${displayAmount(_tip, widget.currency)}'),
        ],
        Text(
          (_canTip ? 'payment_total_to_collect' : 'total').tr,
          style: theme.textTheme.titleSmall,
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(
              displayAmount(_payable, widget.currency),
              style: theme.textTheme.headlineSmall,
            ),
            if (other != null)
              Text(
                displayAmount(other, _secondary),
                style: theme.textTheme.titleMedium,
              ),
          ],
        ),
        if (_canTip)
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => _editTip(),
                child: Text(
                  (_tip == 0 ? 'payment_add_tip' : 'payment_edit_tip').tr,
                ),
              ),
              if (canTipFromChange)
                TextButton(
                  onPressed: () => _editTip(cashChange: changeDue),
                  child: Text('payment_tip_from_change'.tr),
                ),
            ],
          ),
      ],
    );
  }

  Widget _balance(BuildContext context) {
    final theme = Theme.of(context);
    final paid = _netPayment(_entries);
    final due = paid == null ? null : _payable - paid;
    final other = due == null ? null : _convert(due.abs(), _secondary);
    final settled = due == 0;
    Widget row(String label, String value) => Row(
      spacing: 8,
      children: [
        Expanded(child: Text(label)),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
    return DefaultTextStyle.merge(
      style: TextStyle(
        color: settled ? Colors.white : theme.colorScheme.onSurface,
      ),
      child: _panel(
        settled ? AppColors.success : theme.colorScheme.surfaceContainerHigh,
        children: [
          row(
            'payment_total_paid'.tr,
            paid == null ? '—' : displayAmount(paid, widget.currency),
          ),
          row(
            (due != null && due < 0
                    ? 'payment_change_due'
                    : 'payment_amount_due')
                .tr,
            due == null ? '—' : displayAmount(due.abs(), widget.currency),
          ),
          if (other != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(displayAmount(other, _secondary)),
            ),
        ],
      ),
    );
  }

  Widget _panel(Color color, {required List<Widget> children}) => Container(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(14),
    ),
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: children,
    ),
  );

  Widget _actions() => Row(
    spacing: 8,
    children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () => _submit(printReceipt: true),
          icon: const Icon(Icons.local_printshop_outlined, size: 18),
          label: Text('payment_pay_and_print'.tr, textAlign: TextAlign.center),
        ),
      ),
      Expanded(
        child: FilledButton.icon(
          onPressed: () => _submit(printReceipt: false),
          icon: const Icon(Icons.payments_outlined, size: 18),
          label: Text('pay'.tr, textAlign: TextAlign.center),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      constraints: const BoxConstraints(maxWidth: 1560, maxHeight: 900),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 1560,
        height: 900,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: colors.primary,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'payment_title'.tr,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'close'.tr,
                      color: colors.onPrimary,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final inputs = [_keypad(context), _methodsPanel(context)];
                    final invoice = _invoiceTotal(context);
                    final payments = _paymentRows(context);
                    final balance = _balance(context);
                    final notice = _error == null ? null : RegisterNotice(_error);
                    final actions = _actions();
                    final minSplitHeight = _canTip ? 500 : 420;
                    if (bounds.maxWidth < 720 ||
                        bounds.maxHeight < minSplitHeight) {
                      return Column(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: _scroll([
                              invoice,
                              ...inputs,
                              ...payments,
                              balance,
                            ]),
                          ),
                          ?notice,
                          actions,
                        ],
                      );
                    }
                    final threeColumns = bounds.maxWidth >= 1020;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Expanded(
                          child: _scroll(
                            threeColumns ? [inputs.first] : inputs,
                          ),
                        ),
                        if (threeColumns)
                          Expanded(child: _scroll([inputs.last])),
                        Expanded(
                          child: Column(
                            spacing: 8,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              invoice,
                              Expanded(child: _scroll(payments)),
                              balance,
                              ?notice,
                              actions,
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scroll(List<Widget> children) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: children,
    ),
  );
}
