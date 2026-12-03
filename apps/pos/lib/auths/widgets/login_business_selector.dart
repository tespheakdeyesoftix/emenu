import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../login_controller.dart';
import 'add_business_dialog.dart';

class LoginBusinessSelector extends GetView<LoginController> {
  const LoginBusinessSelector({super.key});

  static const _addBusiness = '';

  Future<void> _choose(BuildContext context, String slug) async {
    final login = controller;
    if (slug != _addBusiness) {
      await login.switchBusiness(slug);
      return;
    }
    final selection = await showDialog<BusinessSwitchSelection>(
      context: context,
      builder: (_) => const AddBusinessDialog(),
    );
    if (selection == null || !context.mounted || login.isClosed) return;
    await login.switchBusiness(
      selection.slug,
      identifier: selection.identifier,
      password: selection.password,
    );
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final slug = controller.businessSlug;
    if (slug == null) return const SizedBox.shrink();
    final canSwitch = controller.canSwitchBusiness;
    final maxWidth = (MediaQuery.sizeOf(context).width * .43).clamp(
      90.0,
      260.0,
    );
    final label = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Flexible(
              child: Text(
                controller.businessLabel(slug),
                style: Theme.of(context).textTheme.labelLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (canSwitch) const Icon(Icons.arrow_drop_down, size: 20),
          ],
        ),
      ),
    );
    if (!canSwitch) return label;
    return PopupMenuButton<String>(
      tooltip: 'switch_business'.tr,
      enabled: !controller.busy,
      onSelected: (slug) => _choose(context, slug),
      itemBuilder: (context) {
        final saved = controller.register.businessRegisters?.alternatives ?? [];
        return [
          for (final alternative in saved)
            PopupMenuItem(
              value: alternative,
              child: Obx(
                () => Text(
                  controller.businessLabel(alternative),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          if (saved.isNotEmpty) const PopupMenuDivider(),
          PopupMenuItem(
            value: _addBusiness,
            child: Row(
              spacing: 10,
              children: [
                const Icon(Icons.add_business_outlined, size: 20),
                Flexible(child: Text('add_another_business'.tr)),
              ],
            ),
          ),
        ];
      },
      child: SizedBox(height: kMinInteractiveDimension, child: label),
    );
  });
}
