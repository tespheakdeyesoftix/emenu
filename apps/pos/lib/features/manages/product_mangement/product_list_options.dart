import 'package:flutter/foundation.dart';

enum ProductSort {
  name('name', 'manage_sort_name'),
  nameDescending('name_desc', 'manage_sort_name_desc'),
  newest('newest', 'manage_sort_newest'),
  priceAscending('price_asc', 'manage_sort_price_asc'),
  priceDescending('price_desc', 'manage_sort_price_desc'),
  category('category', 'sell_sort_category'),
  code('code', 'manage_sort_code');

  const ProductSort(this.queryValue, this.label);
  final String queryValue, label;
}

@immutable
class ProductFilters {
  const ProductFilters({
    this.categoryId,
    this.revenueGroup,
    this.available,
    this.featured,
    this.openProduct,
    this.kitchen,
  });

  final String? categoryId, revenueGroup;
  final bool? available, featured, openProduct, kitchen;

  ProductFilters withCategory(String? id) => ProductFilters(
    categoryId: id,
    revenueGroup: revenueGroup,
    available: available,
    featured: featured,
    openProduct: openProduct,
    kitchen: kitchen,
  );

  Map<String, String> get query => {
    'category_id': ?categoryId,
    'revenue_group': ?revenueGroup,
    if (available != null) 'is_available': available! ? '1' : '0',
    if (featured != null) 'is_featured': featured! ? '1' : '0',
    if (openProduct != null) 'is_open_product': openProduct! ? '1' : '0',
    if (kitchen != null) 'allow_send_to_kitchen': kitchen! ? '1' : '0',
  };

  int get count => query.length;

  @override
  bool operator ==(Object other) =>
      other is ProductFilters &&
      categoryId == other.categoryId &&
      revenueGroup == other.revenueGroup &&
      available == other.available &&
      featured == other.featured &&
      openProduct == other.openProduct &&
      kitchen == other.kitchen;

  @override
  int get hashCode => Object.hash(
    categoryId,
    revenueGroup,
    available,
    featured,
    openProduct,
    kitchen,
  );
}
