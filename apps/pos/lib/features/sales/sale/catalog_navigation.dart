import 'package:collection/collection.dart';

import '../../../core/pos_api.dart';
import '../../../helpers/helper.dart' show catalogLabel;
import 'sale_screen_settings.dart';

typedef _ProductSortKey = ({String label, String group});

/// The cached catalog is a scoped tree; no requests are needed to open folders.
class CatalogNavigation {
  CatalogNavigation(Json catalog, {this.rootId, this.restrictToRoot = false})
    : mode = catalog['mode'] as String? ?? 'category' {
    final source = jsonRows(catalog['nodes']);
    final allowed = <String>{};
    if (restrictToRoot && source.any((node) => node['id'] == rootId)) {
      allowed.add(rootId!);
      var added = true;
      while (added) {
        added = false;
        for (final node in source) {
          if (allowed.contains(node['parent_id']) &&
              allowed.add(node['id'] as String)) {
            added = true;
          }
        }
      }
    }
    nodes = restrictToRoot
        ? source
              .where((node) => allowed.contains(node['id']))
              .map(
                (node) =>
                    node['id'] == rootId ? {...node, 'parent_id': null} : node,
              )
              .toList()
        : source;
    byId = {for (final node in nodes) node['id'] as String: node};
    for (final node in nodes) {
      final parent = parentOf(node['id'] as String);
      (_childrenByParent[parent] ??= []).add(node);
    }
  }

  final String mode;
  final String? rootId;
  final bool restrictToRoot;
  final _childrenByParent = <String?, List<Json>>{};
  late final List<Json> nodes;
  late final Map<String, Json> byId;

  String? parentOf(String id) {
    final parent = byId[id]?['parent_id'] as String?;
    return parent != id && byId.containsKey(parent) ? parent : null;
  }

  List<Json> childrenOf(String? id) => _childrenByParent[id] ?? const [];

  /// Group identities keep duplicate labels together. Ties within each group
  /// retain catalog order, and unassigned products go last.
  void sortProducts(
    List<Json> products,
    SaleProductSort sort,
    String language, {
    String? sectionId,
  }) {
    if (sort == SaleProductSort.sortOrder || products.length < 2) return;

    String label(Json row) =>
        catalogLabel(row, language: language).toLowerCase();
    int compareKeys(_ProductSortKey left, _ProductSortKey right) {
      if (left.label.isEmpty != right.label.isEmpty) {
        return left.label.isEmpty ? 1 : -1;
      }
      final compared = compareNatural(left.label, right.label);
      return compared != 0 ? compared : left.group.compareTo(right.group);
    }

    _ProductSortKey firstKey(Iterable<_ProductSortKey> keys) {
      var first = (label: '', group: '');
      for (final key in keys) {
        if (compareKeys(key, first) < 0) first = key;
      }
      return first;
    }

    final scope = mode == 'menu' && sectionId != null
        ? sectionIds(sectionId)
        : null;
    final ancestors = <String, Set<String>>{};
    _ProductSortKey menuKey(Json product) {
      if (mode != 'menu') {
        final menus = jsonRows(product['menu_labels']);
        final parents = {
          for (final menu in menus)
            for (final id in menu['ancestor_ids'] as List? ?? const [])
              if (id is String) id,
        };
        return firstKey([
          for (final menu in menus)
            if (!parents.contains(menu['id']))
              (label: label(menu), group: menu['id'] as String? ?? label(menu)),
        ]);
      }
      var ids = assignments(product).where(byId.containsKey).toSet();
      if (scope != null) {
        final scoped = ids.where(scope.contains).toSet();
        if (scoped.isNotEmpty) ids = scoped;
      }
      final parents = <String>{};
      for (final id in ids) {
        parents.addAll(
          ancestors.putIfAbsent(
            id,
            () => {
              for (final node in pathTo(id))
                if (node['id'] != id) node['id'] as String,
            },
          ),
        );
      }
      // A shared parent assignment must not hide distinct child menus.
      return firstKey([
        for (final id in ids)
          if (!parents.contains(id)) (label: label(byId[id]!), group: id),
      ]);
    }

    _ProductSortKey categoryKey(Json product) {
      final id = product['category_id'] as String?;
      final node = mode == 'category' ? byId[id] : null;
      final name = node == null
          ? (product['category_name'] as String? ?? '').trim().toLowerCase()
          : label(node);
      return (label: name, group: id ?? name);
    }

    final keys = {
      for (final product in products)
        product['id']: switch (sort) {
          SaleProductSort.category => categoryKey(product),
          SaleProductSort.menu => menuKey(product),
          SaleProductSort.productCode => (
            label: (product['code']?.toString() ?? '').trim().toLowerCase(),
            group: '',
          ),
          SaleProductSort.productName => (label: label(product), group: ''),
          SaleProductSort.sortOrder => (label: '', group: ''),
        },
    };
    mergeSort(
      products,
      compare: (a, b) => compareKeys(keys[a['id']]!, keys[b['id']]!),
    );
  }

  Set<String> sectionIds(String id) {
    if (nodes.isEmpty && !restrictToRoot) return {id};
    if (!byId.containsKey(id)) return {};
    final ids = {id};
    final pending = [id];
    while (pending.isNotEmpty) {
      for (final child in childrenOf(pending.removeLast())) {
        final childId = child['id'] as String;
        if (ids.add(childId)) pending.add(childId);
      }
    }
    return ids;
  }

  /// The default menu provides scope, while its children start the visible UI.
  List<Json> get navigationRoots => childrenOf(restrictToRoot ? rootId : null);

  List<Json> pathTo(String? id) {
    final path = <Json>[];
    final visited = <String>{};
    while (id != null && visited.add(id) && byId.containsKey(id)) {
      path.add(byId[id]!);
      id = parentOf(id);
    }
    return path.reversed.toList();
  }

  Iterable<String> assignments(Json product) => mode == 'menu'
      ? (product['menu_ids'] as List? ?? const []).cast<String>()
      : [if (product['category_id'] case final String id) id];

  List<Json> scopedProducts(List<Json> products) => restrictToRoot
      ? products
            .where((product) => assignments(product).any(byId.containsKey))
            .toList()
      : products;

  /// The selling grid handles deeper levels itself. A full tree can omit the limit.
  List<({Json node, int depth})> treeRows(
    Set<String> expanded, {
    int? maxDepth = 1,
  }) {
    final rows = <({Json node, int depth})>[];
    final visited = <String>{};
    void visit(String? parent, int depth) {
      for (final node in childrenOf(parent)) {
        final id = node['id'] as String;
        if (!visited.add(id)) continue;
        rows.add((node: node, depth: depth));
        if ((maxDepth == null || depth < maxDepth) && expanded.contains(id)) {
          visit(id, depth + 1);
        }
      }
    }

    visit(restrictToRoot ? rootId : null, 0);
    return rows;
  }
}
