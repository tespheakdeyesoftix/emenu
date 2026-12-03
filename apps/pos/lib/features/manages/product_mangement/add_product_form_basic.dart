import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pricing.dart';
import '../../../shared/forms/category_picker_field.dart';
import 'add_product_controller.dart';

class AddProductFormBasic extends GetView<AddProductController> {
  const AddProductFormBasic({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final busy = c.saving.value || c.picking.value;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final code = TextFormField(
      key: const ValueKey('product-code'),
      controller: c.code,
      enabled: !busy,
      maxLength: 64,
      textInputAction: TextInputAction.next,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(
        labelText: 'sell_sort_product_code'.tr,
        prefixIcon: const Icon(Icons.tag),
        counterText: '',
        hintText: c.automaticCode ? 'manage_code_automatic'.tr : null,
        helperText: c.automaticCode ? 'manage_code_series_hint'.tr : null,
      ),
      validator: (v) => (v ?? '').trim().isEmpty && !c.automaticCode
          ? 'manage_code_required'.tr
          : null,
    );
    final price = TextFormField(
      key: const ValueKey('product-price'),
      controller: c.price,
      enabled: !busy,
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
    return PopScope(
      canPop: !c.saving.value,
      child: Scaffold(
        appBar: AppBar(title: Text('manage_add_product'.tr)),
        body: !c.service.allowed
            ? Center(child: Text('PERMISSION_DENIED'.tr))
            : SafeArea(
                top: false,
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: Form(
                              key: c.form,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Card(
                                    margin: EdgeInsets.zero,
                                    child: Padding(
                                      padding: const EdgeInsets.all(18),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        spacing: 16,
                                        children: [
                                          Text(
                                            'manage_product_details'.tr,
                                            style: theme.textTheme.titleMedium,
                                          ),
                                          TextFormField(
                                            key: const ValueKey('product-name'),
                                            controller: c.name,
                                            enabled: !busy,
                                            maxLength: 250,
                                            textInputAction:
                                                TextInputAction.next,
                                            textCapitalization:
                                                TextCapitalization.sentences,
                                            decoration: InputDecoration(
                                              labelText:
                                                  'sell_sort_product_name'.tr,
                                              counterText: '',
                                            ),
                                            validator: (v) =>
                                                (v ?? '').trim().isEmpty
                                                ? 'open_product_name_required'
                                                      .tr
                                                : null,
                                          ),
                                          LayoutBuilder(
                                            builder: (_, box) =>
                                                box.maxWidth >= 460
                                                ? Row(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Expanded(child: code),
                                                      const SizedBox(width: 12),
                                                      Expanded(child: price),
                                                    ],
                                                  )
                                                : Column(
                                                    spacing: 16,
                                                    children: [code, price],
                                                  ),
                                          ),
                                          CategoryPickerField(
                                            categories: c.categories.toList(),
                                            value: c.category.value,
                                            onChanged:
                                                busy ||
                                                    c.loading.value ||
                                                    c.categories.isEmpty
                                                ? null
                                                : (id) => c.category.value = id,
                                            validator: (v) => v == null
                                                ? 'manage_select_category'.tr
                                                : null,
                                          ),
                                          if (c.loading.value)
                                            const LinearProgressIndicator()
                                          else if (c.categoryError.value !=
                                              null) ...[
                                            Text(c.categoryError.value!),
                                            TextButton(
                                              onPressed: c.loadCategories,
                                              child: Text('retry'.tr),
                                            ),
                                          ] else if (c.categories.isEmpty)
                                            Text('manage_no_categories'.tr),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Card(
                                    margin: EdgeInsets.zero,
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Row(
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            child: SizedBox.square(
                                              dimension: 76,
                                              child: c.photo.value == null
                                                  ? ColoredBox(
                                                      color: colors
                                                          .surfaceContainer,
                                                      child: Icon(
                                                        Icons
                                                            .add_photo_alternate_outlined,
                                                        color: colors
                                                            .onSurfaceVariant,
                                                        size: 30,
                                                      ),
                                                    )
                                                  : Image.memory(
                                                      c.photo.value!,
                                                      fit: BoxFit.cover,
                                                    ),
                                            ),
                                          ),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'manage_photo'.tr,
                                                  style: theme
                                                      .textTheme
                                                      .titleMedium,
                                                ),
                                                const SizedBox(height: 6),
                                                Wrap(
                                                  spacing: 4,
                                                  children: [
                                                    OutlinedButton(
                                                      onPressed: busy
                                                          ? null
                                                          : c.pickPhoto,
                                                      child: Text(
                                                        (c.photo.value == null
                                                                ? 'customer_upload_photo'
                                                                : 'manage_change_photo')
                                                            .tr,
                                                      ),
                                                    ),
                                                    if (c.photo.value != null)
                                                      IconButton(
                                                        tooltip: 'customer_remove_photo'
                                                            .tr,
                                                        onPressed: busy
                                                            ? null
                                                            : c.removePhoto,
                                                        icon: const Icon(
                                                          Icons
                                                              .delete_outline_rounded,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Material(
                      color: colors.surface,
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(color: colors.outlineVariant),
                          ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (c.error.value != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Text(
                                      c.error.value!,
                                      style: TextStyle(color: colors.error),
                                    ),
                                  ),
                                FilledButton.icon(
                                  onPressed: busy || c.categories.isEmpty
                                      ? null
                                      : () async {
                                          if (await c.save() &&
                                              context.mounted &&
                                              ModalRoute.of(context)
                                                      ?.isCurrent ==
                                                  true) {
                                            Navigator.pop(context, true);
                                          }
                                        },
                                  icon: c.saving.value
                                      ? const SizedBox.square(
                                          dimension: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.check_rounded),
                                  label: Text('save'.tr),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  });
}
