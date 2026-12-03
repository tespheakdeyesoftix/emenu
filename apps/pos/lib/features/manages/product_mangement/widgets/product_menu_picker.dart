import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../helpers/helper.dart';
import '../../../../shared/forms/search_input_field.dart';
import '../../../sales/sale/catalog_navigation.dart';
import '../product_detail_controller.dart';
import '../product_list_controls.dart';
import 'product_editor.dart';

Future<List<String>?> chooseProductMenus(
  BuildContext context, {
  required CatalogNavigation tree,
  required List<String> selected,
}) {
  final draft = [...selected];
  return showProductOptions<List<String>>(
    context,
    Builder(
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(
                'pd_assign_menu'.tr,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              trailing: const CloseButton(),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: StatefulBuilder(
                  builder: (context, setState) => _ProductMenuPicker(
                    tree: tree,
                    assigned: const {},
                    added: draft,
                    onSelectionChanged: () => setState(() {}),
                    enabled: true,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, draft),
                child: Text('manage_choose'.tr),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> assignProductMenus(
  BuildContext context,
  ProductDetailController controller,
) {
  final menus = controller.rows('menus');
  final tree = CatalogNavigation({'nodes': menus});
  final assigned = {
    for (final menu in menus)
      if (productFlag(menu['selected'])) menu['id'] as String,
  };
  return editProductSection(
    context,
    controller,
    title: 'pd_assign_menu',
    section: 'menus',
    initial: {'added': <String>[]},
    saveLabel: 'pd_assign_menu',
    canSubmit: (draft) => (draft['added'] as List).isNotEmpty,
    submit: (draft) => {
      'ids': [
        for (final id in assigned)
          if (tree.byId[id]?['parent_id'] != null) id,
        ...(draft['added'] as List),
      ],
    },
    fields: (_, draft, rebuild) => [
      _ProductMenuPicker(
        tree: tree,
        assigned: assigned,
        added: (draft['added'] as List).cast<String>(),
        onSelectionChanged: rebuild,
        enabled: controller.editable,
      ),
    ],
  );
}

class _ProductMenuPicker extends StatefulWidget {
  const _ProductMenuPicker({
    required this.tree,
    required this.assigned,
    required this.added,
    required this.onSelectionChanged,
    required this.enabled,
  });

  final CatalogNavigation tree;
  final Set<String> assigned;
  final List<String> added;
  final VoidCallback onSelectionChanged;
  final bool enabled;

  @override
  State<_ProductMenuPicker> createState() => _ProductMenuPickerState();
}

class _ProductMenuPickerState extends State<_ProductMenuPicker> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String? _parent;
  late final _paths = {
    for (final node in widget.tree.nodes)
      node['id'] as String: widget.tree
          .pathTo(node['id'] as String)
          .map(catalogLabel)
          .join(' › '),
  };

  void _showResults(String input) {
    _debounce?.cancel();
    final query = input.trim().toLowerCase();
    if (_query == query) return;
    _scrollToTop();
    setState(() => _query = query);
  }

  void _searchChanged(String input) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      _showResults(input);
    });
  }

  void _scrollToTop() {
    Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  void _browse(String? parent) {
    _debounce?.cancel();
    _search.clear();
    FocusScope.of(context).unfocus();
    _scrollToTop();
    setState(() {
      _parent = parent;
      _query = '';
    });
  }

  void _select(String id) {
    if (widget.added.contains(id)) {
      widget.added.remove(id);
    } else {
      widget.added.add(id);
    }
    widget.onSelectionChanged();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tree = widget.tree;
    final searching = _query.isNotEmpty;
    final rows = searching
        ? tree.nodes.where((menu) => _matches(menu))
        : tree.childrenOf(_parent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SearchInputField(
          controller: _search,
          hintText: 'pd_search_menus'.tr,
          onChanged: _searchChanged,
          onSubmitted: _showResults,
          onClear: () {
            _search.clear();
            _showResults('');
          },
        ),
        const SizedBox(height: 8),
        if (!searching && _parent != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: BackButton(
              onPressed: () => _browse(tree.parentOf(_parent!)),
            ),
            title: Text(_paths[_parent]!),
          ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              (searching ? 'pd_no_menu_matches' : 'pd_no_menus').tr,
              textAlign: TextAlign.center,
            ),
          ),
        for (final menu in rows) _menuTile(menu, searching: searching),
      ],
    );
  }

  bool _matches(Json menu) {
    final id = menu['id'] as String;
    return _paths[id]!.toLowerCase().contains(_query) ||
        [menu['name'], menu['name_en'], menu['name_km'], menu['name_zh']]
            .whereType<String>()
            .any((name) => name.toLowerCase().contains(_query));
  }

  Widget _menuTile(Json menu, {required bool searching}) {
    final id = menu['id'] as String;
    final name = catalogLabel(menu);
    final hasChildren = widget.tree.childrenOf(id).isNotEmpty;
    final assigned = widget.assigned.contains(id);
    final selectable = menu['parent_id'] != null && !assigned && widget.enabled;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: menu['parent_id'] != null || assigned
          ? Tooltip(
              message: assigned
                  ? 'pd_assigned_menu'.tr
                  : 'pd_select_menu'.trParams({'menu': name}),
              child: Checkbox(
                value: assigned || widget.added.contains(id),
                onChanged: selectable ? (_) => _select(id) : null,
              ),
            )
          : const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Icon(Icons.folder_outlined),
            ),
      title: Text(name),
      subtitle: searching && widget.tree.parentOf(id) != null
          ? Text(_paths[widget.tree.parentOf(id)]!)
          : null,
      trailing: hasChildren
          ? IconButton(
              tooltip: 'pd_open_menu'.trParams({'menu': name}),
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => _browse(id),
            )
          : null,
      onTap: hasChildren
          ? () => _browse(id)
          : selectable
          ? () => _select(id)
          : null,
    );
  }
}
