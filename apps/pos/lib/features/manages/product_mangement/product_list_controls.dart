import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../shared/forms/category_picker_field.dart';
import 'product_list_options.dart';

Future<T?> showProductOptions<T>(BuildContext context, Widget child) {
  FocusManager.instance.primaryFocus?.unfocus();
  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .85,
          ),
          child: child,
        ),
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
) => showProductOptions<ProductSort>(context, _SortOptions(selected));

Future<ProductFilters?> showProductFilters(
  BuildContext context, {
  required ProductFilters selected,
  required List<Json> categories,
  required List<Json> revenueGroups,
}) => showProductOptions<ProductFilters>(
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
  static const _maxRevenueGroupChips = 6;

  late String? category = widget.selected.categoryId;
  late String? revenue = widget.selected.revenueGroup;
  late bool? available = widget.selected.available;
  late bool? featured = widget.selected.featured;
  late bool? openProduct = widget.selected.openProduct;
  late bool? kitchen = widget.selected.kitchen;

  void reset() => setState(() {
    category = null;
    revenue = null;
    available = featured = openProduct = kitchen = null;
  });

  Widget flag({
    required String label,
    required bool? value,
    required String yes,
    required String no,
    required ValueChanged<bool?> onChanged,
  }) => _FilterChips<bool>(
    label: label.tr,
    selected: value,
    choices: {null: 'all'.tr, true: yes.tr, false: no.tr},
    onChanged: (value) => setState(() => onChanged(value)),
  );

  Widget _revenueGroupFilter() {
    final choices = <String?, String>{
      null: 'all'.tr,
      if (revenue != null &&
          !widget.revenueGroups.any((g) => g['id'] == revenue))
        revenue: 'manage_removed_group'.tr,
      for (final group in widget.revenueGroups)
        group['id'] as String: group['name'] as String,
    };
    if (choices.length <= _maxRevenueGroupChips + 1) {
      return _FilterChips<String>(
        label: 'manage_revenue_group'.tr,
        selected: revenue,
        choices: choices,
        onChanged: (id) => setState(() => revenue = id),
      );
    }
    return DropdownButtonFormField<String>(
      key: ValueKey(revenue),
      initialValue: revenue ?? '',
      isExpanded: true,
      decoration: InputDecoration(labelText: 'manage_revenue_group'.tr),
      items: [
        for (final choice in choices.entries)
          DropdownMenuItem(
            value: choice.key ?? '',
            child: Text(
              choice.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (id) => setState(() => revenue = id == '' ? null : id),
    );
  }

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
                _revenueGroupFilter(),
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
                      revenueGroup: revenue,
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

class _FilterChips<T> extends StatelessWidget {
  const _FilterChips({
    required this.label,
    required this.selected,
    required this.choices,
    required this.onChanged,
  });

  final String label;
  final T? selected;
  final Map<T?, String> choices;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(label, style: theme.textTheme.titleSmall),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final choice in choices.entries)
              ChoiceChip(
                label: Text(
                  choice.value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                selected: choice.key == selected,
                showCheckmark: false,
                selectedColor: colors.primary,
                labelStyle: TextStyle(
                  color: choice.key == selected ? colors.onPrimary : null,
                ),
                onSelected: (_) => onChanged(choice.key),
              ),
          ],
        ),
      ],
    );
  }
}
