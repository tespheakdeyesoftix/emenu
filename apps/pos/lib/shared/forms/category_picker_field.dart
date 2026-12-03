import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../features/sales/sale/catalog_navigation.dart';
import '../../helpers/helper.dart';

/// Tapping a folder browses its children. Parents and leaves are both selectable.
/// Returns the category ID, even when several branches contain the same name.
class CategoryPickerField extends StatelessWidget {
  const CategoryPickerField({
    super.key,
    required this.categories,
    required this.value,
    required this.onChanged,
    this.validator,
    this.emptyLabel,
    this.showLabel = true,
  });
  final List<Json> categories;
  final String? value;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;
  final String? emptyLabel;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final tree = CatalogNavigation({'nodes': categories});
    final path = tree.pathTo(value).map(catalogLabel).join(' › ');
    return FormField<String>(
      key: ValueKey(value),
      initialValue: value,
      enabled: onChanged != null,
      validator: validator,
      builder: (field) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onChanged == null
            ? null
            : () async {
                FocusManager.instance.primaryFocus?.unfocus();
                final picker = _CategoryPicker(tree: tree, selected: value);
                final id = MediaQuery.sizeOf(context).width < 600
                    ? await showModalBottomSheet<String>(
                        context: context,
                        useSafeArea: true,
                        isScrollControlled: true,
                        showDragHandle: true,
                        builder: (ctx) => Padding(
                          padding: EdgeInsets.only(
                            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
                          ),
                          child: FractionallySizedBox(
                            heightFactor: .85,
                            child: picker,
                          ),
                        ),
                      )
                    : await showDialog<String>(
                        context: context,
                        builder: (_) => Dialog(
                          clipBehavior: Clip.antiAlias,
                          child: SizedBox(
                            width: 480,
                            height: 560,
                            child: picker,
                          ),
                        ),
                      );
                if (id == null || !context.mounted || !field.mounted) return;
                field.didChange(id);
                onChanged?.call(id);
              },
        child: InputDecorator(
          isEmpty: path.isEmpty,
          decoration: InputDecoration(
            labelText: showLabel ? 'sell_sort_category'.tr : null,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            enabled: onChanged != null,
            prefixIcon: const Icon(Icons.folder_outlined),
            suffixIcon: const Icon(Icons.unfold_more_rounded),
            errorText: field.errorText,
          ),
          child: Text(
            path.isEmpty ? (emptyLabel ?? 'manage_select_category'.tr) : path,
            style: path.isEmpty
                ? TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({required this.tree, required this.selected});
  final CatalogNavigation tree;
  final String? selected;
  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  late String? parent = widget.selected == null
      ? null
      : widget.tree.parentOf(widget.selected!);
  final search = TextEditingController();
  final scroll = ScrollController();
  String query = '';
  late final paths = {
    for (final row in widget.tree.nodes)
      row['id']: widget.tree.pathTo(row['id']).map(catalogLabel).join(' › '),
  };

  void browse(String? id) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() => parent = id);
  }

  void filter(String text) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() => query = text.trim().toLowerCase());
  }

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tree = widget.tree;
    final theme = Theme.of(context);
    final searching = query.isNotEmpty;
    final current = tree.byId[parent];
    final rows = searching
        ? tree.nodes
              .where((r) => paths[r['id']]!.toLowerCase().contains(query))
              .toList()
        : tree.childrenOf(parent);
    return SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'manage_select_category'.tr,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const CloseButton(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: search,
              onChanged: filter,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'manage_search_categories'.tr,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        tooltip: 'clear_search'.tr,
                        onPressed: () {
                          search.clear();
                          filter('');
                        },
                      ),
              ),
            ),
          ),
          if (current != null && !searching)
            ListTile(
              leading: BackButton(
                onPressed: () => browse(tree.parentOf(parent!)),
              ),
              title: Text(
                catalogLabel(current),
                style: theme.textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: tree.parentOf(parent!) == null
                  ? null
                  : Text(
                      paths[tree.parentOf(parent!)]!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              trailing: TextButton(
                onPressed: () => Navigator.pop(context, parent),
                child: Text('manage_choose'.tr),
              ),
            ),
          const SizedBox(height: 8),
          const Divider(height: 1),
          Expanded(
            child: rows.isEmpty
                ? Center(child: Text('manage_no_category_matches'.tr))
                : ListView.separated(
                    controller: scroll,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: rows.length,
                    separatorBuilder: (_, _) =>
                        const Divider(indent: 64, height: 1),
                    itemBuilder: (_, i) {
                      final row = rows[i], id = row['id'] as String;
                      final folder = tree.childrenOf(id).isNotEmpty,
                          checked = id == widget.selected;
                      return ListTile(
                        leading: Icon(
                          folder
                              ? Icons.folder_outlined
                              : Icons.label_outline_rounded,
                        ),
                        title: Text(catalogLabel(row)),
                        subtitle: searching ? Text(paths[id]!) : null,
                        selected: checked,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (checked) const Icon(Icons.check_rounded),
                            if (folder && !searching)
                              const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                        onTap: () => folder && !searching
                            ? browse(id)
                            : Navigator.pop(context, id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
