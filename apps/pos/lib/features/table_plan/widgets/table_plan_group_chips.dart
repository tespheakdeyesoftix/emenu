import 'dart:math';

import 'package:flutter/material.dart';

import '../../../shared/seating_labels.dart';
import '../table_plan_models.dart';

class TablePlanGroupChips extends StatelessWidget {
  const TablePlanGroupChips({
    super.key,
    required this.groups,
    required this.counts,
    required this.selectedId,
    required this.onSelect,
    required this.showManagement,
    required this.onAdd,
    required this.onReorder,
    this.scrollController,
  });

  final List<TablePlanGroup> groups;
  final Map<String, int> counts;
  final String? selectedId;
  final ValueChanged<String>? onSelect;
  final bool showManagement;
  final VoidCallback? onAdd;
  final ReorderCallback? onReorder;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: max(48, MediaQuery.textScalerOf(context).scale(16) + 32),
    child: ReorderableListView.builder(
      scrollDirection: Axis.horizontal,
      scrollController: scrollController,
      primary: false,
      buildDefaultDragHandles: false,
      itemCount: groups.length,
      onReorderItem: onReorder ?? (_, _) {},
      itemBuilder: (_, index) {
        final group = groups[index];
        final selected = group.id == selectedId;
        return Padding(
          key: ValueKey('table-plan-group-${group.id}'),
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Center(
            child: Stack(
              children: [
                ChoiceChip(
                  showCheckmark: false,
                  selected: selected,
                  side: selected
                      ? BorderSide(color: Theme.of(context).colorScheme.primary)
                      : null,
                  avatar: showManagement
                      ? const Icon(Icons.drag_indicator, size: 18)
                      : null,
                  label: Text('${group.name} · ${counts[group.id] ?? 0}'),
                  onSelected: onSelect == null
                      ? null
                      : (_) => onSelect!(group.id),
                ),
                if (showManagement && onReorder != null)
                  // ChoiceChip routes avatar taps to the label. Put the drag
                  // target over the handle so the rest of the chip can select.
                  PositionedDirectional(
                    start: 4,
                    top: 0,
                    bottom: 0,
                    width: 28,
                    child: ReorderableDragStartListener(
                      key: ValueKey('table-plan-group-drag-${group.id}'),
                      index: index,
                      child: const MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        hitTestBehavior: HitTestBehavior.opaque,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
      footer: showManagement
          ? Center(
              child: ActionChip(
                key: const ValueKey('table-plan-add-group'),
                avatar: const Icon(Icons.add, size: 18),
                label: Text(context.seatingText('table_group_add')),
                onPressed: onAdd,
              ),
            )
          : null,
    ),
  );
}
