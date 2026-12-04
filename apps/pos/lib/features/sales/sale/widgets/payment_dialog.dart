import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../../shared/dialog_action_bar.dart';
import '../../../../core/pos_api.dart';
import '../../../../core/pricing.dart';
import '../../../../global.dart';
import '../../../../helpers/helper.dart';
import '../../../../shared/app_theme.dart';
import '../../../../shared/detail_dialog.dart';
import '../../../../shared/forms/app_text_field.dart';
import '../../../../shared/forms/number_pad.dart';
import '../../../../ui/shared_widgets.dart';

import '../../../printing/templates/pos_receipt.dart';
import '../../../printing/receipt_template_picker.dart';
import '../customer/customer_directory.dart';
import '../../../customer_display/customer_display_models.dart';
import 'select_customer_dialog_widget.dart';

typedef PaymentSelection = ({
  List<Json> entries,
  int tip,
  bool printReceipt,
  Json? receiptTemplate,
  String? assignedCustomerId,
});
typedef _PaymentMethod = ({Json type, String currency});
typedef _ExactTender = ({_PaymentMethod method, int amount});

String _methodLabel(_PaymentMethod method) =>
    paymentCurrencies(method.type).toSet().length > 1
    ? "${method.type['name']} (${method.currency})"
    : method.type['name'] as String;

enum _AmountSource { balance, typed }

class PaymentDialog extends StatefulWidget {
  const PaymentDialog({
    super.key,
    required this.total,
    required this.currency,
    required this.rate,
    required this.types,
    required this.defaultType,
    this.fullScreen = false,
    this.tipsEnabled = false,
    this.currencyRoundingEnabled = false,
    this.receiptTemplates = const [],
    this.requestedTemplateName,
    this.customer,
    this.customers = const [],
    this.onPaymentPreviewChanged,
  });

  final int total;
  final String currency;
  final String rate;
  final List<Json> types;
  final String? defaultType;
  final bool fullScreen;
  final bool tipsEnabled;
  final bool currencyRoundingEnabled;
  final List<PosReceiptSettings> receiptTemplates;
  final String? requestedTemplateName;
  final Json? customer;
  final List<Json> customers;
  final ValueChanged<CustomerPaymentPreview?>? onPaymentPreviewChanged;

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
  Json? _assignedCustomer;
  int _tip = 0;

  String get _currency => _method?.currency ?? widget.currency;
  String get _secondary => widget.currency == 'USD' ? 'KHR' : 'USD';
  bool get _cash => _method?.type['kind'] == 'cash';
  int get _payable => widget.total + _tip;
  int _roundingFor(List<Json> entries) => widget.currencyRoundingEnabled
      ? currencyRoundingAdjustment(
          entries: entries,
          paymentTypes: widget.types,
          primary: widget.currency,
          rate: widget.rate,
          total: _payable,
        )
      : 0;
  int get _rounding => _roundingFor(_entries);
  int get _settlementTotal => _payable + _rounding;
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
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _notifyDisplay(); });
  }

  void _notifyDisplay() {
    final method = _method;
    if (method == null) { widget.onPaymentPreviewChanged?.call(null); return; }
    final entry = _entries.where((row) => row['payment_type_id'] == method.type['id'] && row['currency'] == method.currency && row['entry_type'] != 'change').lastOrNull;
    widget.onPaymentPreviewChanged?.call((
      id: method.type['id'] as String, name: method.type['name'] as String,
      kind: method.type['kind'] as String, currency: method.currency,
      amount: entry?['amount_minor'] as int? ?? _convert(_settlementTotal - (_netPayment(_entries) ?? 0), method.currency) ?? 0,
    ));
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
          : _convert(
              paid >= _settlementTotal ? 0 : _settlementTotal - paid,
              _currency,
            ),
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
      useDeviceKeyboardOnMobile: true,
    );
    if (!mounted ||
        amount == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() {
      _tip = (useChange ? _tip : 0) + (amount * scale).round();
      _fillBalance(_netPayment(_entries));
      _error = null;
    });
    _notifyDisplay();
  }

  Future<bool> _assignCustomer(_PaymentMethod method) async {
    final assign = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('payment_assign_customer_title'.tr),
        content: Text(
          'payment_assign_customer_message'.trParams({
            'method': _methodLabel(method),
          }),
        ),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('payment_assign_now'.tr),
          ),
        ]),
      ),
    );
    if (!mounted || assign != true || ModalRoute.of(context)?.isCurrent != true)
      return false;
    final directory = CustomerDirectory(
      widget.customers.where(isNamedPaymentCustomer),
    );
    final sheet = usesFullScreenDetail(context);
    Widget picker(BuildContext _) =>
        SelectCustomerDialogWidget(directory: directory, bottomSheet: sheet);
    final id = sheet
        ? await showModalBottomSheet<String>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: picker,
          )
        : await showDialog<String>(context: context, builder: picker);
    if (!mounted || id == null || ModalRoute.of(context)?.isCurrent != true)
      return false;
    final customer = directory.byId(id);
    if (customer == null) return false;
    setState(() => _assignedCustomer = customer);
    return true;
  }

  Future<bool> _acceptPayment(
    _PaymentMethod method, {
    int? presetAmount,
  }) async {
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    if (paymentTypeRequiresCustomer(method.type) &&
        !isNamedPaymentCustomer(_assignedCustomer ?? widget.customer) &&
        !await _assignCustomer(method)) {
      return false;
    }
    final previous = _netPayment(_entries);
    if (presetAmount != null &&
        (previous == null || previous >= _settlementTotal)) {
      return false;
    }
    final minor =
        presetAmount ??
        (_amountSource == _AmountSource.balance && previous != null
            ? _convert(
                previous >= _settlementTotal ? 0 : _settlementTotal - previous,
                method.currency,
              )
            : _enteredAmount(method.currency));
    if (minor == null || minor < 1 || minor > maxPosAmount) {
      setState(() => _error = 'payment_amount_invalid');
      return false;
    }
    final reference = _reference.text.trim();
    final entry = {
      'payment_type_id': method.type['id'],
      'currency': method.currency,
      'amount_minor': minor,
      'entry_type': (previous ?? 0) > _settlementTotal ? 'change' : 'tender',
      if (method.type['kind'] != 'cash' && reference.isNotEmpty)
        'reference': reference,
    };
    final paid = _netPayment([..._entries, entry]);
    if (paid == null || _entries.length >= 60) {
      setState(() => _error = 'PAYMENT_TOTAL_MISMATCH');
      return false;
    }
    setState(() {
      _method = method;
      _entries.add(entry);
      _reference.clear();
      _fillBalance(paid);
      _error = null;
    });
    _notifyDisplay();
    return true;
  }

  void _removePayment(int index) => setState(() {
    _entries.removeAt(index);
    final paid = _netPayment(_entries);
    _fillBalance(paid);
    _error = paid == null ? 'PAYMENT_TOTAL_MISMATCH' : null;
    _notifyDisplay();
  });

  void _validate(List<Json> entries, int rounding) => validateCheckoutPayments(
    entries: entries,
    paymentTypes: widget.types,
    primary: widget.currency,
    rate: widget.rate,
    billTotal: widget.total,
    tip: _tip,
    currencyRounding: rounding,
    roundingEnabled: widget.currencyRoundingEnabled,
  );

  ({int? amount, String? error}) _exactOption(_PaymentMethod method, int due) {
    int? amount = due;
    if (method.currency != widget.currency) {
      // The register converts the combined foreign tender, including split payments.
      var primaryPaid = 0;
      var secondaryPaid = 0;
      for (final row in _entries) {
        final net =
            (row['amount_minor'] as int) *
            (row['entry_type'] == 'change' ? -1 : 1);
        if (row['currency'] == widget.currency) {
          primaryPaid += net;
        } else {
          secondaryPaid += net;
        }
      }
      final target = _convert(_payable - primaryPaid, method.currency);
      amount = target == null ? null : target - secondaryPaid;
    }
    if (amount == null || amount < 1 || amount > maxPosAmount) {
      return (amount: null, error: 'payment_exact_unavailable');
    }
    final entries = [
      ..._entries,
      <String, dynamic>{
        'payment_type_id': method.type['id'],
        'currency': method.currency,
        'amount_minor': amount,
        'entry_type': 'tender',
      },
    ];
    try {
      _validate(entries, _roundingFor(entries));
    } on FormatException catch (e) {
      return (
        amount: null,
        error: e.message == 'PAYMENT_TOTAL_MISMATCH'
            ? 'payment_exact_unavailable'
            : e.message,
      );
    }
    return (amount: amount, error: null);
  }

  Future<bool> _chooseExactPayment(int due) async {
    FocusManager.instance.primaryFocus?.unfocus();
    Widget picker(BuildContext context) {
      final theme = Theme.of(context);
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text('payment_select_method'.tr, style: theme.textTheme.titleLarge),
            Text(
              'payment_select_exact'.trParams({
                'amount': due.toMinorCurrency(widget.currency),
              }),
            ),
            if (_methods.isEmpty) Text('PAYMENT_TYPE_REQUIRED'.tr),
            for (final method in _methods)
              Builder(
                builder: (context) {
                  final option = _exactOption(method, due);
                  final amount = option.amount;
                  return OutlinedButton(
                    onPressed: amount == null
                        ? null
                        : () => Navigator.pop<_ExactTender>(context, (
                            method: method,
                            amount: amount,
                          )),
                    child: Column(
                      children: [
                        Text(_methodLabel(method)),
                        Text(
                          option.error?.tr ??
                              option.amount!.toMinorCurrency(method.currency),
                        ),
                      ],
                    ),
                  );
                },
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('cancel'.tr),
            ),
          ],
        ),
      );
    }

    final tender = usesFullScreenDetail(context)
        ? await showModalBottomSheet<_ExactTender>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (ctx) => SafeArea(top: false, child: picker(ctx)),
          )
        : await showDialog<_ExactTender>(
            context: context,
            builder: (ctx) =>
                Dialog(child: SizedBox(width: 420, child: picker(ctx))),
          );
    if (!mounted ||
        tender == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    return _acceptPayment(tender.method, presetAmount: tender.amount);
  }

  Future<void> _submit({required bool printReceipt}) async {
    if (_confirming || ModalRoute.of(context)?.isCurrent != true) return;
    _confirming = true;
    try {
      final paid = _netPayment(_entries);
      if (paid != null && paid < _settlementTotal) {
        if (!await _chooseExactPayment(_settlementTotal - paid)) return;
      }
      await _confirmPayment(printReceipt: printReceipt);
    } finally {
      _confirming = false;
    }
  }

  Future<void> _confirmPayment({required bool printReceipt}) async {
    final entries = List<Json>.of(_entries);
    final paid = _netPayment(entries);
    final rounding = _rounding;
    if (paid == null || paid < _payable + rounding) {
      setState(() => _error = 'PAYMENT_TOTAL_MISMATCH');
      return;
    }
    if (paid > _payable + rounding) {
      final change = _cashChange();
      if (change == null || entries.length + change.length > 60) {
        setState(() => _error = 'payment_change_unavailable');
        return;
      }
      entries.addAll(change);
    }
    try {
      _validate(entries, rounding);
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
    final change = changeByCurrency.entries
        .map((entry) => entry.value.toMinorCurrency(entry.key))
        .join(' + ');
    final amount = (_payable + rounding).toMinorCurrency(widget.currency);
    var confirmation = _tip == 0
        ? (change.isEmpty
                  ? 'payment_settle_confirm'
                  : 'payment_settle_change_confirm')
              .trParams({'amount': amount, 'change': change})
        : [
            'payment_settle_tip_confirm'.trParams({
              'amount': amount,
              'bill': widget.total.toMinorCurrency(widget.currency),
              'tip': _tip.toMinorCurrency(widget.currency),
            }),
            if (change.isNotEmpty) '${'payment_change_due'.tr} · $change',
          ].join('\n');
    if (rounding != 0) {
      confirmation +=
          '\n${'currency_rounding'.tr}: ${rounding.toMinorCurrency(widget.currency)}';
    }
    PosReceiptSettings? selected;
    final chooseTemplate = printReceipt && widget.receiptTemplates.length > 1;
    if (chooseTemplate) {
      selected = await chooseReceiptTemplate(
        context,
        widget.receiptTemplates,
        confirmation: confirmation,
        preferredName: widget.requestedTemplateName,
      );
    }
    final confirmed = chooseTemplate
        ? selected != null
        : await app.onConfirm(confirmation);
    if (!confirmed || !mounted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    Navigator.pop<PaymentSelection>(context, (
      entries: entries,
      tip: _tip,
      printReceipt: printReceipt,
      receiptTemplate: selected?.toJson(),
      assignedCustomerId: _assignedCustomer?['id'] as String?,
    ));
  }

  Widget _amountEntry(BuildContext context) {
    final smallScreen = MediaQuery.sizeOf(context).shortestSide < 600;
    final platform = Theme.of(context).platform;
    final tablet =
        !smallScreen &&
        (platform == TargetPlatform.android || platform == TargetPlatform.iOS);
    final enabled = _canEnter;
    final hasInput = _amount.text.isNotEmpty;
    final paid = _netPayment(_entries);
    final canAddPreset =
        paid != null && paid < _settlementTotal && _entries.length < 60;
    final label =
        (_amountSource == _AmountSource.typed && (paid ?? 0) > _settlementTotal
                ? 'change'
                : 'amount')
            .tr;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        AppTextField(
          controller: _amount,
          enabled: enabled,
          readOnly: tablet,
          autofocus:
              !tablet &&
              !widget.fullScreen &&
              enabled &&
              MediaQuery.sizeOf(context).width >= 720,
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
        if (!smallScreen)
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
        if (!smallScreen)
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
        if (enabled && !smallScreen)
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
                      child: Text(minor.toMinorCurrency(cashCurrency)),
                    ),
                ],
              ),
      ],
    );
  }

  Widget _methodsPanel(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final changeDue = (_netPayment(_entries) ?? 0) > _settlementTotal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text('payment_methods'.tr, style: theme.textTheme.titleMedium),
        if (_assignedCustomer case final customer?)
          Text("${'customer'.tr}: ${catalogLabel(customer)}"),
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
                      onPressed:
                          _payable > 0 &&
                              _entries.length < 60 &&
                              (!changeDue || method.type['kind'] == 'cash')
                          ? () => _acceptPayment(method)
                          : null,
                      child: Text(
                        _methodLabel(method),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (_canEnter &&
            !changeDue &&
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
          minTileHeight: 80,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          titleTextStyle: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w600),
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
            spacing: 12,
            children: [
              Text(
                ((entry['entry_type'] == 'change' ? -1 : 1) *
                        (entry['amount_minor'] as int))
                    .toMinorCurrency(entry['currency'] as String),
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              IconButton(
                tooltip: 'payment_remove'.tr,
                color: Theme.of(context).colorScheme.error,
                style: IconButton.styleFrom(
                  minimumSize: const Size(52, 52),
                  backgroundColor: Theme.of(context).colorScheme.error
                      .withValues(alpha: .08),
                ),
                onPressed: () => _removePayment(index),
                icon: const Icon(Icons.delete_outline_rounded, size: 28),
              ),
            ],
          ),
        ),
      ),
  ];

  String? _paymentDetail(Json entry) {
    final detail = [
      if (entry['currency'] == _secondary)
        if (exchangeRateLabel(widget.rate, widget.currency) case final String rate)
          rate,
      if (entry['reference'] case final String reference) reference,
    ];
    return detail.isEmpty ? null : detail.join(' · ');
  }

  String get _payableLabel {
    final other = _convert(_payable, _secondary);
    return [
      _payable.toMinorCurrency(widget.currency),
      if (other != null) other.toMinorCurrency(_secondary),
    ].join(' | ');
  }

  Widget _invoiceTotal(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = colors.onPrimary;
    final changeDue = (_netPayment(_entries) ?? 0) - _settlementTotal;
    final canTipFromChange =
        _canTip &&
        changeDue > 0 &&
        _payable < maxPosAmount &&
        _cashChange() != null;
    return DefaultTextStyle.merge(
      style: TextStyle(color: ink),
      child: _panel(
        colors.primary,
        children: [
          if (!widget.fullScreen) ...[
            Row(
              spacing: 10,
              children: [
                Icon(Icons.receipt_long_outlined, color: ink, size: 22),
                Expanded(
                  child: Text(
                    (_canTip ? 'payment_total_to_collect' : 'total').tr,
                    style: theme.textTheme.titleMedium?.copyWith(color: ink),
                  ),
                ),
              ],
            ),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: Text(
                  _payableLabel,
                  style: theme.textTheme.headlineLarge?.copyWith(
                    color: ink,
                    fontSize: 34,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
          if (_canTip) ...[
            if (!widget.fullScreen)
              Divider(height: 1, color: ink.withValues(alpha: .22)),
            Row(
              spacing: 16,
              children: [
                for (final detail in [
                  ('payment_bill_total', widget.total),
                  ('payment_tip', _tip),
                ])
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          detail.$1.tr,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: ink.withValues(alpha: .75),
                          ),
                        ),
                        Text(
                          (detail.$2).toMinorCurrency(widget.currency),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: ink,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: ink,
                    backgroundColor: ink.withValues(alpha: .12),
                  ),
                  onPressed: () => _editTip(),
                  icon: Icon(
                    _tip == 0 ? Icons.add_rounded : Icons.edit_outlined,
                    size: 18,
                  ),
                  label: Text(
                    (_tip == 0 ? 'payment_add_tip' : 'payment_edit_tip').tr,
                  ),
                ),
                if (_tip > 0)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red.shade200,
                      side: BorderSide(color: Colors.red.shade200),
                    ),
                    onPressed: () {
                      setState(() {
                        _tip = 0;
                        _fillBalance(_netPayment(_entries));
                        _error = null;
                      });
                      _notifyDisplay();
                    },
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    label: Text('payment_remove_tip'.tr),
                  ),
                if (canTipFromChange)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: ink),
                    onPressed: () => _editTip(cashChange: changeDue),
                    child: Text('payment_tip_from_change'.tr),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _balance(BuildContext context) {
    final theme = Theme.of(context);
    final paid = _netPayment(_entries);
    final rounding = _rounding;
    final due = paid == null ? null : _payable + rounding - paid;
    final other = due == null ? null : _convert(due.abs(), _secondary);
    final settled = due == 0;
    final change = due != null && due < 0;
    final accent = settled
        ? AppColors.success
        : change
        ? const Color(0xff1d4ed8)
        : AppColors.warning;
    return _panel(
      Color.alphaBlend(
        accent.withValues(alpha: .08),
        theme.colorScheme.surface,
      ),
      borderColor: accent.withValues(alpha: .3),
      children: [
        Row(
          spacing: 12,
          children: [
            Expanded(
              child: Text(
                'payment_total_paid'.tr,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  paid == null ? '—' : paid.toMinorCurrency(widget.currency),
                  textAlign: TextAlign.end,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (rounding != 0)
          Text(
            '${'currency_rounding'.tr}: ${rounding.toMinorCurrency(widget.currency)}',
            key: const ValueKey('payment-currency-rounding'),
          ),
        Divider(height: 1, color: accent.withValues(alpha: .2)),
        Row(
          spacing: 10,
          children: [
            Icon(
              settled
                  ? Icons.check_circle_rounded
                  : change
                  ? Icons.currency_exchange_rounded
                  : Icons.account_balance_wallet_outlined,
              color: accent,
              size: 22,
            ),
            Expanded(
              child: Text(
                (change ? 'payment_change_due' : 'payment_amount_due').tr,
                style: theme.textTheme.titleSmall?.copyWith(color: accent),
              ),
            ),
            Flexible(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  [
                    due == null
                        ? '—'
                        : due.abs().toMinorCurrency(widget.currency),
                    if (other != null) other.toMinorCurrency(_secondary),
                  ].join(' | '),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: accent,
                    fontSize: 28,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _panel(
    Color color, {
    Color? borderColor,
    required List<Widget> children,
  }) => Container(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
      border: borderColor == null ? null : Border.all(color: borderColor),
    ),
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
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
    if (widget.fullScreen) {
      return Scaffold(
        appBar: AppBar(
          leading: const BackButton(),
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          toolbarHeight: 72,
          title: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'payment_title'.tr,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onPrimary,
                  ),
                ),
                Text(
                  _payableLabel,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final summary = [
                  _balance(context),
                  if (_error != null) RegisterNotice(_error),
                  _actions(),
                ];
                final pinSummary =
                    bounds.maxHeight >
                    420 * MediaQuery.textScalerOf(context).scale(14) / 14;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Expanded(
                      child: _scroll([
                        if (_canTip) _invoiceTotal(context),
                        _amountEntry(context),
                        _methodsPanel(context),
                        ..._paymentRows(context),
                        if (!pinSummary) ...summary,
                      ]),
                    ),
                    if (pinSummary) ...summary,
                  ],
                );
              },
            ),
          ),
        ),
      );
    }
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      constraints: const BoxConstraints(maxWidth: 1560, maxHeight: 720),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 1560,
        height: 720,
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
                    final inputs = [
                      _amountEntry(context),
                      _methodsPanel(context),
                    ];
                    final invoice = _invoiceTotal(context);
                    final payments = _paymentRows(context);
                    final balance = _balance(context);
                    final notice = _error == null
                        ? null
                        : RegisterNotice(_error);
                    final actions = Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _actions(),
                    );
                    if (bounds.maxWidth < 720 || bounds.maxHeight < 420) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          Expanded(
                            child: _scroll([invoice, ...inputs, ...payments]),
                          ),
                          balance,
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
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 8,
                            children: [
                              Expanded(child: _scroll([invoice, ...payments])),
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
