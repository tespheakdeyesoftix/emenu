import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pricing.dart';
import '../../../../helpers/helper.dart';
import '../../../../shared/forms/category_picker_field.dart';
import '../../../sales/sale/catalog_navigation.dart';
import '../add_product_controller.dart';
import 'product_code_scanner.dart';
import 'product_menu_picker.dart';
import 'product_name_languages_button.dart';

class AddProductDetails extends StatelessWidget {
  const AddProductDetails(this.controller, {required this.enabled, super.key});

  final AddProductController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final automaticCode = c.automaticCode;
    final showOtherNames = c.showOtherNames.value;
    final code = TextFormField(
      key: const ValueKey('product-code'),
      controller: c.code,
      enabled: enabled,
      maxLength: 64,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: 'manage_sort_code'.tr,
        prefixIcon: const Icon(Icons.tag),
        suffixIcon: IconButton(
          tooltip: 'manage_scan_code'.tr,
          icon: const Icon(Icons.qr_code_scanner_rounded),
          onPressed: enabled
              ? () async {
                  FocusManager.instance.primaryFocus?.unfocus();
                  final result = await scanProductCode(context);
                  if (result != null && context.mounted && c.service.allowed) {
                    c.code.text = result;
                  }
                }
              : null,
        ),
        counterText: '',
        hintText: automaticCode ? 'manage_code_automatic'.tr : null,
        helperText: automaticCode ? 'manage_code_series_hint'.tr : null,
        helperMaxLines: 3,
      ),
      validator: (input) {
        final value = input?.trim() ?? '';
        if (value.length > 64) return 'manage_code_too_long'.tr;
        return value.isEmpty && !automaticCode
            ? 'manage_code_required'.tr
            : null;
      },
    );
    final price = TextFormField(
      key: const ValueKey('product-price'),
      controller: c.price,
      enabled: enabled,
      keyboardType: TextInputType.numberWithOptions(
        decimal: c.currency == 'USD',
      ),
      decoration: InputDecoration(
        labelText: 'manage_selling_price'.tr,
        suffixText: c.currency,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: c.currency == 'USD' ? '0.00' : '0',
      ),
      validator: (v) =>
          parseAmount(v ?? '', c.currency) == null ? 'INVALID_AMOUNT'.tr : null,
    );
    return _FormCard(
      title: 'manage_product_details',
      children: [
        _nameField(
          key: const ValueKey('product-name'),
          label: 'sell_sort_product_name',
          controller: c.name,
          focus: c.nameFocus,
          required: true,
          suffixIcon: ProductNameLanguagesButton(
            expanded: showOtherNames,
            onPressed: enabled
                ? () => c.showOtherNames.value = !showOtherNames
                : null,
          ),
        ),
        if (showOtherNames) ...[
          _nameField(label: 'pd_name_en', controller: c.nameEn),
          _nameField(label: 'pd_name_zh', controller: c.nameZh),
        ],
        LayoutBuilder(
          builder: (_, box) => box.maxWidth >= 460
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Expanded(child: code),
                    Expanded(child: price),
                  ],
                )
              : Column(spacing: 12, children: [code, price]),
        ),
      ],
    );
  });

  Widget _nameField({
    Key? key,
    required String label,
    required TextEditingController controller,
    FocusNode? focus,
    bool required = false,
    Widget? suffixIcon,
  }) => TextFormField(
    key: key,
    controller: controller,
    focusNode: focus,
    enabled: enabled,
    maxLength: 250,
    textInputAction: TextInputAction.next,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(
      labelText: label.tr,
      counterText: '',
      suffixIcon: suffixIcon,
    ),
    validator: required
        ? (v) =>
              (v ?? '').trim().isEmpty ? 'open_product_name_required'.tr : null
        : null,
  );
}

class AddProductCategory extends StatelessWidget {
  const AddProductCategory(this.controller, {required this.enabled, super.key});

  final AddProductController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    return _FormCard(
      title: 'sell_sort_category',
      children: [
        CategoryPickerField(
          categories: c.categories.toList(),
          value: c.category.value,
          showLabel: false,
          onChanged: enabled && !c.loading.value && c.categories.isNotEmpty
              ? (id) => c.category.value = id
              : null,
          validator: (v) => v == null ? 'manage_select_category'.tr : null,
        ),
        if (c.loading.value)
          const LinearProgressIndicator()
        else if (c.categoryError.value case final error?) ...[
          Text(error),
          TextButton(
            onPressed: enabled ? c.loadOptions : null,
            child: Text('retry'.tr),
          ),
        ] else if (c.categories.isEmpty)
          Text('manage_no_categories'.tr),
      ],
    );
  });
}

class AddProductMenus extends StatelessWidget {
  const AddProductMenus(this.controller, {required this.enabled, super.key});

  final AddProductController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final tree = CatalogNavigation({'nodes': c.menus.toList()});
    final selected = c.selectedMenus.toList();
    return _FormCard(
      title: 'pd_menus',
      children: [
        if (selected.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final id in selected)
                InputChip(
                  label: Text(
                    tree.pathTo(id).map(catalogLabel).join(' › '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onDeleted: enabled ? () => c.selectedMenus.remove(id) : null,
                ),
            ],
          ),
        if (!tree.nodes.any((menu) => menu['parent_id'] != null))
          Text('pd_no_menus'.tr)
        else
          OutlinedButton.icon(
            icon: const Icon(Icons.menu_book_outlined),
            label: Text('pd_assign_menu'.tr),
            onPressed: enabled
                ? () async {
                    final result = await chooseProductMenus(
                      context,
                      tree: tree,
                      selected: selected,
                    );
                    if (result != null &&
                        context.mounted &&
                        c.service.allowed) {
                      c.selectedMenus.assignAll(result);
                    }
                  }
                : null,
          ),
      ],
    );
  });
}

class AddProductPhoto extends StatelessWidget {
  const AddProductPhoto(this.controller, {required this.enabled, super.key});

  final AddProductController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Obx(() {
    final photo = controller.photo.value;
    final theme = Theme.of(context);
    Future<void> pickPhoto() => controller.pickPhoto(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          spacing: 16,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox.square(
                dimension: 76,
                child: photo == null
                    ? ColoredBox(
                        color: theme.colorScheme.surfaceContainer,
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          color: theme.colorScheme.onSurfaceVariant,
                          size: 30,
                        ),
                      )
                    : Image.memory(photo, fit: BoxFit.cover),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text('manage_photo'.tr, style: theme.textTheme.titleMedium),
                  Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: enabled ? pickPhoto : null,
                        child: Text(
                          (photo == null
                                  ? 'customer_upload_photo'
                                  : 'manage_change_photo')
                              .tr,
                        ),
                      ),
                      if (photo != null)
                        IconButton(
                          tooltip: 'customer_remove_photo'.tr,
                          onPressed: enabled ? controller.removePhoto : null,
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  });
}

class _FormCard extends StatelessWidget {
  const _FormCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(title.tr, style: Theme.of(context).textTheme.titleMedium),
          ...children,
        ],
      ),
    ),
  );
}
