import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum ProductCardLayout { imageTop, imageLeft }

enum SaleProductLanguage { auto, en, km }

enum SaleProductSort {
  sortOrder('sort_order'),
  catalogGroup('catalog_group'),
  catalogGroupSortOrder('catalog_group_sort_order'),
  productCode('product_code'),
  productName('product_name');

  const SaleProductSort(this.key);
  final String key;
}

enum SaleFolderSort { sortOrder, name }

enum SaleSortDirection {
  ascending,
  descending;

  int apply(int comparison) => this == ascending ? comparison : -comparison;
}

typedef SaleSortRule<T extends Enum> = ({T field, SaleSortDirection direction});

class SaleCatalogSorting {
  const SaleCatalogSorting({
    this.menus = defaultFolders,
    this.categories = defaultFolders,
    this.products = defaultProducts,
  });

  static const SaleSortRule<SaleFolderSort> defaultFolders = (
    field: SaleFolderSort.sortOrder,
    direction: SaleSortDirection.ascending,
  );
  static const List<SaleSortRule<SaleProductSort>> defaultProducts = [
    (field: SaleProductSort.sortOrder, direction: SaleSortDirection.ascending),
  ];

  final SaleSortRule<SaleFolderSort> menus, categories;
  final List<SaleSortRule<SaleProductSort>> products;

  SaleSortRule<SaleFolderSort> folders(String mode) =>
      mode == 'menu' ? menus : categories;

  String encode() {
    Map<String, String> encodeRule(SaleSortRule<Enum> rule) => {
      'field': rule.field.name,
      'direction': rule.direction.name,
    };
    return jsonEncode({
      'menus': encodeRule(menus),
      'categories': encodeRule(categories),
      'products': products.map(encodeRule).toList(),
    });
  }

  factory SaleCatalogSorting.fromStorage(Object? stored, Object? legacy) {
    Map? data;
    if (stored is String) {
      try {
        final decoded = jsonDecode(stored);
        if (decoded is Map) data = decoded;
      } on FormatException {
        // Use the existing preference when stored sorting is unreadable.
      }
    }

    SaleSortRule<T>? readRule<T extends Enum>(Object? value, List<T> fields) {
      if (value is! Map) return null;
      final field = fields
          .where((field) => field.name == value['field'])
          .firstOrNull;
      final direction = SaleSortDirection.values
          .where((direction) => direction.name == value['direction'])
          .firstOrNull;
      return field == null || direction == null
          ? null
          : (field: field, direction: direction);
    }

    final rules = <SaleSortRule<SaleProductSort>>[];
    final fields = <SaleProductSort>{};
    if (data?['products'] case final List entries) {
      for (final entry in entries) {
        final rule = readRule(entry, SaleProductSort.values);
        if (rule != null && fields.add(rule.field)) rules.add(rule);
      }
    }
    final legacyField = legacy == 'category' || legacy == 'menu'
        ? SaleProductSort.catalogGroup
        : SaleProductSort.values
              .where((field) => field.key == legacy)
              .firstOrNull;
    return SaleCatalogSorting(
      menus: readRule(data?['menus'], SaleFolderSort.values) ?? defaultFolders,
      categories:
          readRule(data?['categories'], SaleFolderSort.values) ??
          defaultFolders,
      products: List.unmodifiable(
        rules.isNotEmpty
            ? rules
            : [
                (
                  field: legacyField ?? SaleProductSort.sortOrder,
                  direction: SaleSortDirection.ascending,
                ),
              ],
      ),
    );
  }
}

enum SaleScreenLayout {
  menuTop('menu_top'),
  menuLeft('menu_left'),
  browsable('browsable');

  const SaleScreenLayout(this.key);

  final String key;
}

enum SaleCartPosition { right, left }

class SaleScreenSettings {
  const SaleScreenSettings({
    SaleScreenLayout layout = SaleScreenLayout.menuTop,
    this.cartPosition = SaleCartPosition.right,
    this.orderProductListWidth = defaultWidth,
    this.catalogWidth = defaultCatalogWidth,
    this.productLanguage = SaleProductLanguage.auto,
    this.sorting = const SaleCatalogSorting(),
    this.productPriceColor,
    this.productNameSize = 14,
    this.productPriceSize = 16,
    this.showProductImages = true,
    this.showSubmittedDeletions = true,
    this.confirmSubmitOrder = true,
    this.autoAssignEmployee = true,
  }) : layout =
           cartPosition == SaleCartPosition.left &&
               layout == SaleScreenLayout.menuLeft
           ? SaleScreenLayout.menuTop
           : layout;

  static const minWidth = 280;
  static const maxWidth = 600;
  static const defaultWidth = 350;
  static const minCatalogWidth = 160;
  static const maxCatalogWidth = 360;
  static const defaultCatalogWidth = 200;

  final SaleScreenLayout layout;
  final SaleCartPosition cartPosition;
  final int orderProductListWidth;
  final int catalogWidth;
  final SaleProductLanguage productLanguage;
  final SaleCatalogSorting sorting;
  final String? productPriceColor;
  final bool showProductImages;
  final bool showSubmittedDeletions;
  final bool confirmSubmitOrder;
  final bool autoAssignEmployee;
  final int productNameSize, productPriceSize;
  static const fontSizes = [12, 14, 16, 18, 20, 22, 24];
  static bool validPriceColor(Object? color) =>
      color is String && RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(color);

  String languageCode(String appLanguage) =>
      productLanguage == SaleProductLanguage.auto ? appLanguage : productLanguage.name;

  factory SaleScreenSettings.fromJson(
    Map<String, dynamic>? data, {
    bool confirmSubmitOrder = true,
    bool autoAssignEmployee = true,
  }) {
    final width = data?['order_product_list_width'];
    final catalogWidth = data?['catalog_width'];
    return SaleScreenSettings(
      sorting: SaleCatalogSorting.fromStorage(
        data?['catalog_sorting'],
        data?['product_sort'],
      ),
      showSubmittedDeletions: data?['show_submitted_deletions'] != false,
      showProductImages: data?['show_product_images'] != false,
      confirmSubmitOrder: confirmSubmitOrder,
      autoAssignEmployee: autoAssignEmployee,
      productPriceColor: validPriceColor(data?['product_price_color']) ? data!['product_price_color'] as String : null,
      productNameSize: fontSizes.contains(data?['product_name_size']) ? data!['product_name_size'] as int : 14,
      productPriceSize: fontSizes.contains(data?['product_price_size']) ? data!['product_price_size'] as int : 16,
      productLanguage: SaleProductLanguage.values
          .where((language) => language.name == data?['product_language']).firstOrNull ??
          SaleProductLanguage.auto,
      layout:
          SaleScreenLayout.values
              .where((layout) => layout.key == data?['sell_screen_layout'])
              .firstOrNull ??
          SaleScreenLayout.menuTop,
      cartPosition: data?['cart_position'] == 'left'
          ? SaleCartPosition.left
          : SaleCartPosition.right,
      orderProductListWidth:
          width is int && width >= minWidth && width <= maxWidth
          ? width
          : defaultWidth,
      catalogWidth:
          catalogWidth is int &&
              catalogWidth >= minCatalogWidth &&
              catalogWidth <= maxCatalogWidth
          ? catalogWidth
          : defaultCatalogWidth,
    );
  }

  bool get validOrderWidth =>
      orderProductListWidth >= minWidth && orderProductListWidth <= maxWidth;

  bool get validCatalogWidth =>
      catalogWidth >= minCatalogWidth && catalogWidth <= maxCatalogWidth;

  bool get valid => validOrderWidth && validCatalogWidth;

  double effectiveOrderWidth(double availableWidth) => orderProductListWidth
      .toDouble()
      .clamp(minWidth.toDouble(), (availableWidth - 296).clamp(280.0, 600.0));

  double effectiveCatalogWidth(double availableWidth) =>
      catalogWidth.toDouble().clamp(
        minCatalogWidth.toDouble(),
        (availableWidth - 300).clamp(
          minCatalogWidth.toDouble(),
          maxCatalogWidth.toDouble(),
        ),
      );
}

class SaleScreenDeviceSettings {
  const SaleScreenDeviceSettings({
    this.storage = const FlutterSecureStorage(),
  });

  static const confirmSubmitOrderKey =
      'emenu.pos.sell.confirm_submit_order.v1';
  static const autoAssignEmployeeKey =
      'emenu.pos.sell.auto_assign_employee.v1';
  static const showTableStatusLegendKey =
      'emenu.pos.sell.show_table_status_legend.v1';
  static const showCreateOrderFabKey =
      'emenu.pos.sell.show_create_order_fab.v1';

  final FlutterSecureStorage storage;

  Future<bool> readConfirmSubmitOrder() async =>
      await storage.read(key: confirmSubmitOrderKey) != 'false';
  Future<bool> readAutoAssignEmployee() async =>
      await storage.read(key: autoAssignEmployeeKey) != 'false';

  Future<void> saveAutoAssignEmployee(bool value) =>
      storage.write(key: autoAssignEmployeeKey, value: '$value');

  Future<bool> readShowTableStatusLegend() async =>
      await storage.read(key: showTableStatusLegendKey) != 'false';

  Future<bool> readShowCreateOrderFab() async =>
      await storage.read(key: showCreateOrderFabKey) != 'false';

  Future<void> saveConfirmSubmitOrder(bool value) =>
      storage.write(
        key: confirmSubmitOrderKey,
        value: value ? 'true' : 'false',
      );

  Future<void> saveShowTableStatusLegend(bool value) => storage.write(
    key: showTableStatusLegendKey,
    value: value ? 'true' : 'false',
  );

  Future<void> saveShowCreateOrderFab(bool value) => storage.write(
    key: showCreateOrderFabKey,
    value: value ? 'true' : 'false',
  );
}
