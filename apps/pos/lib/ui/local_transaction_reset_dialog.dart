import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../shared/dialog_action_bar.dart';
import '../core/register_database.dart';
import '../features/register/register_controller.dart';
import '../features/sales/sale/sale_service.dart';

Future<void> showLocalTransactionReset(
  BuildContext context,
  RegisterController register,
) async {
  final setup = register.installation.value;
  final actor = register.operator.value;
  if (setup == null ||
      actor == null ||
      !register.canAccessSettings ||
      register.paired.value) {
    return;
  }
  try {
    await register.sales.flushCart(persistCurrent: true);
    final preview = await register.database.localResetPreview();
    if (!context.mounted ||
        register.installation.value != setup ||
        register.operator.value != actor) {
      return;
    }
    var typed = '';
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: Text('local_reset_title'.tr),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Text(
                'local_reset_warning'.trParams({
                  'business': setup.businessSlug,
                }),
              ),
              Text(
                'local_reset_counts'.trParams({
                  'sales': '${preview.sales}',
                  'held': '${preview.held}',
                  'drafts': '${preview.drafts}',
                  'queued': '${preview.queued}',
                }),
              ),
              Text(
                'local_reset_confirm'.trParams({
                  'business': setup.businessSlug,
                }),
              ),
              TextField(
                autocorrect: false,
                onChanged: (value) => update(() => typed = value),
                decoration: InputDecoration(
                  labelText: 'local_reset_business'.tr,
                ),
              ),
            ],
          ),
          actions: dialogActions([
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('cancel'.tr),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: typed == setup.businessSlug
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: Text('local_reset_action'.tr),
            ),
          ]),
        ),
      ),
    );
    if (approved != true || !context.mounted) return;
    final path = await register.resetLocalTransactions(
      preview,
      typed,
      setup,
      actor.id,
    );
    if (path == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('local_reset_done'.tr),
        content: SelectableText('local_reset_next'.trParams({'path': path})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('close'.tr),
          ),
        ],
      ),
    );
  } catch (error) {
    register.showError(error);
  }
}
