import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../helpers/helper.dart';
import '../../../../shared/customer_avatar.dart';
import '../../../customers/customer_controller.dart';
import '../../sale_controller.dart';

class CartCustomer extends GetView<SaleController> {
  const CartCustomer({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final service = controller.service;
    final customer = service.selectedCustomer;
    final String? waiting = service.commandPending.value
        ? 'STORE_COMMAND_PENDING'.tr
        : service.busy.value
        ? 'loading'.tr
        : null;
    final canOpen = waiting == null;
    final editor = Get.isRegistered<CustomerController>()
        ? Get.find<CustomerController>()
        : null;
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: const ValueKey('cart-customer-picker'),
              onTap: canOpen ? () => controller.chooseCustomer(context) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  spacing: 8,
                  children: [
                    CustomerAvatar(customer: customer, size: 30),
                    Expanded(
                      child: _CustomerIdentity(
                        label: waiting ?? 'customer'.tr,
                        name: customer == null
                            ? 'default_customer'.tr
                            : catalogLabel(customer),
                        reference:
                            (customer?['customer_code'] ??
                                    customer?['external_reference'])
                                ?.toString()
                                .trim(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _CustomerAction(
                  icon: Icons.add_rounded,
                  tooltip: 'add_customer',
                  onPressed: editor != null && canOpen
                      ? () => controller.addCustomer(context, editor)
                      : null,
                ),
                _CustomerAction(
                  icon: Icons.qr_code_scanner_rounded,
                  tooltip: 'scan_customer',
                  onPressed: canOpen
                      ? () => controller.scanCustomer(context)
                      : null,
                ),
                if (service.hasCustomCustomer)
                  _CustomerAction(
                    icon: Icons.close_rounded,
                    tooltip: 'reset_customer',
                    onPressed: service.cartEditable
                        ? () => service.selectCustomer(null)
                        : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  });
}

class _CustomerIdentity extends StatelessWidget {
  const _CustomerIdentity({
    required this.label,
    required this.name,
    this.reference,
  });

  final String label, name;
  final String? reference;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final type = theme.textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: type.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          name,
          style: type.titleSmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (reference != null && reference!.isNotEmpty)
          Text(
            reference!,
            style: type.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}

class _CustomerAction extends StatelessWidget {
  const _CustomerAction({
    required this.icon,
    required this.tooltip,
    this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip.tr,
    onPressed: onPressed,
    icon: Icon(icon, size: 19),
    padding: const EdgeInsets.all(8),
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    visualDensity: VisualDensity.standard,
  );
}
