import 'dart:ui';

import 'package:emenu_pos/features/table_plan/table_plan_geometry.dart';
import 'package:emenu_pos/features/table_plan/table_plan_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/table_plan_fixture.dart';

void main() {
  test('appearance round-trips, survives geometry edits and rejects invalid colors', () {
    final base = planLayout();
    for (final background in TablePlanBackground.values) {
      final layout = base.copyWith(
        background: background,
        tables: [base.tables.first.copyWith(backgroundColor: '#D9B99B')],
      );
      final parsed = TableLayout.fromJson(layout.toJson());
      expect(parsed.background, background);
      expect(parsed.copyWith(width: 1400).background, background);
      expect(
        moveTable(
          parsed.tables.first,
          const Offset(10, 10),
          parsed,
        ).backgroundColor,
        '#D9B99B',
      );
      expect(
        parsed.tables.first
            .copyWith(clearColor: true)
            .toJson()
            .containsKey('background_color'),
        isFalse,
      );
    }
    for (final color in ['red', '#fff', '#GGFFFF', 123]) {
      final json = base.toJson();
      json['tables'][0]['background_color'] = color;
      expect(() => TableLayout.fromJson(json), throwsFormatException);
    }
    final json = base.toJson();
    json['canvas']['background'] = 'unknown';
    expect(() => TableLayout.fromJson(json), throwsFormatException);
  });
  test('layout round-trip retains geometry only and is immutable', () {
    final input = planLayout().toJson();
    input['private'] = 'ignored';
    input['tables'][0]['status'] = 'occupied';
    final parsed = TableLayout.fromJson(input);
    expect(parsed.toJson(), planLayout().toJson());
    expect(() => parsed.tables.clear(), throwsUnsupportedError);
    expect(
      TablePlanGroup.fromJson(planGroup('main', layout: parsed, revision: 9))
          .revision,
      9,
    );
  });
  test('unsupported layouts fall back without losing revision', () {
    final group = TablePlanGroup.fromJson({
      ...planGroup('main', revision: 8),
      'table_layout_config': {'version': 2},
    });
    expect(group.layout, isNull);
    expect(group.unsupported, isTrue);
    expect(group.revision, 8);
  });
  test(
    'rejects invalid bounds, duplicate IDs, shapes and non-finite dimensions',
    () {
      for (final patch in [
        {'width': double.nan},
        {'x': -1},
        {'width': 10001},
        {'x': 1199},
        {'shape': 'triangle'},
        {'shape': 'circle'},
      ]) {
        final input = planLayout().toJson();
        input['tables'][0].addAll(patch);
        expect(() => TableLayout.fromJson(input), throwsFormatException);
      }
      final input = planLayout().toJson();
      input['tables'].add(input['tables'][0]);
      expect(() => TableLayout.fromJson(input), throwsFormatException);
    },
  );
  for (final scale in [.5, 1.0, 2.0]) {
    test('drag and resize use inverse viewport scale $scale', () {
      final layout = planLayout();
      final table = layout.tables.single;
      final delta = tablePlanDelta(Offset(30 * scale, 20 * scale), scale);
      final moved = moveTable(table, delta, layout);
      expect((moved.x, moved.y), (70, 80));
      final resized = resizeTable(table, delta, layout);
      expect((resized.width, resized.height), (230, 180));
      expect(moveTable(table, const Offset(-1000, 9000), layout).y, 640);
      final circle = shapeTable(table, TablePlanShape.circle, layout);
      final smaller = resizeTable(circle, const Offset(-1000, -1000), layout);
      expect(smaller.width, smaller.height);
      expect(smaller.width, 48);
      final smallRectangle = resizeTable(
        table,
        const Offset(-120, -100),
        layout,
      );
      expect((smallRectangle.width, smallRectangle.height), (80, 60));
    });
  }
  test(
    '500 initial placements fit the API bounds; fitting retains readable size',
    () {
      final layout = initialTableLayout(List.generate(500, (i) => 't$i'));
      layout.validate();
      expect(layout.height, lessThanOrEqualTo(10000));
      expect(layout.tables, hasLength(500));
      final scale = fitTableScale(layout, const Size(800, 400));
      expect(scale * layout.tables.first.height, greaterThanOrEqualTo(144));
      expect(layout.height * scale, greaterThan(400));
    },
  );
}
