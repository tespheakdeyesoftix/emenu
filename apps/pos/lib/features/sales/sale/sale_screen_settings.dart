import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum ProductCardLayout { imageTop, imageLeft }

enum SaleProductLanguage { auto, en, km }

enum SaleProductSort {
  sortOrder('sort_order'),
  category('category'),
  menu('menu'),
  productCode('product_code'),
  productName('product_name');

  const SaleProductSort(this.key);
  final String key;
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
    this.productSort = SaleProductSort.sortOrder,
    this.productPriceColor,
    this.productNameSize = 14,
    this.productPriceSize = 16,
    this.showProductImages = true,
    this.showSubmittedDeletions = true,
    this.confirmSubmitOrder = true,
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
  final SaleProductSort productSort;
  final String? productPriceColor;
  final bool showProductImages;
  final bool showSubmittedDeletions;
  final bool confirmSubmitOrder;
  final int productNameSize, productPriceSize;
  static const fontSizes = [12, 14, 16, 18, 20, 22, 24];
  static bool validPriceColor(Object? color) =>
      color is String && RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(color);

  String languageCode(String appLanguage) =>
      productLanguage == SaleProductLanguage.auto ? appLanguage : productLanguage.name;

  factory SaleScreenSettings.fromJson(
    Map<String, dynamic>? data, {
    bool confirmSubmitOrder = true,
  }) {
    final width = data?['order_product_list_width'];
    final catalogWidth = data?['catalog_width'];
    return SaleScreenSettings(
      productSort: SaleProductSort.values
          .where((sort) => sort.key == data?['product_sort'])
          .firstOrNull ?? SaleProductSort.sortOrder,
      showSubmittedDeletions: data?['show_submitted_deletions'] != false,
      showProductImages: data?['show_product_images'] != false,
      confirmSubmitOrder: confirmSubmitOrder,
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
  static const showTableStatusLegendKey =
      'emenu.pos.sell.show_table_status_legend.v1';
  static const showCreateOrderFabKey =
      'emenu.pos.sell.show_create_order_fab.v1';

  final FlutterSecureStorage storage;

  Future<bool> readConfirmSubmitOrder() async =>
      await storage.read(key: confirmSubmitOrderKey) != 'false';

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
