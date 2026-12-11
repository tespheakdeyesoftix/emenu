import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../table_plan_geometry.dart';
import '../table_plan_models.dart';
import 'table_plan_background.dart';
import 'table_plan_image_background.dart';

/// Geometry remains in logical units; only this viewport applies scaling.
class TablePlanCanvas extends StatefulWidget {
  const TablePlanCanvas({
    super.key,
    required this.layout,
    required this.tableBuilder,
    this.editable = false,
    this.selectedId,
    this.onSelect,
    this.onMove,
    this.onResize,
    this.showGrid = false,
    this.onGridChanged,
    this.dockActions = const [],
    this.fitWidth = false,
    this.bottomInset = 0,
    this.groupId,
  });
  final TableLayout layout;
  final Widget Function(TablePlacement) tableBuilder;
  final bool editable;
  final String? selectedId;
  final ValueChanged<String>? onSelect;
  final void Function(String, Offset, double)? onMove, onResize;
  final bool showGrid;
  final ValueChanged<bool>? onGridChanged;
  final List<Widget> dockActions;
  final bool fitWidth;
  final double bottomInset;
  final String? groupId;
  @override
  State<TablePlanCanvas> createState() => _TablePlanCanvasState();
}

class _TablePlanCanvasState extends State<TablePlanCanvas> {
  final horizontal = ScrollController(), vertical = ScrollController();
  double? zoom;
  double currentScale = 1;
  @override
  void dispose() {
    horizontal.dispose();
    vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      LayoutBuilder(
        builder: (context, box) {
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final minimumScale = widget.fitWidth
              ? math.min(.25, box.maxWidth / widget.layout.width)
              : readableTableScale(widget.layout, textScale: textScale);
          final scale = math.max(
            minimumScale,
            zoom ??
                (widget.fitWidth
                    ? box.maxWidth / widget.layout.width
                    : fitTableScale(
                        widget.layout,
                        box.biggest,
                        textScale: textScale,
                      )),
          );
          currentScale = scale;
          return ColoredBox(
            color: tablePlanBackgroundColor(
              widget.layout.background,
              Theme.of(context).colorScheme.surfaceContainerLow,
            ),
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                },
                scrollbars: false,
              ),
              child: Scrollbar(
                controller: horizontal,
                thumbVisibility: true,
                notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
                child: SingleChildScrollView(
                  key: const ValueKey('table-plan-horizontal'),
                  controller: horizontal,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: math.max(box.maxWidth, widget.layout.width * scale),
                    child: Scrollbar(
                      controller: vertical,
                      thumbVisibility: true,
                      notificationPredicate: (n) =>
                          n.metrics.axis == Axis.vertical,
                      child: SingleChildScrollView(
                        key: const ValueKey('table-plan-vertical'),
                        controller: vertical,
                        padding: EdgeInsets.only(bottom: widget.bottomInset),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: SizedBox(
                            width: widget.layout.width * scale,
                            height: widget.layout.height * scale,
                            child: FittedBox(
                              alignment: Alignment.topLeft,
                              fit: BoxFit.fill,
                              child: SizedBox(
                                width: widget.layout.width,
                                height: widget.layout.height,
                                child: ColoredBox(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerLow,
                                  child: Stack(
                                    clipBehavior: Clip.hardEdge,
                                    children: [
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          child: RepaintBoundary(
                                            child: CustomPaint(
                                              key: const ValueKey(
                                                'table-plan-background',
                                              ),
                                              painter:
                                                  TablePlanBackgroundPainter(
                                                    widget.layout.background,
                                                    plain: Theme.of(context)
                                                        .colorScheme
                                                        .surfaceContainerLow,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (widget.layout.image case final image?)
                                        Positioned.fill(
                                          child: TablePlanImageBackground(
                                            image: image,
                                            groupId: widget.groupId,
                                          ),
                                        ),
                                      if (widget.showGrid)
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: CustomPaint(
                                              key: const ValueKey(
                                                'table-plan-grid',
                                              ),
                                              painter: _TablePlanGridPainter(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurface,
                                                scale: scale,
                                              ),
                                            ),
                                          ),
                                        ),
                                      for (final table in widget.layout.tables)
                                        Positioned(
                                          key: ValueKey(
                                            'placement-${table.tableId}',
                                          ),
                                          left: table.x,
                                          top: table.y,
                                          width: table.width,
                                          height: table.height,
                                          child: DraggablePlanTable(
                                            placement: table,
                                            scale: scale,
                                            editable: widget.editable,
                                            selected:
                                                widget.selectedId ==
                                                table.tableId,
                                            onSelect: widget.onSelect,
                                            onMove: widget.onMove,
                                            onResize: widget.onResize,
                                            child: widget.tableBuilder(table),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            key: const ValueKey('table-plan-floating-dock'),
            elevation: 4,
            color: Theme.of(context).colorScheme.surface,
            shadowColor: Colors.black26,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...widget.dockActions,
                  if (widget.onGridChanged != null)
                    IconButton(
                      key: const ValueKey('table-plan-grid-toggle'),
                      tooltip: 'table_plan_show_grid'.tr,
                      icon: const Icon(Icons.grid_on),
                      isSelected: widget.showGrid,
                      onPressed: () => widget.onGridChanged!(!widget.showGrid),
                    ),
                  IconButton(
                    key: const ValueKey('table-plan-fit'),
                    tooltip:
                        (widget.fitWidth
                                ? 'table_plan_fit_width'
                                : 'table_plan_fit')
                            .tr,
                    onPressed: () => setState(() => zoom = null),
                    icon: const Icon(Icons.fit_screen),
                  ),
                  IconButton(
                    tooltip: 'table_plan_zoom_out'.tr,
                    icon: const Icon(Icons.remove),
                    onPressed: () => setState(() => zoom = currentScale / 1.2),
                  ),
                  IconButton(
                    tooltip: 'table_plan_zoom_in'.tr,
                    icon: const Icon(Icons.add),
                    onPressed: () =>
                        setState(() => zoom = math.min(4, currentScale * 1.2)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// Paint in layout coordinates so the grid follows zooming and scrolling.
class _TablePlanGridPainter extends CustomPainter {
  const _TablePlanGridPainter({required this.color, required this.scale});

  final Color color;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final minor = Path(), major = Path();
    for (var x = 0; x <= size.width; x += 20) {
      final path = x % 100 == 0 ? major : minor;
      path.moveTo(x.toDouble(), 0);
      path.lineTo(x.toDouble(), size.height);
    }
    for (var y = 0; y <= size.height; y += 20) {
      final path = y % 100 == 0 ? major : minor;
      path.moveTo(0, y.toDouble());
      path.lineTo(size.width, y.toDouble());
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 / scale;
    canvas.drawPath(minor, paint..color = color.withValues(alpha: .08));
    canvas.drawPath(major, paint..color = color.withValues(alpha: .18));
  }

  @override
  bool shouldRepaint(_TablePlanGridPainter oldDelegate) =>
      color != oldDelegate.color || scale != oldDelegate.scale;
}

class DraggablePlanTable extends StatefulWidget {
  const DraggablePlanTable({
    super.key,
    required this.placement,
    required this.scale,
    required this.child,
    required this.editable,
    required this.selected,
    this.onSelect,
    this.onMove,
    this.onResize,
  });
  final TablePlacement placement;
  final double scale;
  final Widget child;
  final bool editable, selected;
  final ValueChanged<String>? onSelect;
  final void Function(String, Offset, double)? onMove, onResize;
  @override
  State<DraggablePlanTable> createState() => _DraggablePlanTableState();
}

class _DraggablePlanTableState extends State<DraggablePlanTable> {
  Offset? last;
  void start(DragStartDetails details) {
    last = details.globalPosition;
    widget.onSelect?.call(widget.placement.tableId);
  }

  void update(DragUpdateDetails details, bool resize) {
    final previous = last;
    last = details.globalPosition;
    if (previous == null) return;
    (resize ? widget.onResize : widget.onMove)?.call(
      widget.placement.tableId,
      details.globalPosition - previous,
      widget.scale,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.editable) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          key: ValueKey('drag-${widget.placement.tableId}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSelect?.call(widget.placement.tableId),
          // Match the enclosing scroll views' drag threshold so a table drag
          // wins the gesture arena. Global positions still provide both axes.
          onHorizontalDragStart: start,
          onHorizontalDragUpdate: (d) => update(d, false),
          onVerticalDragStart: start,
          onVerticalDragUpdate: (d) => update(d, false),
          child: AbsorbPointer(child: widget.child),
        ),
        if (widget.selected)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 3,
                ),
              ),
            ),
          ),
        if (widget.selected)
          Positioned(
            right: 0,
            bottom: 0,
            child: Semantics(
              label: context.seatingText('table_plan_resize'),
              child: GestureDetector(
                key: ValueKey('resize-${widget.placement.tableId}'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: start,
                onHorizontalDragUpdate: (d) => update(d, true),
                onVerticalDragStart: start,
                onVerticalDragUpdate: (d) => update(d, true),
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeDownRight,
                  child: Container(
                    width: 32,
                    height: 32,
                    color: Theme.of(context).colorScheme.primaryContainer,
                    child: const Icon(Icons.open_in_full, size: 18),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
