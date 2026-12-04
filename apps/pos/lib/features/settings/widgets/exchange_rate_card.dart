import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../core/api_endpoint.dart';
import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../../core/user_permissions.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../sales/sales_register.dart';
import 'settings_row.dart';

class ExchangeRateCard extends StatelessWidget {
  const ExchangeRateCard({super.key, required this.register});
  final SalesRegister register;

  @override
  Widget build(BuildContext context) => Obx(() {
    final business = register.snapshot.value?['context']?['business'];
    final base = ExchangeRateDialog.baseCurrency(register);
    if (base == null) {
      return const SizedBox.shrink();
    }
    final current = exchangeRateLabel(
      '${business['secondary_exchange_rate']}',
      base,
    );
    return SettingsRow(
      icon: Icons.swap_horiz_rounded,
      title: 'change_exchange_rate'.tr,
      description: current ?? 'exchange_rate_scope'.tr,
      onTap: ExchangeRateDialog.canChange(register)
          ? () => ExchangeRateDialog.open(context, register)
          : null,
    );
  });
}

class ExchangeRateDialog extends StatefulWidget {
  static bool canChange(SalesRegister register) {
    final actor = register.operator.value;
    return actor != null &&
        !actor.accessRevoked &&
        register.snapshot.value != null &&
        allowsUserAction(
          register.context,
          actor.role,
          changeCurrencyExchangeRatePermission,
        );
  }

  static String? baseCurrency(SalesRegister register) {
    final base = register.snapshot.value?['context']?['business']?['currency'];
    return base == 'USD' || base == 'KHR' ? base as String : null;
  }

  static Future<void> open(BuildContext context, SalesRegister register) async {
    final base = baseCurrency(register);
    final setup = register.installation.value;
    final actor = register.operator.value;
    if (base == null || setup == null || actor == null || !canChange(register)) {
      return;
    }
    final business = register.snapshot.value!['context']['business'];
    final secondary =
        business['secondary_currency'] as String? ??
        (base == 'USD' ? 'KHR' : 'USD');
    bool currentSession() =>
        register.hasActiveOperator &&
        register.operator.value?.id == actor.id &&
        register.installation.value == setup;
    await showDialog<void>(
      context: context,
      builder: (_) => ExchangeRateDialog(
        base: base,
        secondary: secondary,
        currentRate: Obx(() {
          final info = register.snapshot.value?['context']?['business'];
          return Text(
            exchangeRateLabel(
                  '${info?['secondary_exchange_rate']}',
                  info?['currency'] as String? ?? base,
                ) ??
                '—',
          );
        }),
        onSave: (quote, key) async {
          if (!currentSession()) {
            throw const FormatException('SELECTION_CHANGED');
          }
          if (!canChange(register)) {
            throw const FormatException('PERMISSION_DENIED');
          }
          if (register.context['read_only'] == true) {
            throw const FormatException('READ_ONLY');
          }
          await register.access.withSession(
            register.api,
            actor.id,
            (token) => register.api.request(
              ApiEndpoint.exchangeRateSettings,
              token: token,
              method: 'POST',
              commandId: key,
              body: {'khr_per_usd': quote, 'base_currency': base},
            ),
            profileId: setup.profileId,
          );
          if (!currentSession()) return;
          final updated = await register.refreshExchangeRate();
          if (currentSession()) {
            register.message.value = updated
                ? 'exchange_rate_updated'
                : 'exchange_rate_refresh_pending';
          }
        },
      ),
    );
  }

  const ExchangeRateDialog({
    super.key,
    required this.base,
    required this.secondary,
    required this.currentRate,
    required this.onSave,
  });
  final String base, secondary;
  final Widget currentRate;
  final Future<void> Function(String quote, String idempotencyKey) onSave;

  @override
  State<ExchangeRateDialog> createState() => _ExchangeRateDialogState();
}

class _ExchangeRateDialogState extends State<ExchangeRateDialog> {
  final input = TextEditingController();
  final form = GlobalKey<FormState>();
  String? error, lastQuote, key;
  bool saving = false;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  String? validate(String? value) {
    final raw = value?.trim() ?? '';
    final plain = raw.replaceAll(',', '');
    if (plain.length <= 80 &&
        RegExp(r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d+)?$').hasMatch(raw)) {
      try {
        final (top, bottom) = exchangeRateRatio(plain);
        if (top >= bottom && top <= bottom * BigInt.from(1000000000)) {
          return null;
        }
      } on FormatException {
        return 'exchange_rate_range'.tr;
      }
    }
    return 'exchange_rate_range'.tr;
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    final quote = input.text.trim().replaceAll(',', '');
    if (quote != lastQuote) {
      lastQuote = quote;
      key = const Uuid().v4();
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.onSave(quote, key!);
      if (mounted) Navigator.of(context).pop();
    } catch (failure) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = switch (failure) {
          FormatException(:final message) => message.tr,
          PosApiError(status: 404) => 'SERVER_UPGRADE_REQUIRED'.tr,
          PosApiError(code: 'CONTROL_PAGE_DISABLED') =>
            'exchange_rate_disabled'.tr,
          PosApiError(:final code, :final message) when !failure.transient =>
            code.tr == code ? message : code.tr,
          _ => 'exchange_rate_retry'.tr,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text('change_exchange_rate'.tr),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'exchange_rate_currency_pair'.trParams({
                    'base': widget.base,
                    'secondary': widget.secondary,
                  }),
                ),
                const SizedBox(height: 14),
                Text(
                  'exchange_rate_current'.tr,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                DefaultTextStyle(
                  style: Theme.of(context).textTheme.titleMedium!,
                  child: widget.currentRate,
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: input,
                  enabled: !saving,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: 'exchange_rate_khr_per_usd'.tr,
                    hintText: '4100',
                    suffixText: 'KHR',
                    errorMaxLines: 2,
                  ),
                  validator: validate,
                  onFieldSubmitted: (_) => save(),
                ),
                const SizedBox(height: 12),
                Text(
                  'exchange_rate_scope'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: saving
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text('save'.tr),
        ),
      ]),
    ),
  );
}
