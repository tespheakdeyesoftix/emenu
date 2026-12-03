import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'manage_binding.dart';
import 'product_mangement/product_list.dart';

class ManageScreen extends StatelessWidget {
  const ManageScreen({super.key, required this.register});
  final RegisterController register;

  @override
  Widget build(BuildContext context) => Obx(() {
    if (!register.canManageProducts) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                leading: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.inventory_2_outlined),
                ),
                title: Text('manage_products'.tr),
                subtitle: Text('manage_products_hint'.tr),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  if (register.canManageProducts &&
                      register.installation.value != null) {
                    Get.to<void>(
                      () => const ProductList(),
                      binding: ManageBinding(register),
                    );
                  }
                },
              ),
            ),
          ),
        ),
      ],
    );
  });
}
