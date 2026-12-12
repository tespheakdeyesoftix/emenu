import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../../shared/detail_dialog.dart';
import '../../../../shared/forms/app_selection_field.dart';
import '../../../../shared/forms/app_text_form_field.dart';
import '../../../../ui/shared_widgets.dart';
import '../sale_screen_settings.dart';
import 'price_color_picker.dart';

class SaleScreenSettingDialogWidget extends StatefulWidget {
  const SaleScreenSettingDialogWidget({
    super.key,
    required this.initialSettings,
    required this.catalogMode,
    required this.save,
    required this.message,
  });

  final SaleScreenSettings initialSettings;
  final String catalogMode;
  final Future<bool> Function(SaleScreenSettings) save;
  final RxnString message;

  @override
  State<SaleScreenSettingDialogWidget> createState() =>
      _SaleScreenSettingDialogWidgetState();
}

class _SaleScreenSettingDialogWidgetState
    extends State<SaleScreenSettingDialogWidget> {
  final _form = GlobalKey<FormState>();
  final _layoutHeading = GlobalKey();
  final _layoutSection = ExpansibleController();
  late SaleScreenLayout _layout = widget.initialSettings.layout;
  late SaleCartPosition _cartPosition = widget.initialSettings.cartPosition;
  late SaleProductLanguage _language = widget.initialSettings.productLanguage;
  late var _menuSort = widget.initialSettings.sorting.menus;
  late var _categorySort = widget.initialSettings.sorting.categories;
  late final _productSort = widget.initialSettings.sorting.products.toList();
  late final _width = TextEditingController(
    text: '${widget.initialSettings.orderProductListWidth}',
  );
  late final _catalogWidth = TextEditingController(
    text: '${widget.initialSettings.catalogWidth}',
  );
  bool _saving = false;
  late bool _showSubmittedDeletions =
      widget.initialSettings.showSubmittedDeletions;
  late bool _confirmSubmitOrder = widget.initialSettings.confirmSubmitOrder;
  late bool _autoAssignEmployee = widget.initialSettings.autoAssignEmployee;
  late int _nameSize = widget.initialSettings.productNameSize;
  late int _priceSize = widget.initialSettings.productPriceSize;
  late String? _priceColor = widget.initialSettings.productPriceColor;
  late bool _showProductImages = widget.initialSettings.showProductImages;

  Future<void> _save() async {
    if (_saving) return;
    if (!_form.currentState!.validate()) {
      _layoutSection.expand();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final heading = _layoutHeading.currentContext;
        if (heading != null) Scrollable.ensureVisible(heading);
      });
      return;
    }
    setState(() => _saving = true);
    final saved = await widget.save(
      SaleScreenSettings(
        layout: _layout,
        cartPosition: _cartPosition,
        productLanguage: _language,
        sorting: SaleCatalogSorting(
          menus: _menuSort,
          categories: _categorySort,
          products: List.unmodifiable(_productSort),
        ),
        productNameSize: _nameSize,
        productPriceSize: _priceSize,
        showProductImages: _showProductImages,
        showSubmittedDeletions: _showSubmittedDeletions,
        confirmSubmitOrder: _confirmSubmitOrder,
        autoAssignEmployee: _autoAssignEmployee,
        productPriceColor: _priceColor,
        orderProductListWidth: int.parse(_width.text),
        catalogWidth: int.parse(_catalogWidth.text),
      ),
    );
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _layoutSection.dispose();
    _width.dispose();
    _catalogWidth.dispose();
    super.dispose();
  }

  Widget _fontSize(String label, int size, ValueChanged<int> change) =>
      AppSelectionField<int>(
        label: label,
        initialValue: size,
        items: [
          for (final value in SaleScreenSettings.fontSizes)
            DropdownMenuItem(value: value, child: Text('$value')),
        ],
        onChanged: _saving ? null : (value) => setState(() => change(value!)),
      );

  Widget _sortFields<T extends Enum>({
    required String label,
    required SaleSortRule<T> rule,
    required Iterable<T> fields,
    required String Function(T) fieldLabel,
    required ValueChanged<SaleSortRule<T>> change,
    Widget? actions,
  }) {
    final field = AppSelectionField<T>(
      key: ValueKey((label, rule.field)),
      label: label,
      initialValue: rule.field,
      isExpanded: true,
      items: [
        for (final value in fields)
          DropdownMenuItem(
            value: value,
            child: Text(fieldLabel(value), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: _saving
          ? null
          : (value) => setState(
              () => change((field: value!, direction: rule.direction)),
            ),
    );
    final direction = AppSelectionField<SaleSortDirection>(
      key: ValueKey((label, rule.direction)),
      label: 'sell_sort_direction',
      initialValue: rule.direction,
      isExpanded: true,
      items: [
        for (final value in SaleSortDirection.values)
          DropdownMenuItem(
            value: value,
            child: Text(
              'sell_sort_${value.name}'.tr,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _saving
          ? null
          : (value) =>
                setState(() => change((field: rule.field, direction: value!))),
    );
    final actionsWidth = actions == null ? 0 : 48;
    final fieldsWidth =
        (MediaQuery.sizeOf(context).width - 32).clamp(0, 420) - 28;
    if (fieldsWidth - actionsWidth <
        MediaQuery.textScalerOf(context).scale(300)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (actions == null)
            field
          else
            Row(
              children: [
                Expanded(child: field),
                actions,
              ],
            ),
          direction,
        ],
      );
    }
    return Row(
      spacing: 8,
      children: [
        Expanded(flex: 5, child: field),
        Expanded(flex: 4, child: direction),
        ?actions,
      ],
    );
  }

  String _folderFieldLabel(SaleFolderSort field) => field == SaleFolderSort.name
      ? 'sell_sort_name'.tr
      : 'sell_sort_sort_order'.tr;

  String _productFieldLabel(SaleProductSort field) {
    final group = widget.catalogMode == 'menu' ? 'menu' : 'category';
    return switch (field) {
      SaleProductSort.catalogGroup => 'sell_sort_$group'.tr,
      SaleProductSort.catalogGroupSortOrder =>
        'sell_sort_${group}_sort_order'.tr,
      SaleProductSort.sortOrder => 'sell_sort_product_sort_order'.tr,
      _ => 'sell_sort_${field.key}'.tr,
    };
  }

  Iterable<SaleProductSort> get _unusedProductFields => SaleProductSort.values
      .where((field) => !_productSort.any((rule) => rule.field == field));

  Widget _productSortFields(int index) {
    final rule = _productSort[index];
    return _sortFields(
      label: index == 0 ? 'sort_products_by' : 'sell_sort_then_by',
      rule: rule,
      fields: SaleProductSort.values.where(
        (field) => field == rule.field || _unusedProductFields.contains(field),
      ),
      fieldLabel: _productFieldLabel,
      change: (value) => _productSort[index] = value,
      actions: _productSort.length == 1
          ? null
          : PopupMenuButton<int>(
              enabled: !_saving,
              tooltip: 'sell_sort_rule_actions'.tr,
              onSelected: (destination) => setState(() {
                final moved = _productSort.removeAt(index);
                if (destination >= 0) _productSort.insert(destination, moved);
              }),
              itemBuilder: (_) => [
                if (index > 0)
                  PopupMenuItem(
                    value: index - 1,
                    child: Text('sell_sort_move_up'.tr),
                  ),
                if (index < _productSort.length - 1)
                  PopupMenuItem(
                    value: index + 1,
                    child: Text('sell_sort_move_down'.tr),
                  ),
                PopupMenuItem(value: -1, child: Text('sell_sort_remove'.tr)),
              ],
            ),
    );
  }

  Widget _section(
    String title,
    IconData icon,
    List<Widget> fields, {
    bool initiallyExpanded = false,
    ExpansibleController? controller,
    Key? titleKey,
  }) => Card.outlined(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      controller: controller,
      initiallyExpanded: initiallyExpanded,
      maintainState: true,
      shape: const Border(),
      collapsedShape: const Border(),
      leading: Icon(icon, size: 20),
      title: Text(title.tr, key: titleKey),
      childrenPadding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      onExpansionChanged: (expanded) {
        if (!expanded) FocusScope.of(context).unfocus();
      },
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: fields,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: ResponsiveFormDialog(
      canPop: !_saving,
      scrollable: true,
      title: Text('sell_screen_settings'.tr),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Obx(() => RegisterNotice(widget.message.value)),
              _section(
                'sell_settings_layout',
                Icons.view_quilt_outlined,
                [
                  AppSelectionField<SaleCartPosition>(
                    decoration: InputDecoration(
                      labelText: 'cart_position'.tr,
                      helperText: 'cart_position_help'.tr,
                    ),
                    initialValue: _cartPosition,
                    isExpanded: true,
                    items: [
                      for (final position in SaleCartPosition.values)
                        DropdownMenuItem(
                          value: position,
                          child: Text('cart_position_${position.name}'.tr),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() {
                            _cartPosition = value!;
                            if (_cartPosition == SaleCartPosition.left &&
                                _layout == SaleScreenLayout.menuLeft) {
                              _layout = SaleScreenLayout.menuTop;
                            }
                          }),
                  ),
                  AppSelectionField<SaleScreenLayout>(
                    key: ValueKey(_cartPosition),
                    decoration: InputDecoration(
                      labelText: 'sell_screen_layout'.tr,
                      helperText: _cartPosition == SaleCartPosition.left
                          ? 'menu_left_requires_cart_right'.tr
                          : null,
                      helperMaxLines: 2,
                    ),
                    initialValue: _layout,
                    isExpanded: true,
                    items: [
                      for (final layout in SaleScreenLayout.values)
                        DropdownMenuItem(
                          value: layout,
                          enabled:
                              _cartPosition == SaleCartPosition.right ||
                              layout != SaleScreenLayout.menuLeft,
                          child: Text(layout.key.tr),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _layout = value!),
                  ),
                  AppTextFormField(
                    key: const ValueKey('order-product-list-width'),
                    controller: _width,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'order_product_list_width'.tr,
                      suffixText: 'px',
                      helperText: 'order_width_help'.tr,
                      helperMaxLines: 3,
                    ),
                    validator: (input) {
                      final value = int.tryParse(input ?? '');
                      return value == null ||
                              value < SaleScreenSettings.minWidth ||
                              value > SaleScreenSettings.maxWidth
                          ? 'INVALID_ORDER_WIDTH'.tr
                          : null;
                    },
                    onFieldSubmitted: _saving ? null : (_) => _save(),
                  ),
                  AppTextFormField(
                    key: const ValueKey('catalog-width'),
                    controller: _catalogWidth,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'catalog_width'.tr,
                      suffixText: 'px',
                      helperText: 'catalog_width_help'.tr,
                      helperMaxLines: 3,
                    ),
                    validator: (input) {
                      final value = int.tryParse(input ?? '');
                      return value == null ||
                              value < SaleScreenSettings.minCatalogWidth ||
                              value > SaleScreenSettings.maxCatalogWidth
                          ? 'INVALID_CATALOG_WIDTH'.tr
                          : null;
                    },
                    onFieldSubmitted: _saving ? null : (_) => _save(),
                  ),
                ],
                controller: _layoutSection,
                titleKey: _layoutHeading,
                initiallyExpanded: true,
              ),
              _section('sell_settings_catalog', Icons.inventory_2_outlined, [
                AppSelectionField<SaleProductLanguage>(
                  label: 'receipt_product_language',
                  initialValue: _language,
                  isExpanded: true,
                  items: [
                    for (final language in SaleProductLanguage.values)
                      DropdownMenuItem(
                        value: language,
                        child: Text(
                          (language == SaleProductLanguage.auto
                                  ? 'use_app_language'
                                  : 'receipt_lang_${language.name}')
                              .tr,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _language = value!),
                ),
                _sortFields(
                  label: 'sell_sort_menus',
                  rule: _menuSort,
                  fields: SaleFolderSort.values,
                  fieldLabel: _folderFieldLabel,
                  change: (value) => _menuSort = value,
                ),
                _sortFields(
                  label: 'sell_sort_categories',
                  rule: _categorySort,
                  fields: SaleFolderSort.values,
                  fieldLabel: _folderFieldLabel,
                  change: (value) => _categorySort = value,
                ),
              ]),
              _section('sell_settings_product_sorting', Icons.sort, [
                for (var index = 0; index < _productSort.length; index++)
                  _productSortFields(index),
                if (_unusedProductFields.isNotEmpty)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      onPressed: _saving
                          ? null
                          : () => setState(() {
                              _productSort.add((
                                field: _unusedProductFields.first,
                                direction: SaleSortDirection.ascending,
                              ));
                            }),
                      icon: const Icon(Icons.add),
                      label: Text('sell_sort_add'.tr),
                    ),
                  ),
              ]),
              _section('sell_settings_product_cards', Icons.style_outlined, [
                PriceColorPicker(
                  value: _priceColor,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _priceColor = value),
                ),
                _fontSize(
                  'product_card_name_size',
                  _nameSize,
                  (size) => _nameSize = size,
                ),
                _fontSize(
                  'product_card_price_size',
                  _priceSize,
                  (size) => _priceSize = size,
                ),
                SwitchListTile(
                  key: const ValueKey('show-product-images-setting'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('show_product_images'.tr),
                  subtitle: Text('show_product_images_help'.tr),
                  value: _showProductImages,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _showProductImages = value),
                ),
              ]),
              _section(
                'sell_settings_order_items',
                Icons.receipt_long_outlined,
                [
                  SwitchListTile(
                    key: const ValueKey('show-submitted-deletions-setting'),
                    contentPadding: EdgeInsets.zero,
                    title: Text('show_submitted_deletions'.tr),
                    value: _showSubmittedDeletions,
                    onChanged: _saving
                        ? null
                        : (value) =>
                              setState(() => _showSubmittedDeletions = value),
                  ),
                  SwitchListTile(
                    key: const ValueKey('confirm-submit-order-setting'),
                    contentPadding: EdgeInsets.zero,
                    title: Text('confirm_submit_order'.tr),
                    subtitle: Text('confirm_submit_order_help'.tr),
                    value: _confirmSubmitOrder,
                    onChanged: _saving
                        ? null
                        : (value) =>
                              setState(() => _confirmSubmitOrder = value),
                  ),
                  SwitchListTile(
                    key: const ValueKey('auto-assign-employee-setting'),
                    contentPadding: EdgeInsets.zero,
                    title: Text('auto_assign_employee'.tr),
                    subtitle: Text('auto_assign_employee_help'.tr),
                    value: _autoAssignEmployee,
                    onChanged: _saving
                        ? null
                        : (value) =>
                              setState(() => _autoAssignEmployee = value),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        RegisterButton('save', onPressed: _saving ? null : _save),
      ],
    ),
  );
}
