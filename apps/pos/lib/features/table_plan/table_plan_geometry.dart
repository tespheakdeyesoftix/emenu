import 'dart:math' as math;
import 'dart:ui';

import 'table_plan_models.dart';

Offset tablePlanDelta(Offset screenDelta, double scale) {
  if (!scale.isFinite || scale <= 0) throw ArgumentError.value(scale, 'scale');
  return screenDelta / scale;
}

TablePlacement moveTable(
  TablePlacement table,
  Offset delta,
  TableLayout canvas,
) => table.copyWith(
  x: (table.x + delta.dx).clamp(0, canvas.width - table.width),
  y: (table.y + delta.dy).clamp(0, canvas.height - table.height),
);

TablePlacement resizeTable(
  TablePlacement table,
  Offset delta,
  TableLayout canvas,
) {
  final maxWidth = canvas.width - table.x, maxHeight = canvas.height - table.y;
  if (table.shape == TablePlanShape.circle) {
    final limit = math.min(maxWidth, maxHeight);
    final size =
        (table.width + (delta.dx.abs() >= delta.dy.abs() ? delta.dx : delta.dy))
            .clamp(math.min(tablePlanMinWidth, limit), limit)
            .toDouble();
    return table.copyWith(width: size, height: size);
  }
  return table.copyWith(
    width: (table.width + delta.dx).clamp(
      math.min(tablePlanMinWidth, maxWidth),
      maxWidth,
    ),
    height: (table.height + delta.dy).clamp(
      math.min(tablePlanMinHeight, maxHeight),
      maxHeight,
    ),
  );
}

TablePlacement shapeTable(
  TablePlacement table,
  TablePlanShape shape,
  TableLayout canvas,
) {
  if (shape != TablePlanShape.circle) return table.copyWith(shape: shape);
  final size = math.min(
    math.max(table.width, table.height),
    math.min(canvas.width, canvas.height),
  );
  return table.copyWith(
    shape: shape,
    width: size,
    height: size,
    x: math.min(table.x, canvas.width - size),
    y: math.min(table.y, canvas.height - size),
  );
}

TableLayout initialTableLayout(Iterable<String> ids) {
  final tables = ids.take(500).toList();
  final columns = tables.length > 275 ? 10 : 5;
  return TableLayout(
    width: columns == 5 ? 1200 : 2320,
    height: math
        .max(800, ((tables.length + columns - 1) ~/ columns) * 180 + 40)
        .toDouble(),
    tables: [
      for (var i = 0; i < tables.length; i++)
        TablePlacement(
          tableId: tables[i],
          x: 24 + (i % columns) * 228,
          y: 24 + (i ~/ columns) * 180,
          width: 200,
          height: 160,
        ),
    ],
  );
}

double readableTableScale(TableLayout layout, {double textScale = 1}) {
  var scale = 0.65;
  for (final t in layout.tables) {
    final round =
        t.shape == TablePlanShape.circle || t.shape == TablePlanShape.oval;
    scale = math.max(
      scale,
      math.max(
        math.min(round ? 220 : 160, t.width) * textScale / t.width,
        math.min(round ? 220 : 144, t.height) * textScale / t.height,
      ),
    );
  }
  return scale;
}

double fitTableScale(
  TableLayout layout,
  Size viewport, {
  double textScale = 1,
}) => math.max(
  readableTableScale(layout, textScale: textScale),
  math.min(
    1,
    math.min(viewport.width / layout.width, viewport.height / layout.height),
  ),
);
