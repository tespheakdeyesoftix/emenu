import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/empty_state_widget.dart';
import '../../shared/forms/search_input_field.dart';
import '../../shared/mobile_pull_to_refresh.dart';
import 'customer_controller.dart';
import 'widgets/customer_directory_row.dart';

class CustomerScreen extends GetView<CustomerController> {
  const CustomerScreen({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final rows = c.customers;
    final searching = c.term.value.trim().isNotEmpty;
    final editable = c.service.canWrite;
    final refreshing = c.refreshing.value;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: SearchInputField(
                      controller: c.search,
                      hintText: 'customer_directory_search'.tr,
                      onChanged: (value) => c.term.value = value,
                      onSubmitted: (value) => c.term.value = value,
                      onClear: () {
                        c.search.clear();
                        c.term.value = '';
                      },
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: 'refresh'.tr,
                    icon: const Icon(Icons.refresh),
                    onPressed: refreshing ? null : c.reload,
                  ),
                ],
              ),
            ),
            if (refreshing) const LinearProgressIndicator(minHeight: 2),
            if (rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  (rows.length == 1
                          ? 'customer_directory_one'
                          : 'customer_directory_count')
                      .trParams({'count': '${rows.length}'}),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobilePullToRefresh(
                    onRefresh: c.reload,
                    child: CustomScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        if (rows.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: EmptyStateWidget(
                              icon: Icons.person_search_outlined,
                              title:
                                  (searching
                                          ? 'customer_no_results'
                                          : 'customer_directory_empty')
                                      .tr,
                            ),
                          )
                        else
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              0,
                              16,
                              editable ? 88 : 12,
                            ),
                            sliver: DecoratedSliver(
                              decoration: BoxDecoration(
                                color: colors.surface,
                                border: Border.all(
                                  color: colors.outlineVariant,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              sliver: SliverList.separated(
                                itemCount: rows.length,
                                separatorBuilder: (_, _) => const Divider(
                                  height: 1,
                                  indent: 70,
                                  endIndent: 16,
                                ),
                                itemBuilder: (context, index) {
                                  final customer = rows[index];
                                  final id = customer['id'];
                                  return CustomerDirectoryRow(
                                    key: id is String ? ValueKey(id) : null,
                                    customer: customer,
                                    onTap: () =>
                                        c.edit(context, customer: customer),
                                  );
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (editable)
                    PositionedDirectional(
                      end: 16,
                      bottom: 16,
                      child: FloatingActionButton(
                        heroTag: null,
                        tooltip: 'add_customer'.tr,
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                        onPressed: () => c.edit(context),
                        child: const Icon(Icons.person_add_alt_1_outlined),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  });
}
