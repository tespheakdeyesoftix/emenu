import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../helpers/helper.dart';
import '../product_controller.dart';

class ProductCatalogSidebar extends GetView<ProductController> {
  const ProductCatalogSidebar({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final filters = controller.filters.value;
    final tree = controller.categoryTree;
    final expanded = controller.expandedCategories.toSet();
    final rows = tree.treeRows(expanded, maxDepth: null);
    final theme = Theme.of(context);

    return Align(
      alignment: Alignment.topCenter,
      child: Card.outlined(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListView.builder(
          shrinkWrap: true,
          primary: false,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          itemCount: rows.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                child: Text(
                  'catalog_home'.tr,
                  style: theme.textTheme.titleMedium,
                ),
              );
            }
            final row = index == 1 ? null : rows[index - 2];
            final id = row?.node['id'] as String?;
            final label = row == null
                ? 'manage_all_categories'.tr
                : catalogLabel(row.node);
            final folder = id != null && tree.childrenOf(id).isNotEmpty;
            return ListTile(
              dense: true,
              selected: filters.categoryId == id,
              selectedColor: theme.colorScheme.onSecondaryContainer,
              selectedTileColor: theme.colorScheme.secondaryContainer,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              contentPadding: EdgeInsetsDirectional.only(
                start: 12 + 12.0 * (row?.depth ?? 0).clamp(0, 5),
                end: 8,
              ),
              minLeadingWidth: 18,
              horizontalTitleGap: 10,
              leading: Icon(
                id == null
                    ? Icons.grid_view_rounded
                    : folder
                    ? Icons.folder_outlined
                    : Icons.label_outline_rounded,
                size: 18,
              ),
              title: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: folder
                  ? IconButton(
                      tooltip: expanded.contains(id)
                          ? MaterialLocalizations.of(context)
                                .expandedIconTapHint
                          : MaterialLocalizations.of(context)
                                .collapsedIconTapHint,
                      onPressed: () => controller.toggleCategoryFolder(id),
                      icon: Icon(
                        expanded.contains(id)
                            ? Icons.expand_more
                            : Icons.chevron_right,
                        size: 18,
                      ),
                    )
                  : null,
              onTap: () => controller.setFilters(
                controller.filters.value.withCategory(id),
              ),
            );
          },
        ),
      ),
    );
  });
}
