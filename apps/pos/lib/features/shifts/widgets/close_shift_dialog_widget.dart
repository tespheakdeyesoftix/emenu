import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../../../core/register_shift_reports.dart';
import '../../../global.dart';
import '../../../helpers/helper.dart';
import '../../../shared/forms/app_text_field.dart';
import '../../../ui/shared_widgets.dart';

class CloseShiftDialogWidget extends StatefulWidget {
  const CloseShiftDialogWidget({
    super.key,
    required this.rows,
    required this.subtitle,
    required this.pendingBills,
    this.review = false,
    this.initial = const {},
    this.changed = false,
  });

  final List<Json> rows;
  final String subtitle;
  final int pendingBills;
  final bool review, changed;
  final Map<String, int> initial;

  @override
  State<CloseShiftDialogWidget> createState() => _CloseShiftDialogWidgetState();
}

class _CloseShiftDialogWidgetState extends State<CloseShiftDialogWidget> {
  final inputs = <String, TextEditingController>{};
  bool acknowledged = false;
  bool invalid = false;

  static const amounts = {
    'opening_minor': 'opening_cash',
    'sales_minor': 'shift_net_payments',
    'cash_in_minor': 'cash_in',
    'cash_out_minor': 'cash_out',
    'expected_minor': 'expected',
  };

  @override
  void initState() {
    super.initState();
    if (!widget.review) {
      for (final row in widget.rows) {
        final key = shiftCountKey(row);
        final previous = widget.initial[key];
        inputs[key] = TextEditingController(
          text: previous == null
              ? ''
              : amountInputValue(previous, row['currency'] as String),
        );
      }
    }
  }

  @override
  void dispose() {
    for (final input in inputs.values) {
      input.dispose();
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
      if (widget.pendingBills == 0 || acknowledged) {
        Navigator.pop(context, true);
      }
      return;
    }
    if (widget.rows.any((row) => actual(row) == null)) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(context, [
      for (final row in widget.rows)
        <String, dynamic>{
          'payment_type_id': row['payment_type_id'],
          'currency': row['currency'],
          'declared_minor': actual(row)!,
        },
    ]);
  }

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
        hintText: currency == 'USD' ? '0.00' : '0',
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
    final detailed =
        widget.review || widget.rows.any((row) => expected(row) != null);
    final columns = {
      'tender': 'payment_type',
      if (detailed) ...amounts,
      'actual': 'shift_declared',
      if (detailed) 'variance': 'shift_variance',
    };
    if (width < 860 && detailed) {
      return Column(
        spacing: 8,
        children: [
          for (final row in widget.rows)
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
                      Row(
                        children: [
                          Expanded(child: Text(field.value.tr)),
                          SizedBox(width: 132, child: cell(row, field.key)),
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
        columns.keys.toList().indexOf('actual'): FixedColumnWidth(
          widget.review ? 96 : 134,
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
        for (final row in widget.rows)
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

  @override
  Widget build(BuildContext context) {
    final pending = widget.pendingBills > 0;
    final colors = Theme.of(context).colorScheme;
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
              Text(
                (widget.review ? 'shift_review_count' : 'close_shift').tr,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (widget.subtitle.isNotEmpty)
                Text(
                  widget.subtitle,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if (widget.changed)
                        const RegisterNotice('RECONCILIATION_CHANGED'),
                      if (pending)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                color: colors.onErrorContainer,
                              ),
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
                          ),
                        ),
                      if (!widget.review) Text('shift_count_instructions'.tr),
                      LayoutBuilder(
                        builder: (_, constraints) =>
                            breakdown(constraints.maxWidth),
                      ),
                      if (widget.review && pending)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text('shift_acknowledge_unpaid'.tr),
                          value: acknowledged,
                          onChanged: (value) =>
                              setState(() => acknowledged = value == true),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('back'.tr),
                  ),
                  if (widget.review)
                    OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text('shift_recount'.tr),
                    ),
                  FilledButton(
                    style: widget.review && pending
                        ? FilledButton.styleFrom(
                            backgroundColor: colors.error,
                            foregroundColor: colors.onError,
                          )
                        : null,
                    onPressed: widget.review && pending && !acknowledged
                        ? null
                        : proceed,
                    child: Text(
                      (widget.review
                              ? (pending ? 'shift_close_anyway' : 'close_shift')
                              : 'shift_review_count')
                          .tr,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
