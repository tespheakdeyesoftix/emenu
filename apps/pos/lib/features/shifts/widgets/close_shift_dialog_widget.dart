import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/dialog_action_bar.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../../../core/register_shift_reports.dart';
import '../../../global.dart';
import '../../../helpers/helper.dart';
import '../../../shared/detail_dialog.dart';
import '../../../shared/forms/app_text_field.dart';
import '../../../ui/shared_widgets.dart';

class ShiftClosingInput {
  const ShiftClosingInput({
    required this.counts,
    this.confirmed = true,
    this.openBillId,
  });
  final List<Json> counts;
  final bool confirmed;
  final String? openBillId;
}

class CloseShiftDialogWidget extends StatefulWidget {
  const CloseShiftDialogWidget({
    super.key,
    required this.rows,
    required this.subtitle,
    required this.pendingBills,
    this.review = false,
    this.initial = const {},
    this.changed = false,
    this.showClosingAmounts = true,
    this.initialNotes = const {},
    this.onViewOrders,
  });

  final List<Json> rows;
  final String subtitle;
  final int pendingBills;
  final bool review, changed;
  final bool showClosingAmounts;
  final Map<String, String> initialNotes;
  final Map<String, int> initial;
  final Future<String?> Function()? onViewOrders;

  @override
  State<CloseShiftDialogWidget> createState() => _CloseShiftDialogWidgetState();
}

class _CloseShiftDialogWidgetState extends State<CloseShiftDialogWidget> {
  final inputs = <String, TextEditingController>{};
  final notes = <String, TextEditingController>{};
  bool acknowledged = false;
  bool invalid = false;
  bool viewingOrders = false;
  bool showEmptyPaymentMethods = false;

  static const amounts = {
    'opening_minor': 'opening_cash',
    'expected_minor': 'expected',
  };

  @override
  void initState() {
    super.initState();
    for (final row in widget.rows) {
      final key = shiftCountKey(row);
      notes[key] = TextEditingController(
        text: widget.initialNotes[key] ?? row['note'] as String? ?? '',
      );
    }
    if (!widget.review) {
      for (final row in widget.rows) {
        final key = shiftCountKey(row);
        final initialCount =
            widget.initial[key] ??
            (widget.showClosingAmounts && row['expected_minor'] == 0
                ? 0
                : null);
        inputs[key] = TextEditingController(
          text: initialCount == null
              ? ''
              : amountInputValue(initialCount, row['currency'] as String),
        );
      }
    }
  }

  @override
  void dispose() {
    for (final input in inputs.values) {
      input.dispose();
    }
    for (final note in notes.values) {
      note.dispose();
    }
    super.dispose();
  }

  int? actual(Json row) => widget.review
      ? row['declared_minor'] as int?
      : parseAmount(
          inputs[shiftCountKey(row)]!.text,
          row['currency'] as String,
          signed: row['payment_kind'] != 'cash',
        );

  int? expected(Json row) {
    if (row['expected_minor'] case final int value) return value;
    if (widget.review && row['variance_minor'] is int && actual(row) != null) {
      return actual(row)! - (row['variance_minor'] as int);
    }
    return null;
  }

  bool get canFillExpectedAmounts =>
      !widget.review &&
      widget.showClosingAmounts &&
      widget.rows.isNotEmpty &&
      widget.rows.every((row) => expected(row) != null);

  bool hasAnyAmount(Json row) =>
      [
        row['opening_minor'],
        row['expected_minor'],
        actual(row),
      ].any((value) => value is num && value != 0);

  bool get hasEmptyPaymentMethods =>
      widget.rows.any((row) => !hasAnyAmount(row));

  List<Json> get visibleRows => showEmptyPaymentMethods
      ? widget.rows
      : widget.rows.where(hasAnyAmount).toList();

  void fillExpectedAmounts() {
    if (!canFillExpectedAmounts) return;
    setState(() {
      for (final row in widget.rows) {
        final value = expected(row);
        if (value == null) continue;
        inputs[shiftCountKey(row)]!.text = amountInputValue(
          value,
          row['currency'] as String,
        );
      }
      invalid = false;
    });
  }

  Future<void> keypad(Json row) async {
    final currency = row['currency'] as String;
    final units = currency == 'USD' ? 100 : 1;
    final current = actual(row);
    final value = await app.input_number(
      title: row['payment_type_name'] as String,
      label: currency,
      value: current == null ? null : current / units,
      isFloat: units == 100,
      decimalPlaces: units == 100 ? 2 : 0,
      min: row['payment_kind'] == 'cash' ? 0 : -maxPosAmount / units,
      max: maxPosAmount / units,
    );
    if (!mounted || value == null) return;
    setState(
      () => inputs[shiftCountKey(row)]!.text = amountInputValue(
        (value * units).round(),
        currency,
      ),
    );
  }

  void proceed() {
    if (widget.review) {
      if (widget.rows.any(
        (row) =>
            needsNote(row) && notes[shiftCountKey(row)]!.text.trim().isEmpty,
      )) {
        setState(() => invalid = true);
        return;
      }
      if (widget.pendingBills != 0 && !acknowledged) return;
      Navigator.pop(context, result());
      return;
    }
    if (widget.rows.any((row) => actual(row) == null)) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(context, result());
  }

  bool needsNote(Json row) =>
      actual(row) != null &&
      expected(row) != null &&
      actual(row) != expected(row);

  ShiftClosingInput result({bool confirmed = true}) => ShiftClosingInput(
    confirmed: confirmed,
    counts: [
      for (final row in widget.rows)
        <String, dynamic>{
          'payment_type_id': row['payment_type_id'],
          'currency': row['currency'],
          'declared_minor': actual(row)!,
          'note': notes[shiftCountKey(row)]!.text.trim(),
        },
    ],
  );

  Widget actualField(Json row) {
    final currency = row['currency'] as String;
    if (widget.review) return _money(actual(row), currency, bold: true);
    return AppTextField(
      controller: inputs[shiftCountKey(row)]!,
      textAlign: TextAlign.end,
      keyboardType: TextInputType.numberWithOptions(
        decimal: currency == 'USD',
        signed: row['payment_kind'] != 'cash',
      ),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        isDense: true,
        errorText: invalid && actual(row) == null ? 'INVALID_AMOUNT'.tr : null,
        suffixIconConstraints: const BoxConstraints(
          minHeight: 40,
          minWidth: 36,
        ),
        suffixIcon: IconButton(
          iconSize: 18,
          tooltip: 'shift_declared'.tr,
          onPressed: () => keypad(row),
          icon: const Icon(Icons.dialpad),
        ),
      ),
    );
  }

  Widget _money(
    int? value,
    String currency, {
    bool bold = false,
    bool variance = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Text(
      value == null ? '—' : value.toMinorCurrency(currency),
      textAlign: TextAlign.end,
      style: TextStyle(
        fontWeight: bold ? FontWeight.w700 : null,
        color: variance && value != null && value != 0 ? colors.error : null,
      ),
    );
  }

  Widget cell(Json row, String field) {
    final currency = row['currency'] as String;
    if (field == 'tender') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            row['payment_type_name'] as String,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(currency, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    }
    if (field == 'actual') return actualField(row);
    if (field == 'note') {
      return TextField(
        controller: notes[shiftCountKey(row)]!,
        maxLines: 1,
        maxLength: 500,
        onChanged: (_) {
          if (invalid) setState(() => invalid = false);
        },
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          hintText: 'cart_note'.tr,
          errorText:
              invalid &&
                  widget.review &&
                  needsNote(row) &&
                  notes[shiftCountKey(row)]!.text.trim().isEmpty
              ? 'shift_variance_note_required'.tr
              : null,
        ),
      );
    }
    if (field == 'variance') {
      final counted = actual(row), target = expected(row);
      return _money(
        counted == null || target == null ? null : counted - target,
        currency,
        variance: true,
      );
    }
    return _money(
      field == 'expected_minor' ? expected(row) : row[field] as int?,
      currency,
      bold: field == 'expected_minor',
    );
  }

  Widget breakdown(double width) {
    final rows = visibleRows;
    if (rows.isEmpty) {
      return Center(child: Text('shift_no_payment_methods_to_show'.tr));
    }
    final detailed = widget.showClosingAmounts;
    final columns = {
      'tender': 'payment_type',
      if (detailed) ...amounts,
      'actual': 'shift_closing_amount',
      if (detailed) 'variance': 'shift_variance',
      'note': 'cart_note',
    };
    if (width < 1000 && detailed || width < 600) {
      return Column(
        spacing: 8,
        children: [
          for (final row in rows)
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    cell(row, 'tender'),
                    const Divider(height: 1),
                    for (final field in columns.entries.where(
                      (e) => e.key != 'tender',
                    ))
                      if (field.key == 'note')
                        cell(row, field.key)
                      else
                        Row(
                          children: [
                            Expanded(child: Text(field.value.tr)),
                            SizedBox(width: 190, child: cell(row, field.key)),
                          ],
                        ),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(
        horizontalInside: BorderSide(color: Theme.of(context).dividerColor),
      ),
      columnWidths: {
        0: const FlexColumnWidth(1.55),
        columns.keys.toList().indexOf('note'): const FlexColumnWidth(2),
        columns.keys.toList().indexOf('actual'): FixedColumnWidth(
          widget.review ? 150 : 200,
        ),
      },
      children: [
        TableRow(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
          children: [
            for (final field in columns.entries)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 10,
                ),
                child: Text(
                  field.value.tr,
                  textAlign: field.key == 'tender'
                      ? TextAlign.start
                      : TextAlign.end,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        for (final row in rows)
          TableRow(
            children: [
              for (final field in columns.keys)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  child: cell(row, field),
                ),
            ],
          ),
      ],
    );
  }

  Widget pendingWarning(ColorScheme colors) {
    final message = Row(
      children: [
        Icon(Icons.warning_amber_rounded, color: colors.onErrorContainer),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'shift_unpaid_warning'.trParams({
              'count': widget.pendingBills.toString(),
            }),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: colors.onErrorContainer,
            ),
          ),
        ),
      ],
    );
    final button = TextButton.icon(
      icon: const Icon(Icons.receipt_long_outlined),
      label: Text('shift_view_orders'.tr),
      onPressed: viewingOrders
          ? null
          : () async {
              setState(() => viewingOrders = true);
              try {
                final id = await widget.onViewOrders!();
                if (id != null && mounted) {
                  Navigator.pop(
                    context,
                    ShiftClosingInput(
                      counts: const [],
                      confirmed: false,
                      openBillId: id,
                    ),
                  );
                }
              } finally {
                if (mounted) setState(() => viewingOrders = false);
              }
            },
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: LayoutBuilder(
        builder: (_, constraints) {
          if (widget.onViewOrders == null) return message;
          return constraints.maxWidth >= 600
              ? Row(
                  children: [
                    Expanded(child: message),
                    const SizedBox(width: 16),
                    button,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    message,
                    Align(alignment: Alignment.centerRight, child: button),
                  ],
                );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.pendingBills > 0;
    final colors = Theme.of(context).colorScheme;
    final fullScreen = usesFullScreenDetail(context);
    final title = (widget.review ? 'shift_review_count' : 'close_shift').tr;
    final subtitle = Text(
      widget.subtitle,
      style: Theme.of(context).textTheme.bodyMedium,
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (fullScreen && widget.subtitle.isNotEmpty) subtitle,
        if (widget.changed) const RegisterNotice('RECONCILIATION_CHANGED'),
        if (pending) pendingWarning(colors),
        if (!widget.review) Text('shift_count_instructions'.tr),
        if ((!widget.review && widget.showClosingAmounts) ||
            hasEmptyPaymentMethods)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              if (!widget.review && widget.showClosingAmounts)
                TextButton.icon(
                  onPressed: canFillExpectedAmounts
                      ? fillExpectedAmounts
                      : null,
                  icon: const Icon(Icons.copy_all_outlined),
                  label: Text('shift_fill_all_expected_amounts'.tr),
                ),
              if (hasEmptyPaymentMethods)
                TextButton.icon(
                  onPressed: () => setState(
                    () => showEmptyPaymentMethods = !showEmptyPaymentMethods,
                  ),
                  icon: Icon(
                    showEmptyPaymentMethods
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  label: Text(
                    (showEmptyPaymentMethods
                            ? 'shift_hide_empty_payment_methods'
                            : 'shift_show_empty_payment_methods')
                        .tr,
                  ),
                ),
            ],
          ),
        LayoutBuilder(
          builder: (_, constraints) => breakdown(constraints.maxWidth),
        ),
      ],
    );
    final actions = [
      if (!fullScreen)
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('back'.tr),
        ),
      if (widget.review)
        OutlinedButton(
          onPressed: () => Navigator.pop(context, result(confirmed: false)),
          child: Text('shift_recount'.tr),
        ),
      FilledButton(
        style: widget.review && pending
            ? FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              )
            : null,
        onPressed: widget.review && pending && !acknowledged ? null : proceed,
        child: Text(
          (widget.review
                  ? (pending ? 'shift_close_anyway' : 'close_shift')
                  : 'shift_review_count')
              .tr,
        ),
      ),
    ];
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (widget.review && pending)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('shift_acknowledge_unpaid'.tr),
            value: acknowledged,
            onChanged: (value) => setState(() => acknowledged = value == true),
          ),
        DialogActionBar(children: actions),
      ],
    );
    if (fullScreen) {
      return ResponsiveFormDialog(
        title: Text(title),
        content: content,
        actions: [footer],
        scrollable: true,
      );
    }
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 1160,
          maxHeight: math.min(760.0, MediaQuery.sizeOf(context).height * .92),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (widget.subtitle.isNotEmpty) subtitle,
              const SizedBox(height: 12),
              Flexible(child: SingleChildScrollView(child: content)),
              const SizedBox(height: 12),
              footer,
            ],
          ),
        ),
      ),
    );
  }
}
