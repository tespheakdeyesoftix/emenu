import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/detail_dialog.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../../core/api_endpoint.dart';
import '../../../core/bill_information.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../../../global.dart';
import '../../../helpers/helper.dart';
import '../../../shared/forms/app_text_field.dart';
import '../../../ui/shared_widgets.dart';
import '../../register/register_controller.dart';
import '../shift_report_ticket.dart' show formatShiftReportDate;

typedef _FloatTender = ({String id, String name, String currency});

Future<void> openWorkingDayWithConfirmation(
  BuildContext context,
  RegisterController controller,
) async {
  if (!context.mounted ||
      controller.snapshot.value == null ||
      !controller.needsWorkingDay) {
    return;
  }
  if (controller.mobileOrderMode) {
    controller.message.value = 'device_mode_wait_for_pos';
    return;
  }
  if (!controller.canOpenOperatingSession) {
    controller.message.value = 'shift_open_unavailable';
    return;
  }
  if (!controller.allowsStartingWorkingDay) {
    controller.message.value = 'shift_wait_for_day_operator';
    return;
  }

  final actor = controller.operator.value?.id;
  final profile = controller.installation.value?.profileId;
  final generation = controller.sales.billGeneration;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      scrollable: true,
      content: Text('shift_confirm_open_day'.tr),
      actions: dialogActions([
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text('cancel'.tr),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text('open_day'.tr),
        ),
      ]),
    ),
  );
  if (confirmed != true ||
      !context.mounted ||
      controller.snapshot.value == null ||
      actor != controller.operator.value?.id ||
      profile != controller.installation.value?.profileId ||
      generation != controller.sales.billGeneration ||
      !controller.needsWorkingDay) {
    return;
  }
  if (controller.mobileOrderMode) {
    controller.message.value = 'device_mode_wait_for_pos';
    return;
  }
  if (!controller.canOpenOperatingSession) {
    controller.message.value = 'shift_open_unavailable';
    return;
  }
  if (!controller.allowsStartingWorkingDay) {
    controller.message.value = 'shift_wait_for_day_operator';
    return;
  }
  await controller.operation(ApiEndpoint.workingDays, {});
}

Future<void> openRegisterOperatingSetup(
  BuildContext context,
  RegisterController controller, {
  bool confirmShift = false,
}) async {
  if (!context.mounted ||
      controller.snapshot.value == null ||
      !controller.needsOperatingSetup) {
    return;
  }
  final openShift = controller.needsCashierShift;
  String? blocker() {
    if (controller.mobileOrderMode) return 'device_mode_wait_for_pos';
    if (!controller.canOpenOperatingSession) return 'shift_open_unavailable';
    if (openShift) return controller.shiftOpeningPermissionMessage;
    return controller.allowsStartingWorkingDay
        ? null
        : 'shift_wait_for_day_operator';
  }

  if (blocker() case final warning?) {
    controller.message.value = warning;
    return;
  }
  if (confirmShift || !openShift) {
    final actor = controller.operator.value?.id;
    final profile = controller.installation.value?.profileId;
    final generation = controller.sales.billGeneration;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        content: Text(
          (openShift ? 'shift_confirm_open_for_sale' : 'shift_confirm_open_day')
              .tr,
        ),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text((openShift ? 'open_shift' : 'open_day').tr),
          ),
        ]),
      ),
    );
    if (confirmed != true ||
        !context.mounted ||
        controller.snapshot.value == null ||
        actor != controller.operator.value?.id ||
        profile != controller.installation.value?.profileId ||
        generation != controller.sales.billGeneration ||
        (openShift
            ? !controller.needsCashierShift
            : !controller.needsWorkingDay)) {
      return;
    }
    if (blocker() case final warning?) {
      controller.message.value = warning;
      return;
    }
  }

  if (openShift) {
    await OpenShiftDialogWidget.open(context, controller);
  } else {
    await controller.operation(ApiEndpoint.workingDays, {});
  }
}

class OpenShiftDialogWidget extends StatefulWidget {
  const OpenShiftDialogWidget._({
    required this.controller,
    required this.paymentTypes,
    required this.currency,
    required this.exchangeRate,
    required this.bottomSheet,
  });

  final RegisterController controller;
  final List<Json> paymentTypes;
  final String currency;
  final String exchangeRate;
  final bool bottomSheet;

  static Future<void> open(
    BuildContext context,
    RegisterController controller,
  ) async {
    if (!controller.canOpenOperatingSession || !controller.needsCashierShift) {
      return;
    }
    final warning = controller.shiftOpeningPermissionMessage;
    if (warning != null) {
      controller.message.value = warning;
      return;
    }
    final business = jsonObject(controller.context['business']);
    final paymentTypes = controller.paymentTypes
        .where(allowsCashFloat)
        .toList();
    final bottomSheet = usesFullScreenDetail(context);
    final form = OpenShiftDialogWidget._(
      controller: controller,
      paymentTypes: paymentTypes,
      currency: business['currency'] as String,
      exchangeRate: business['secondary_exchange_rate'].toString(),
      bottomSheet: bottomSheet,
    );
    if (bottomSheet) {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        builder: (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: form,
        ),
      );
    } else {
      await showDialog<void>(context: context, builder: (_) => form);
    }
  }

  @override
  State<OpenShiftDialogWidget> createState() => _OpenShiftDialogWidgetState();
}

class _OpenShiftDialogWidgetState extends State<OpenShiftDialogWidget> {
  RegisterController get _controller => widget.controller;
  late final String? _operatorId;
  late final String? _profileId;
  bool _saving = false;
  String? _error;
  late final List<_FloatTender> _tenders = [
    for (final type in widget.paymentTypes)
      for (final currency in paymentCurrencies(type))
        (
          id: type['id'] as String,
          name: type['name'] as String,
          currency: currency,
        ),
  ];
  late final _amounts = [for (final _ in _tenders) TextEditingController()];
  final _note = TextEditingController();

  bool get _sameRegister =>
      _operatorId != null &&
      _operatorId == _controller.operator.value?.id &&
      _profileId == _controller.installation.value?.profileId &&
      _controller.snapshot.value != null;

  @override
  void initState() {
    super.initState();
    _operatorId = _controller.operator.value?.id;
    _profileId = _controller.installation.value?.profileId;
  }

  @override
  void dispose() {
    for (final controller in _amounts) {
      controller.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  Future<void> _openKeypad(int index, _FloatTender tender) async {
    final input = _amounts[index];
    final decimal = tender.currency == 'USD';
    final units = decimal ? 100 : 1;
    final current = parseAmount(input.text, tender.currency);
    final value = await app.input_number(
      title: tender.name,
      label: tender.currency,
      value: current == null ? null : (decimal ? current / units : current),
      isFloat: decimal,
      decimalPlaces: decimal ? 2 : 0,
      min: 0,
      max: decimal ? maxPosAmount / units : maxPosAmount,
    );
    if (!mounted || value == null) return;
    setState(() {
      input.text = amountInputValue((value * units).round(), tender.currency);
    });
  }

  Future<void> _save(
    String businessDate,
    List<Json> entries,
    String note,
  ) async {
    if (_saving || !_sameRegister) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    var saved = false;
    try {
      saved = await _controller.openCashierShift({
        'opening_cash': entries,
        if (note.isNotEmpty) 'note': note,
      }, businessDate: businessDate);
    } catch (error) {
      _controller.showError(error);
    }
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = _controller.message.value ?? 'LOCAL_ERROR';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = <Json>[];
    final invalid = <int>{};
    for (final (index, tender) in _tenders.indexed) {
      final input = _amounts[index].text.trim();
      final amount = input.isEmpty ? 0 : parseAmount(input, tender.currency);
      if (amount == null) {
        invalid.add(index);
      } else if (amount > 0) {
        entries.add({
          'payment_type_id': tender.id,
          'currency': tender.currency,
          'amount_minor': amount,
        });
      }
    }
    int? total;
    if (invalid.isEmpty) {
      try {
        total = paymentTotal(
          entries: entries,
          paymentTypes: widget.paymentTypes,
          primary: widget.currency,
          rate: widget.exchangeRate,
        );
      } on FormatException {
        total = null;
      }
    }
    final theme = Theme.of(context);
    final note = _note.text.trim();
    final noteTooLong = note.length > 500;
    final businessDate = _sameRegister
        ? _controller.operatingContext['business_date'] as String
        : null;
    final date = parseBillDate(businessDate);
    final title = 'open_shift'.tr;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.calendar_today_outlined),
          title: Text('shift_business_date'.tr),
          subtitle: Text(
            date == null ? 'shift_unavailable'.tr : formatShiftReportDate(date),
          ),
        ),
        if (_sameRegister && _controller.needsWorkingDay)
          Text('shift_opening_includes_day'.tr),
        if (_error != null) RegisterNotice(_error),
        if (_tenders.isNotEmpty) ...[
          Text('shift_opening_instructions'.tr),
          for (final (index, tender) in _tenders.indexed)
            AppTextField(
              controller: _amounts[index],
              enabled: !_saving,
              keyboardType: TextInputType.numberWithOptions(
                decimal: tender.currency == 'USD',
              ),
              decoration: InputDecoration(
                labelText: '${tender.name} · ${tender.currency}',
                hintText: tender.currency == 'USD' ? '0.00' : '0',
                suffixIcon: IconButton(
                  tooltip: 'open_number_keypad'.tr,
                  icon: const Icon(Icons.dialpad_rounded),
                  onPressed: _saving ? null : () => _openKeypad(index, tender),
                ),
                errorText: invalid.contains(index) ? 'INVALID_AMOUNT'.tr : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
        ],
        ListTile(
          dense: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          tileColor: theme.colorScheme.surfaceContainerHighest,
          title: Text('${'shift_opening_total'.tr} · ${widget.currency}'),
          trailing: Text(
            total == null ? '—' : total.toMinorCurrency(widget.currency),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        AppTextField(
          controller: _note,
          enabled: !_saving,
          decoration: InputDecoration(
            labelText: 'shift_optional_note'.tr,
            errorText: noteTooLong ? 'cart_note_too_long'.tr : null,
          ),
          maxLength: 500,
          maxLines: 2,
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
    final actions = [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: Text('back'.tr),
      ),
      RegisterButton(
        'save',
        onPressed:
            _saving || businessDate == null || total == null || noteTooLong
            ? null
            : () => _save(businessDate, entries, note),
      ),
    ];
    return PopScope(
      canPop: !_saving,
      child: widget.bottomSheet
          ? SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          Text(title, style: theme.textTheme.titleLarge),
                          content,
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: DialogActionBar(children: actions),
                  ),
                ],
              ),
            )
          : AlertDialog(
              scrollable: true,
              title: Text(title),
              content: SizedBox(width: 420, child: content),
              actions: dialogActions(actions),
            ),
    );
  }
}
