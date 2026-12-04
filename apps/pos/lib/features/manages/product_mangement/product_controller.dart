import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../sales/sale/catalog_navigation.dart';
import '../manage_service.dart';
import 'product_list_options.dart';

class ProductController extends GetxController {
  ProductController(this.service);
  static const defaultSort = ProductSort.newest;
  static const _searchDelay = Duration(milliseconds: 700);
  final ManageService service;
  final products = <Json>[].obs;
  final loading = false.obs, hasMore = false.obs;
  final error = RxnString();
  final currency = 'USD'.obs;
  int _nextPage = 1;
  final search = TextEditingController();
  final scroll = ScrollController(keepScrollOffset: false);
  final showBackToTop = false.obs;
  final searchOpen = false.obs;
  final sort = defaultSort.obs;
  final filters = const ProductFilters().obs;
  final filterCategories = <Json>[].obs, revenueGroups = <Json>[].obs;
  final expandedCategories = <String>{}.obs;
  CatalogNavigation get categoryTree =>
      CatalogNavigation({'nodes': filterCategories.toList()});
  final optionsReady = false.obs;
  final chip = 'all'.obs;
  final counts = <String, int>{}.obs;
  Future<void> selectChip(String key) async {
    if (chip.value == key) return;
    chip.value = key;
    await _reloadSelection();
  }

  String _term = '';
  bool get searching => _term.isNotEmpty;
  bool get narrowed =>
      searching || filters.value.count > 0 || chip.value != 'all';
  Timer? _debounce;
  int _revision = 0;
  bool _moreScheduled = false, _failedMore = false;

  void updateScrollState() {
    showBackToTop.value =
        scroll.hasClients &&
        scroll.position.hasContentDimensions &&
        scroll.position.extentBefore > 0;
    maybeLoadMore();
  }

  void scrollToTop() {
    if (!scroll.hasClients) return;
    scroll.animateTo(
      scroll.position.minScrollExtent,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void maybeLoadMore() {
    if (_moreScheduled ||
        loading.value ||
        !hasMore.value ||
        error.value != null) {
      return;
    }
    _moreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _moreScheduled = false;
      if (!isClosed &&
          service.allowed &&
          !loading.value &&
          hasMore.value &&
          error.value == null &&
          scroll.hasClients &&
          scroll.position.hasContentDimensions &&
          scroll.position.extentAfter < 280) {
        unawaited(load(more: true));
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> retry() => load(more: _failedMore);

  void changeSearch(String input) {
    final term = input.trim();
    if (term == _term) return;
    _term = term;
    _revision++;
    _debounce?.cancel();
    hasMore.value = false;
    error.value = null;
    loading.value = true;
    _debounce = Timer(_searchDelay, () {
      products.clear();
      unawaited(load());
    });
  }

  Future<void> setSort(ProductSort value) async {
    if (sort.value == value) return;
    sort.value = value;
    await _reloadSelection();
  }

  Future<void> setFilters(ProductFilters value) async {
    if (filters.value == value) return;
    if (value.categoryId != filters.value.categoryId &&
        value.categoryId != null) {
      expandedCategories.addAll(
        categoryTree
            .pathTo(value.categoryId)
            .map((node) => node['id'] as String),
      );
    }
    filters.value = value;
    await _reloadSelection();
  }

  void toggleCategoryFolder(String id) {
    if (!expandedCategories.remove(id)) expandedCategories.add(id);
  }

  Future<void> _reloadSelection() {
    products.clear();
    hasMore.value = false;
    return load();
  }

  @override
  void onClose() {
    _debounce?.cancel();
    scroll.removeListener(updateScrollState);
    scroll.dispose();
    search.dispose();
    super.onClose();
  }

  @override
  void onInit() {
    super.onInit();
    scroll.addListener(updateScrollState);
    load();
  }

  Future<void> load({bool more = false}) async {
    if (more && (loading.value || !hasMore.value)) return;
    _debounce?.cancel();
    if (!more && scroll.hasClients) scroll.jumpTo(0);
    final revision = ++_revision;
    loading.value = true;
    error.value = null;
    try {
      final page = more ? _nextPage : 1;
      final data = await service.products(
        page,
        search: _term,
        options: {
          'sort': sort.value.queryValue,
          'chip': chip.value,
          ...filters.value.query,
        },
      );
      if (isClosed || !service.allowed || revision != _revision) return;
      final rows = jsonRows(data['products']);
      if (!more && data['counts'] is Map) {
        counts.assignAll(Map<String, int>.from(data['counts']));
      }
      if (more) {
        final seen = products.map((p) => p['id']).toSet();
        products.addAll(rows.where((p) => seen.add(p['id'])));
      } else {
        products.assignAll(rows);
      }
      currency.value = data['currency'] as String;
      if (data['filter_options'] case final Map options) {
        filterCategories.assignAll(jsonRows(options['categories']));
        revenueGroups.assignAll(jsonRows(options['revenue_groups']));
        optionsReady.value = true;
      }
      hasMore.value = data['has_more'] == true;
      _nextPage = page + 1;
    } catch (e) {
      if (!isClosed && revision == _revision) {
        _failedMore = more;
        error.value = manageError(e);
      }
    } finally {
      if (!isClosed && revision == _revision) {
        loading.value = false;
        maybeLoadMore();
      }
    }
  }
}
