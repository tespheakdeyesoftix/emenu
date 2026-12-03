import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../shared/forms/category_picker_field.dart';
import 'product_list_options.dart';

Future<T?> _showOptions<T>(BuildContext context, Widget child) {
  FocusManager.instance.primaryFocus?.unfocus();
  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * .85,
        ),
        child: child,
      ),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (ctx) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: MediaQuery.sizeOf(ctx).height * .85,
        ),
        child: child,
      ),
    ),
  );
}

Future<ProductSort?> showProductSort(
  BuildContext context,
  ProductSort selected,
) => _showOptions<ProductSort>(context, _SortOptions(selected));

Future<ProductFilters?> showProductFilters(
  BuildContext context, {
  required ProductFilters selected,
  required List<Json> categories,
  required List<Json> revenueGroups,
}) => _showOptions<ProductFilters>(
  context,
  _FilterOptions(
    selected: selected,
    categories: categories,
    revenueGroups: revenueGroups,
  ),
);

class _OptionsTitle extends StatelessWidget {
  const _OptionsTitle(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(label.tr, style: Theme.of(context).textTheme.titleLarge),
        ),
        const CloseButton(),
      ],
    ),
  );
}

class _SortOptions extends StatelessWidget {
  const _SortOptions(this.selected);
  final ProductSort selected;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _OptionsTitle('manage_sort_by'),
        Flexible(
          child: RadioGroup<ProductSort>(
            groupValue: selected,
            onChanged: (value) => Navigator.pop(context, value),
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              itemCount: ProductSort.values.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final sort = ProductSort.values[i];
                return RadioListTile<ProductSort>(
                  value: sort,
                  title: Text(sort.label.tr),
                  controlAffinity: ListTileControlAffinity.trailing,
                );
              },
            ),
          ),
        ),
      ],
    ),
  );
}

class _FilterOptions extends StatefulWidget {
  const _FilterOptions({
    required this.selected,
    required this.categories,
    required this.revenueGroups,
  });
  final ProductFilters selected;
  final List<Json> categories, revenueGroups;
  @override
  State<_FilterOptions> createState() => _FilterOptionsState();
}

class _FilterOptionsState extends State<_FilterOptions> {
  late String? category = widget.selected.categoryId;
  late String revenue = widget.selected.revenueGroup ?? '';
  late bool? available = widget.selected.available;
  late bool? featured = widget.selected.featured;
  late bool? openProduct = widget.selected.openProduct;
  late bool? kitchen = widget.selected.kitchen;

  void reset() => setState(() {
    category = null;
    revenue = '';
    available = featured = openProduct = kitchen = null;
  });

  Widget flag({
    required String label,
    required bool? value,
    required String yes,
    required String no,
    required ValueChanged<bool?> onChanged,
  }) => DropdownButtonFormField<String>(
    key: ValueKey('$label:$value'),
    initialValue: value == null ? '' : (value ? '1' : '0'),
    isExpanded: true,
    decoration: InputDecoration(labelText: label.tr),
    items: [
      DropdownMenuItem(value: '', child: Text('all'.tr)),
      DropdownMenuItem(value: '1', child: Text(yes.tr)),
      DropdownMenuItem(value: '0', child: Text(no.tr)),
    ],
    onChanged: (v) => setState(() => onChanged(v == '' ? null : v == '1')),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _OptionsTitle('manage_filter_products'),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                CategoryPickerField(
                  categories: widget.categories,
                  value: category,
                  emptyLabel: 'manage_all_categories'.tr,
                  onChanged: (id) => setState(() => category = id),
                ),
                if (category != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => setState(() => category = null),
                      child: Text('manage_all_categories'.tr),
                    ),
                  ),
                DropdownButtonFormField<String>(
                  key: ValueKey('revenue:$revenue'),
                  initialValue: revenue,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'manage_revenue_group'.tr,
                  ),
                  items: [
                    DropdownMenuItem(value: '', child: Text('all'.tr)),
                    if (revenue.isNotEmpty &&
                        !widget.revenueGroups.any((g) => g['id'] == revenue))
                      DropdownMenuItem(
                        value: revenue,
                        child: Text('manage_removed_group'.tr),
                      ),
                    for (final group in widget.revenueGroups)
                      DropdownMenuItem(
                        value: group['id'] as String,
                        child: Text(
                          group['name'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => revenue = v ?? ''),
                ),
                flag(
                  label: 'manage_status',
                  value: available,
                  yes: 'manage_available',
                  no: 'manage_unavailable',
                  onChanged: (v) => available = v,
                ),
                flag(
                  label: 'manage_product_type',
                  value: openProduct,
                  yes: 'manage_open_product',
                  no: 'manage_standard_product',
                  onChanged: (v) => openProduct = v,
                ),
                flag(
                  label: 'manage_featured',
                  value: featured,
                  yes: 'manage_featured_yes',
                  no: 'manage_featured_no',
                  onChanged: (v) => featured = v,
                ),
                flag(
                  label: 'manage_kitchen',
                  value: kitchen,
                  yes: 'manage_kitchen_yes',
                  no: 'manage_kitchen_no',
                  onChanged: (v) => kitchen = v,
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              TextButton(onPressed: reset, child: Text('manage_reset'.tr)),
              const SizedBox(width: 16),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(
                    context,
                    ProductFilters(
                      categoryId: category,
                      revenueGroup: revenue.isEmpty ? null : revenue,
                      available: available,
                      featured: featured,
                      openProduct: openProduct,
                      kitchen: kitchen,
                    ),
                  ),
                  child: Text('manage_apply_filters'.tr),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
