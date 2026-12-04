import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../helpers/helper.dart';
import '../../shared/empty_state_widget.dart';
import '../../shared/forms/search_input_field.dart';
import '../../shared/mobile_pull_to_refresh.dart';
import 'manage_catalog_tree_controller.dart';

class ManageCatalogTreeScreen extends GetView<ManageCatalogTreeController> {
  const ManageCatalogTreeScreen({super.key, required this.title});

  final String title;
  Widget? headerAction(BuildContext context, {required bool enabled}) => null;
  Widget? addAction(BuildContext context) => null;
  Widget? rowAction(BuildContext context, Json row) => null;
  String? rowStatus(Json row) => null;
  String? get notice => null;
  bool get readOnly =>
      (controller.service.register.snapshot.value?['context']
          as Map?)?['read_only'] ==
      true;

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final allowed = c.service.allowed;
    final loading = c.loading.value;
    final disabled = c.menusDisabled.value;
    final error = c.error.value;
    final tree = c.tree.value;
    final parent = c.parent.value;
    final searching = c.query.value.isNotEmpty;
    final rows = c.rows;
    final icon = c.menus ? Icons.menu_book_outlined : Icons.folder_outlined;
    final emptyTitle = switch ((disabled, searching, c.menus)) {
      (true, _, _) => 'manage_pos_menus_disabled',
      (_, true, _) => 'manage_no_catalog_matches',
      (_, _, true) => 'manage_no_pos_menus',
      _ => 'manage_empty_categories',
    };
    final theme = Theme.of(context);
    final header = allowed
        ? headerAction(context, enabled: !disabled && !readOnly && !loading)
        : null;
    final add = allowed ? addAction(context) : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(title.tr),
        actions: [
          if (allowed)
            IconButton(
              onPressed: loading ? null : c.load,
              icon: const Icon(Icons.refresh),
              tooltip: 'refresh'.tr,
            ),
        ],
      ),
      floatingActionButton: add,
      body: !allowed
          ? EmptyStateWidget(
              icon: Icons.lock_outline,
              title: 'PERMISSION_DENIED'.tr,
            )
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 12),
                        if (header != null)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: header,
                          ),
                        if (readOnly)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text('READ_ONLY'.tr),
                          ),
                        if (notice case final String text)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(text),
                          ),
                        if (!disabled && tree.nodes.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          SearchInputField(
                            controller: c.search,
                            hintText:
                                (c.menus
                                        ? 'manage_search_pos_menus'
                                        : 'manage_search_categories')
                                    .tr,
                            onChanged: c.changeSearch,
                            onSubmitted: c.applySearch,
                            onClear: () {
                              c.search.clear();
                              c.applySearch('');
                            },
                          ),
                          if (!searching && parent != null)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.arrow_upward),
                              title: Text(c.pathLabel(parent)),
                              subtitle: Text('manage_parent_folder'.tr),
                              onTap: () => c.browse(tree.parentOf(parent)),
                            ),
                        ],
                        const SizedBox(height: 10),
                        if (loading)
                          const LinearProgressIndicator(minHeight: 2),
                        if (error != null && rows.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              error,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                        Expanded(
                          child: rows.isEmpty
                              ? loading
                                    ? const SizedBox.shrink()
                                    : EmptyStateWidget(
                                        icon: icon,
                                        title: error ?? emptyTitle.tr,
                                        action: error == null
                                            ? null
                                            : TextButton(
                                                onPressed: c.load,
                                                child: Text('retry'.tr),
                                              ),
                                      )
                              : MobilePullToRefresh(
                                  onRefresh: c.load,
                                  child: ListView.separated(
                                    controller: c.scroll,
                                    padding: EdgeInsets.only(
                                      bottom: add == null ? 16 : 88,
                                    ),
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior
                                            .onDrag,
                                    itemCount: rows.length,
                                    separatorBuilder: (_, _) =>
                                        const Divider(height: 1, indent: 56),
                                    itemBuilder: (_, index) {
                                      final row = rows[index];
                                      final id = row['id'] as String;
                                      final hasChildren = tree
                                          .childrenOf(id)
                                          .isNotEmpty;
                                      final path = searching
                                          ? c.pathLabel(tree.parentOf(id))
                                          : '';
                                      final subtitle = [
                                        if (path.isNotEmpty) path,
                                        if (rowStatus(row)
                                            case final String status)
                                          status,
                                      ].join(' · ');
                                      final action = rowAction(context, row);
                                      return ListTile(
                                        key: ValueKey(id),
                                        leading: Icon(icon),
                                        title: Text(catalogLabel(row)),
                                        subtitle: subtitle.isEmpty
                                            ? null
                                            : Text(subtitle),
                                        trailing: action == null && !hasChildren
                                            ? null
                                            : Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  ?action,
                                                  if (hasChildren)
                                                    const Icon(
                                                      Icons.chevron_right,
                                                    ),
                                                ],
                                              ),
                                        onTap: hasChildren
                                            ? () {
                                                FocusManager
                                                    .instance
                                                    .primaryFocus
                                                    ?.unfocus();
                                                c.browse(id);
                                              }
                                            : null,
                                      );
                                    },
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  });
}
