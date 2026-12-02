import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../register/register_controller.dart';

class CurrencyRoundingCard extends StatelessWidget {
  const CurrencyRoundingCard({super.key, required this.register});
  final RegisterController register;

  @override
  Widget build(BuildContext context) => Obx(
    () => Card(
      child: ListTile(
        leading: const Icon(Icons.currency_exchange),
        title: Text('currency_rounding'.tr),
        subtitle: Text('currency_rounding_hint'.tr),
        trailing: const Icon(Icons.chevron_right),
        onTap: register.canAccessSettings
            ? () => showDialog<void>(
                context: context,
                builder: (_) => _RoundingDialog(register),
              )
            : null,
      ),
    ),
  );
}

class _RoundingDialog extends StatefulWidget {
  const _RoundingDialog(this.register);
  final RegisterController register;
  @override
  State<_RoundingDialog> createState() => _RoundingDialogState();
}

class _RoundingDialogState extends State<_RoundingDialog> {
  late final actor = widget.register.operator.value?.id;
  late final setup = widget.register.installation.value;
  int? version;
  bool enabled = false, busy = true;
  String? error;
  bool get current =>
      widget.register.canAccessSettings &&
      widget.register.operator.value?.id == actor &&
      widget.register.installation.value?.profileId == setup?.profileId &&
      widget.register.installation.value?.businessId == setup?.businessId;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<Json> request({Json? body}) async {
    if (!current) throw const FormatException('PERMISSION_DENIED');
    final register = widget.register;
    if ((register.context['capabilities'] as Map?)?['currency_rounding'] !=
        true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    if (!register.online.value) {
      throw const FormatException('online_internet_required');
    }
    final result = await register.access.withSession(
      register.api,
      actor!,
      (token) => register.api.request(
        '/settings/currency-rounding',
        token: token,
        method: body == null ? 'GET' : 'PUT',
        body: body,
      ),
      profileId: setup!.profileId,
    );
    if (!current) throw const FormatException('SELECTION_CHANGED');
    return result;
  }

  Future<void> load() async {
    try {
      final result = await request();
      if (!mounted) return;
      setState(() {
        enabled = result['enabled'] == true;
        version = result['version'] as int;
      });
    } catch (failure) {
      if (mounted) setState(() => error = _error(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _error(Object failure) => failure is FormatException
      ? failure.message.toString()
      : failure is PosApiError
      ? failure.code
      : 'currency_rounding_save_failed';

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await request(body: {'enabled': enabled, 'version': version});
      await widget.register.refreshRegister();
      if (mounted) Navigator.pop(context);
    } catch (failure) {
      if (mounted) {
        setState(() {
          error = _error(failure);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text('currency_rounding'.tr),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('currency_rounding_hint'.tr),
              SwitchListTile(
                title: Text('currency_rounding_enable'.tr),
                value: enabled,
                onChanged: busy || version == null
                    ? null
                    : (value) => setState(() => enabled = value),
              ),
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Text(
                  error!.tr,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        FilledButton(
          onPressed: busy || version == null ? null : save,
          child: Text('save'.tr),
        ),
      ],
    ),
  );
}
