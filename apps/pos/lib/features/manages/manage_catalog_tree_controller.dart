import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../helpers/helper.dart';
import '../sales/sale/catalog_navigation.dart';
import 'manage_service.dart';

class ManageCatalogTreeController extends GetxController {
  ManageCatalogTreeController(this.service, {required this.menus});

  final ManageService service;
  final bool menus;
  final tree = CatalogNavigation(const {}).obs;
  final parent = RxnString();
  final query = ''.obs;
  final loading = false.obs;
  final error = RxnString();
  final menusDisabled = false.obs;
  final search = TextEditingController();
  final scroll = ScrollController(keepScrollOffset: false);
  Timer? _searchDelay;

  @override
  void onInit() {
    super.onInit();
    unawaited(load());
  }

  List<Json> get rows {
    final current = tree.value;
    final term = query.value;
    if (term.isEmpty) return current.childrenOf(parent.value);
    final words = term.split(RegExp(r'\s+'));
    return current.nodes.where((node) {
      final path = current.pathTo(node['id'] as String);
      final names = [
        for (final ancestor in path)
          for (final key in ['name', 'name_km', 'name_en', 'name_zh'])
            if (ancestor[key] case final String name) name,
      ].join(' ').toLowerCase();
      return words.every(names.contains);
    }).toList();
  }

  String pathLabel(String? id) =>
      tree.value.pathTo(id).map(catalogLabel).join(' › ');

  Future<Json> fetchTree() => service.productCreateOptions();

  void applyOptions(Json response) {
    menusDisabled.value = menus && response['menus_enabled'] == false;
  }

  Future<void> load() async {
    if (isClosed || loading.value || !service.allowed) return;
    loading.value = true;
    error.value = null;
    try {
      final response = await fetchTree();
      if (isClosed) return;
      final rows = jsonRows(response[menus ? 'menus' : 'categories']);
      final next = CatalogNavigation({'nodes': rows});
      applyOptions(response);
      final path = tree.value.pathTo(parent.value).reversed;
      parent.value = path
          .map((node) => node['id'] as String)
          .where(next.byId.containsKey)
          .firstOrNull;
      tree.value = next;
    } catch (failure) {
      if (!isClosed) {
        error.value = failure is PosApiError && failure.status == 0
            ? 'manage_catalog_connection_error'.tr
            : manageError(failure);
      }
    } finally {
      if (!isClosed) loading.value = false;
    }
  }

  void changeSearch(String input) {
    _searchDelay?.cancel();
    _searchDelay = Timer(
      const Duration(milliseconds: 700),
      () => applySearch(input),
    );
  }

  void applySearch(String input) {
    _searchDelay?.cancel();
    query.value = input.trim().toLowerCase();
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void browse(String? id) {
    search.clear();
    applySearch('');
    parent.value = id;
  }

  @override
  void onClose() {
    _searchDelay?.cancel();
    search.dispose();
    scroll.dispose();
    super.onClose();
  }
}
