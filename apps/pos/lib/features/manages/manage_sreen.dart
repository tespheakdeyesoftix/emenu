import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/seating_labels.dart';
import '../register/register_controller.dart';
import '../table_plan/table_plan_controller.dart';
import 'manage_binding.dart';
import 'manage_catalog_tree_controller.dart';
import 'manage_category/manage_category_controller.dart';
import 'manage_category/manage_category_screen.dart';
import 'manage_pos_menu/manage_pos_menu_screen.dart';
import 'manage_service.dart';
import 'product_mangement/product_list.dart';
import 'table_management/manage_table_screen.dart';

class ManageScreen extends StatelessWidget {
  const ManageScreen({super.key, required this.register});
  final RegisterController register;

  void _openCatalogTree({required bool menus}) {
    if (!register.canManageProducts || register.installation.value == null) {
      return;
    }
    Get.to<void>(
      () => menus ? const ManagePosMenuScreen() : const ManageCategoryScreen(),
      binding: BindingsBuilder(() {
        Get.lazyPut<ManageCatalogTreeController>(() {
          final service = ManageService(register);
          return menus
              ? ManageCatalogTreeController(service, menus: true)
              : ManageCategoryController(service);
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    if (!register.canManageProducts) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 740;
                final cards = [
                  _ManageCard(
                    icon: Icons.inventory_2_outlined,
                    title: 'manage_products',
                    subtitle: 'manage_products_hint',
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
                  _ManageCard(
                    icon: Icons.people_outline,
                    title: 'manage_customers',
                    subtitle: 'manage_customers_hint',
                    onTap: () {
                      if (register.canManageProducts) {
                        register.selectTab(RegisterController.customersTab);
                      }
                    },
                  ),
                  _ManageCard(
                    icon: Icons.folder_outlined,
                    title: 'manage_categories',
                    subtitle: 'manage_categories_hint',
                    onTap: () => _openCatalogTree(menus: false),
                  ),
                  _ManageCard(
                    icon: Icons.menu_book_outlined,
                    title: 'manage_pos_menus',
                    subtitle: 'manage_pos_menus_hint',
                    onTap: () => _openCatalogTree(menus: true),
                  ),
                  if (ManageTableScreen.canOpen(register))
                    _ManageCard(
                      icon: Icons.table_restaurant_outlined,
                      title: 'manage_tables',
                      subtitle: 'manage_tables_hint',
                      onTap: () {
                        if (!ManageTableScreen.canOpen(register)) return;
                        final controller = Get.find<TablePlanController>();
                        if (controller.editing.value) return;
                        Get.to<void>(
                          () => ManageTableScreen(
                            register: register,
                            controller: controller,
                          ),
                        );
                      },
                    ),
                ];
                if (wide) {
                  const gap = 12.0;
                  final width = (constraints.maxWidth - gap) / 2;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final card in cards)
                        SizedBox(width: width, child: card),
                    ],
                  );
                }
                return Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: cards,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  });
}

class _ManageCard extends StatelessWidget {
  const _ManageCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon),
      ),
      title: Text(context.seatingText(title)),
      subtitle: Text(context.seatingText(subtitle)),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}
