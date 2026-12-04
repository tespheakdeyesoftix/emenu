import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../../helpers/helper.dart';
import '../../../shared/empty_state_widget.dart';
import '../../../shared/forms/search_input_field.dart';
import '../../../shared/mobile_pull_to_refresh.dart';
import '../../../shared/network_cached_image_widget.dart';
import 'add_product_controller.dart';
import 'add_product_form_basic.dart';
import 'product_controller.dart';
import 'product_list_controls.dart';
import 'product_detail.dart';
import 'product_detail_controller.dart';
import 'widgets/product_catalog_sidebar.dart';
import 'widgets/product_count_chips.dart';

class ProductList extends GetView<ProductController> {
  const ProductList({super.key});

  Future<void> _open(Json row) async {
    final c = controller;
    if (!c.service.allowed) return;
    final detail = ProductDetailController(c.service, row['id'] as String);
    await Get.to<void>(
      () => const ProductDetail(),
      binding: BindingsBuilder(() {
        Get.put(detail);
      }),
    );
    if (detail.changed && !c.isClosed && c.service.allowed) await c.load();
  }

  Future<void> _add() async {
    final c = controller;
    if (!c.service.allowed) return;
    final draft = AddProductController(c.service, c.currency.value);
    await Get.to<void>(
      () => const AddProductFormBasic(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => draft);
      }),
    );
    if (draft.savedAny && !c.isClosed && c.service.allowed) {
      c.service.register.message.value = 'manage_product_saved';
      await c.load();
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final allowed = c.service.allowed;
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final searching = compact && c.searchOpen.value;
    final showFooter = c.loading.value || c.error.value != null;
    Widget searchField({bool autofocus = false}) => SearchInputField(
      controller: c.search,
      hintText: 'manage_search_products'.tr,
      autofocus: autofocus,
      onChanged: c.changeSearch,
      onSubmitted: c.changeSearch,
      onClear: () {
        c.search.clear();
        c.changeSearch('');
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: allowed && searching
            ? searchField(autofocus: true)
            : Text(
                'manage_catalog'.tr,
                style: theme.textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        actions: [
          if (allowed) ...[
            if (compact)
              IconButton(
                tooltip: (searching ? 'close' : 'manage_search_products').tr,
                icon: Icon(searching ? Icons.close : Icons.search),
                onPressed: () {
                  c.searchOpen.value = !searching;
                  if (searching) {
                    FocusManager.instance.primaryFocus?.unfocus();
                    c.search.clear();
                    c.changeSearch('');
                  }
                },
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: SizedBox(
                  width: (MediaQuery.sizeOf(context).width * .4).clamp(
                    200.0,
                    400.0,
                  ),
                  child: searchField(),
                ),
              ),
            if (!searching) ...[
              IconButton(
                tooltip: 'manage_sort_by'.tr,
                icon: const Icon(Icons.sort_rounded),
                color: c.sort.value == ProductController.defaultSort
                    ? null
                    : theme.colorScheme.primary,
                onPressed: () async {
                  final sort = await showProductSort(context, c.sort.value);
                  if (sort != null && !c.isClosed && c.service.allowed) {
                    await c.setSort(sort);
                  }
                },
              ),
              IconButton(
                tooltip: 'manage_filter_products'.tr,
                icon: Badge(
                  isLabelVisible: c.filters.value.count > 0,
                  label: Text('${c.filters.value.count}'),
                  child: const Icon(Icons.tune_rounded),
                ),
                color: c.filters.value.count == 0
                    ? null
                    : theme.colorScheme.primary,
                onPressed: !c.optionsReady.value
                    ? null
                    : () async {
                        final filters = await showProductFilters(
                          context,
                          selected: c.filters.value,
                          categories: c.filterCategories.toList(),
                          revenueGroups: c.revenueGroups.toList(),
                        );
                        if (filters != null &&
                            !c.isClosed &&
                            c.service.allowed) {
                          await c.setFilters(filters);
                        }
                      },
              ),
            ],
            if (!compact)
              IconButton(
                tooltip: 'refresh'.tr,
                onPressed: c.loading.value ? null : c.load,
                icon: const Icon(Icons.refresh_rounded),
              ),
          ],
        ],
      ),
      floatingActionButton: allowed
          ? Obx(
              () => Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  if (c.showBackToTop.value)
                    FloatingActionButton.small(
                      heroTag: null,
                      tooltip: 'catalog_back_to_top'.tr,
                      onPressed: c.scrollToTop,
                      child: const Icon(Icons.vertical_align_top_rounded),
                    ),
                  FloatingActionButton(
                    tooltip: 'manage_add_product'.tr,
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    onPressed:
                        c.products.isEmpty &&
                            (c.loading.value || c.error.value != null)
                        ? null
                        : _add,
                    child: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            )
          : null,
      body: !allowed
          ? Center(child: Text('PERMISSION_DENIED'.tr))
          : SafeArea(
              top: false,
              child: _ProductListLayout(
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (_) {
                    c.updateScrollState();
                    return false;
                  },
                  child: MobilePullToRefresh(
                    onRefresh: c.load,
                    child: CustomScrollView(
                      controller: c.scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        PinnedHeaderSliver(
                          child: ColoredBox(
                            color: theme.scaffoldBackgroundColor,
                            child: ProductCountChips(c),
                          ),
                        ),
                        if (c.products.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(child: _footer(c)),
                          )
                        else ...[
                          DecoratedSliver(
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            sliver: SliverList.separated(
                              itemCount: c.products.length,
                              separatorBuilder: (_, _) => const Divider(
                                indent: 82,
                                endIndent: 16,
                                height: 1,
                              ),
                              itemBuilder: (_, i) {
                                final row = c.products[i];
                                return InkWell(
                                  onTap: () => _open(row),
                                  child: _ProductRow(row, c.currency.value),
                                );
                              },
                            ),
                          ),
                          if (showFooter) SliverToBoxAdapter(child: _footer(c)),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 88)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  });

  Widget _footer(ProductController c) {
    if (c.loading.value) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (c.error.value case final error?) {
      return EmptyStateWidget(
        icon: Icons.cloud_off_outlined,
        title: error,
        action: OutlinedButton(onPressed: c.retry, child: Text('retry'.tr)),
      );
    }
    return EmptyStateWidget(
      icon: c.narrowed ? Icons.search_off_rounded : Icons.inventory_2_outlined,
      title: (c.narrowed ? 'catalog_no_matches' : 'manage_no_products').tr,
    );
  }
}

class _ProductListLayout extends StatelessWidget {
  const _ProductListLayout({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      final wide = constraints.maxWidth >= 900;
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 1400 : 900),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                if (wide)
                  const SizedBox(width: 248, child: ProductCatalogSidebar()),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _ProductRow extends StatelessWidget {
  const _ProductRow(this.product, this.currency);
  final Json product;
  final String currency;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = catalogLabel(product);
    final metadata = [
      product['code'],
      product['category_name'],
    ].whereType<String>().where((v) => v.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox.square(
              dimension: 52,
              child: NetworkCachedImageWidget(
                imageUrl: product['image_url'] as String?,
                label: name,
                cacheWidth: 160,
                fallback: _InitialTile(
                  name: name,
                  seed: product['id'].toString(),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (metadata.isNotEmpty)
                  Text(
                    metadata,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .32,
            ),
            child: Text(
              (product['price_minor'] as int).toMinorCurrency(currency),
              textAlign: TextAlign.end,
              style: theme.textTheme.titleSmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _InitialTile extends StatelessWidget {
  const _InitialTile({required this.name, required this.seed});
  final String name, seed;
  static const tones = [
    (Color(0xffe3eee9), Color(0xff285c49)),
    (Color(0xfff6ead9), Color(0xff795425)),
    (Color(0xffe4ecf6), Color(0xff37597d)),
    (Color(0xffefe7f1), Color(0xff705173)),
  ];
  @override
  Widget build(BuildContext context) {
    final (surface, ink) =
        tones[seed.codeUnits.fold(0, (a, b) => a + b) % tones.length];
    return ExcludeSemantics(
      child: ColoredBox(
        color: surface,
        child: Center(
          child: Text(
            (name.trim().characters.firstOrNull ?? '').toUpperCase(),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(color: ink),
          ),
        ),
      ),
    );
  }
}
