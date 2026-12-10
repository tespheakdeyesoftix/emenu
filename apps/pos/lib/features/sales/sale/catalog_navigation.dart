import 'package:collection/collection.dart';

import '../../../core/pos_api.dart';
import '../../../helpers/helper.dart' show catalogLabel;
import 'sale_screen_settings.dart';

typedef _ProductSortKey = ({String label, String group});

num? _sortOrder(Json? row) => switch (row?['sort_order']) {
  final num order => order,
  _ => null,
};

Comparator<Json> _sortComparator<T>(
  List<Json> rows,
  T? Function(Json, int) readKey,
  Comparator<T> compare,
  SaleSortDirection direction,
) {
  final keys = {
    for (final (index, row) in rows.indexed) row['id']: readKey(row, index),
  };
  return (left, right) {
    final a = keys[left['id']];
    final b = keys[right['id']];
    if (a == null) return b == null ? 0 : 1;
    if (b == null) return -1;
    return direction.apply(compare(a, b));
  };
}

/// The cached catalog is a scoped tree; no requests are needed to open folders.
class CatalogNavigation {
  CatalogNavigation(
    Json catalog, {
    this.rootId,
    this.restrictToRoot = false,
    SaleSortRule<SaleFolderSort>? folderSort,
    String? folderLanguage,
  }) : mode = catalog['mode'] as String? ?? 'category' {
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
    if (folderSort != null) {
      for (final siblings in _childrenByParent.values) {
        final compare = switch (folderSort.field) {
          SaleFolderSort.sortOrder => _sortComparator<num>(
            siblings,
            (node, _) => _sortOrder(node),
            (a, b) => a.compareTo(b),
            folderSort.direction,
          ),
          SaleFolderSort.name => _sortComparator<String>(
            siblings,
            (node, _) =>
                catalogLabel(node, language: folderLanguage).toLowerCase(),
            compareNatural,
            folderSort.direction,
          ),
        };
        mergeSort(siblings, compare: compare);
      }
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

  /// The next rule breaks ties. Complete ties retain the cached catalog order.
  void sortProducts(
    List<Json> products,
    List<SaleSortRule<SaleProductSort>> rules,
    String language, {
    String? sectionId,
  }) {
    if (products.length < 2 || rules.isEmpty) return;

    String label(Json row) =>
        catalogLabel(row, language: language).toLowerCase();
    int compareKeys(_ProductSortKey left, _ProductSortKey right) {
      final compared = compareNatural(left.label, right.label);
      return compared != 0 ? compared : left.group.compareTo(right.group);
    }

    final scope = mode == 'menu' && sectionId != null
        ? sectionIds(sectionId)
        : null;
    final ancestors = <String, Set<String>>{};
    final categories = <String, _ProductSortKey>{};
    _ProductSortKey? resolveGroup(Json product) {
      if (mode != 'menu') {
        final id = product['category_id'] as String?;
        if (id == null) return null;
        return categories.putIfAbsent(id, () {
          final node = byId[id];
          final cachedName = (product['category_name'] as String? ?? '').trim();
          final name = node == null
              ? (cachedName.isEmpty ? id : cachedName).toLowerCase()
              : label(node);
          return (label: name, group: id);
        });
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
      return minBy(
        [
          for (final id in ids)
            if (!parents.contains(id)) (label: label(byId[id]!), group: id),
        ],
        (key) => key,
        compare: compareKeys,
      );
    }

    final groups = <Object?, _ProductSortKey?>{};
    _ProductSortKey? groupKey(Json product, int _) =>
        groups.putIfAbsent(product['id'], () => resolveGroup(product));

    Comparator<Json> groupOrderComparator(SaleSortDirection direction) {
      final byOrder = _sortComparator<num>(
        products,
        (product, index) => _sortOrder(byId[groupKey(product, index)?.group]),
        (a, b) => a.compareTo(b),
        direction,
      );
      final byGroup = _sortComparator<_ProductSortKey>(
        products,
        groupKey,
        compareKeys,
        SaleSortDirection.ascending,
      );
      return (a, b) {
        final order = byOrder(a, b);
        // Resolve equal folder ranks before applying the next product rule.
        return order != 0 ? order : byGroup(a, b);
      };
    }

    final hasSortOrder = products.any((row) => row['sort_order'] is num);
    final comparisons = [
      for (final rule in rules)
        switch (rule.field) {
          SaleProductSort.catalogGroup => _sortComparator<_ProductSortKey>(
            products,
            groupKey,
            compareKeys,
            rule.direction,
          ),
          SaleProductSort.catalogGroupSortOrder => groupOrderComparator(
            rule.direction,
          ),
          SaleProductSort.sortOrder => _sortComparator<num>(
            products,
            // Older offline snapshots preserve the server's order only.
            (row, index) => hasSortOrder ? _sortOrder(row) : index,
            (a, b) => a.compareTo(b),
            rule.direction,
          ),
          SaleProductSort.productCode => _sortComparator<String>(
            products,
            (row, _) {
              final code = (row['code']?.toString() ?? '').trim().toLowerCase();
              return code.isEmpty ? null : code;
            },
            compareNatural,
            rule.direction,
          ),
          SaleProductSort.productName => _sortComparator<String>(
            products,
            (row, _) => label(row),
            compareNatural,
            rule.direction,
          ),
        },
    ];
    mergeSort(
      products,
      compare: (a, b) {
        for (final compare in comparisons) {
          final result = compare(a, b);
          if (result != 0) return result;
        }
        return 0;
      },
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
