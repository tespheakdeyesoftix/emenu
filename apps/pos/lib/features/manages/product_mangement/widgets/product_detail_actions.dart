import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../helpers/helper.dart';
import '../product_detail_controller.dart';

enum _ProductAction { delete }

class ProductDetailActions extends StatelessWidget {
  const ProductDetailActions(
    this.controller, {
    super.key,
    required this.enabled,
  });

  final ProductDetailController controller;
  final bool enabled;

  Future<void> _delete(BuildContext context) async {
    if (!controller.editable) return;
    final confirmed = await _confirm(
      context,
      title: 'pd_delete_product'.tr,
      message: 'pd_delete_product_confirm'.trParams({
        'product': catalogLabel(controller.product),
      }),
      action: 'pd_delete_product'.tr,
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;

    final result = await controller.deleteProduct();
    if (!context.mounted ||
        controller.isClosed ||
        !controller.service.allowed) {
      return;
    }
    switch (result) {
      case ProductDeletion.deleted:
        _showSuccess(context, 'pd_product_deleted');
        Navigator.of(context).pop();
      case ProductDeletion.inUse:
        final published = productFlag(controller.product['is_available']);
        final unpublish = await _confirm(
          context,
          title: 'pd_product_in_use'.tr,
          message:
              (published
                      ? 'pd_product_in_use_offer'
                      : 'pd_product_in_use_hidden')
                  .tr,
          action: published ? 'pd_unpublish_product'.tr : null,
        );
        if (!unpublish || !context.mounted || !controller.editable) return;
        final saved = await controller.unpublish();
        if (!context.mounted ||
            controller.isClosed ||
            !controller.service.allowed) {
          return;
        }
        if (saved) {
          _showSuccess(context, 'pd_product_unpublished');
        } else {
          _showFailure(context);
        }
      case ProductDeletion.failed:
        _showFailure(context);
    }
  }

  void _showFailure(BuildContext context) {
    final error = controller.editError.value;
    if (error == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error),
        action: controller.stale.value
            ? SnackBarAction(label: 'refresh'.tr, onPressed: controller.reload)
            : null,
      ),
    );
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    String? action,
    bool destructive = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text((action == null ? 'close' : 'cancel').tr),
          ),
          if (action != null)
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(dialog).colorScheme.error,
                      foregroundColor: Theme.of(dialog).colorScheme.onError,
                    )
                  : null,
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(action),
            ),
        ],
      ),
    );
    return confirmed == true;
  }

  void _showSuccess(BuildContext context, String label) {
    final message = controller.catalogRefreshNeeded
        ? '${label.tr}. ${'pd_product_catalog_refresh_failed'.tr}'
        : label.tr;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<_ProductAction>(
    enabled: enabled,
    tooltip: 'pd_product_actions'.tr,
    icon: const Icon(Icons.more_vert),
    onSelected: (_) => _delete(context),
    itemBuilder: (context) => [
      PopupMenuItem(
        value: _ProductAction.delete,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.delete_outline),
          title: Text('pd_delete_product'.tr),
        ),
      ),
    ],
  );
}
