import 'dart:async';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/table_plan/table_plan_controller.dart';
import 'package:emenu_pos/features/table_plan/table_plan_service.dart';
import 'package:emenu_pos/features/table_plan/table_plan_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/table_plan_fixture.dart';

void main() {
  test(
    'appearance edits save explicitly, discard cleanly and respect access',
    () async {
      final api = MemoryTablePlanApi();
      api.tableRows.add(planTable('t2'));
      api.groupRows[0] = planGroup(
        'main',
        layout: planLayout().copyWith(
          tables: [
            planLayout().tables.first,
            planLayout().tables.first.copyWith(),
          ],
        ),
      );
      // Use a second active placement to check selected-table versus all scope.
      api.groupRows[0]['table_layout_config']['tables'][1]['table_id'] = 't2';
      final c = api.controller();
      await c.begin('main');
      c.selectedTable.value = 't1';
      c.setBackground(TablePlanBackground.wood);
      c.setTableColor('#d9b99b', all: false);
      expect(c.draft.value!.tables.first.backgroundColor, '#D9B99B');
      expect(c.draft.value!.tables.last.backgroundColor, isNull);
      expect(api.writes, isEmpty);
      expect(await c.save(), isTrue);
      expect(c.selected.value!.layout!.background, TablePlanBackground.wood);
      c.setTableColor('#374151', all: true);
      expect(
        c.draft.value!.tables.every((t) => t.backgroundColor == '#374151'),
        isTrue,
      );
      c.discard();
      expect(c.draft.value!.tables.last.backgroundColor, isNull);
      c.readOnly.value = true;
      c.setBackground(TablePlanBackground.garden);
      c.setTableColor(null, all: true);
      expect(c.draft.value!.background, TablePlanBackground.wood);
      expect(c.draft.value!.tables.first.backgroundColor, '#D9B99B');
      c.readOnly.value = false;
      c.setTableColor(null, all: true);
      c.setBackground(TablePlanBackground.plain);
      expect(await c.save(), isTrue);
      final saved = api.writes.last.body['table_layout_config'];
      expect(saved['canvas'].containsKey('background'), isFalse);
      expect(saved['tables'][0].containsKey('background_color'), isFalse);
    },
  );
  test(
    'bulk resize stays in bounds, preserves other groups and saves explicitly',
    () async {
      final api = MemoryTablePlanApi();
      final original = planLayout();
      api.groupRows[0] = planGroup(
        'main',
        layout: original.copyWith(
          tables: [
            original.tables.first,
            const TablePlacement(
              tableId: 't2',
              x: 1150,
              y: 750,
              width: 50,
              height: 50,
              shape: TablePlanShape.circle,
            ),
          ],
        ),
      );
      api.groupRows[1] = planGroup('empty', layout: original);
      api.tableRows.add(planTable('t2'));
      final other = api.groupRows[1];
      final c = api.controller();
      await c.begin('main');
      final baseline = c.draft.value!.toJson();
      for (final size in [double.nan, double.infinity, 0.0, 47.0, 1201.0]) {
        expect(c.resizeAll(size, 60), isFalse);
        expect(c.draft.value!.toJson(), baseline);
      }
      c.online.value = false;
      expect(c.resizeAll(80, 60), isFalse);
      c.online.value = true;
      expect(c.resizeAll(80, 60), isTrue);
      expect(c.dirty, isTrue);
      expect(api.writes, isEmpty);
      for (final table in c.draft.value!.tables) {
        expect((table.width, table.height), (80, 60));
      }
      final edge = c.draft.value!.tables.last;
      expect((edge.x, edge.y, edge.shape), (1120, 740, TablePlanShape.oval));
      c.draft.value!.validate();
      c.discard();
      expect(c.draft.value!.toJson(), baseline);
      expect(c.resizeAll(48, 48), isTrue);
      expect(c.draft.value!.tables.last.shape, TablePlanShape.circle);
      expect(await c.save(), isTrue);
      expect(c.selected.value!.layout!.tables.first.width, 48);
      expect(api.groupRows[1], other);
    },
  );

  test(
    'losing connectivity during pre-save refresh prevents the PUT',
    () async {
      final api = MemoryTablePlanApi();
      late TablePlanController c;
      var tableReads = 0;
      c =
          TablePlanController(
              TablePlanService((
                path, {
                method = 'GET',
                body,
                commandId,
                query,
              }) async {
                final result = await api.request(
                  path,
                  method: method,
                  body: body,
                  commandId: commandId,
                  query: query,
                );
                if (path == '/tables' && ++tableReads == 2) {
                  c.online.value = false;
                }
                return result;
              }),
            )
            ..online.value = true
            ..supported.value = true;
      await c.begin('main');
      c.move('t1', const Offset(10, 0), 1);
      expect(await c.save(), isFalse);
      expect(api.writes, isEmpty);
      expect(c.dirty, isTrue);
      expect(c.pending.value, isNull);
    },
  );
  test(
    'opening a null layout and empty group never writes; Save is explicit',
    () async {
      final api = MemoryTablePlanApi(saved: false);
      final c = api.controller();
      expect(await c.begin('main'), isTrue);
      expect(c.dirty, isFalse);
      expect(api.writes, isEmpty);
      expect(c.draft.value!.tables.single.tableId, 't1');
      expect(await c.save(), isTrue);
      expect(c.selected.value!.revision, 1);
      expect(await c.selectGroup('empty'), isTrue);
      expect(c.activeTables, isEmpty);
      expect(api.writes, hasLength(1));
    },
  );
  test(
    'timeout preserves draft and retries the identical body and key',
    () async {
      final api = MemoryTablePlanApi();
      final c = api.controller();
      await c.begin('main');
      c.move('t1', const Offset(20, 10), 1);
      api.saveError = const PosApiError(0, 'TIMEOUT', 'Lost response');
      expect(await c.save(), isFalse);
      final draft = c.draft.value!.toJson();
      expect(c.dirty, isTrue);
      expect(c.canEdit, isFalse);
      c.move('t1', const Offset(20, 10), 1);
      expect(c.draft.value!.toJson(), draft);
      api.saveError = null;
      expect(await c.save(), isTrue);
      expect(api.writes[1].key, api.writes[0].key);
      expect(api.writes[1].body, api.writes[0].body);
      expect(c.dirty, isFalse);
      c.move('t1', const Offset(10, 0), 1);
      await c.save();
      expect(api.writes.last.key, isNot(api.writes.first.key));
    },
  );
  for (final code in ['TABLE_LAYOUT_CONFLICT', 'STATE_CONFLICT']) {
    test(
      '$code keeps the draft and requires an explicit revision decision',
      () async {
        final api = MemoryTablePlanApi();
        final c = api.controller();
        await c.begin('main');
        c.move('t1', const Offset(30, 0), 1);
        api.groupRows[0] = planGroup('main', layout: planLayout(), revision: 4);
        api.saveError = PosApiError(409, code, 'Conflict');
        expect(await c.save(), isFalse);
        expect(c.draft.value!.tables.single.x, 70);
        expect(c.selected.value!.revision, 0);
        expect(c.conflict.value!.revision, 4);
        expect(await c.save(), isFalse);
        expect(api.writes, hasLength(1));
        await c.resolveConflict(keepDraft: true);
        expect(c.selected.value!.revision, 4);
        expect(c.draft.value!.tables.single.x, 70);
        expect(api.writes, hasLength(1));
        api.saveError = null;
        await c.save();
        expect(api.writes.last.body['revision'], 4);
      },
    );
  }
  test(
    'refresh membership explains changes and keeps new tables reachable',
    () async {
      final api = MemoryTablePlanApi();
      final c = api.controller();
      await c.begin('main');
      c.move('t1', const Offset(10, 0), 1);
      api.tableRows = [planTable('t2')];
      expect(await c.save(), isFalse);
      expect(api.writes, isEmpty);
      expect(c.notice.value, 'table_plan_tables_changed');
      expect(c.draft.value!.tables, isEmpty);
      expect(c.unplaced.single['id'], 't2');
      expect(await c.save(), isFalse);
      c.place('t2');
      expect(await c.save(), isTrue);
      expect(
        api.writes.single.body['table_layout_config']['tables'][0]['table_id'],
        't2',
      );
    },
  );
  test('reset requires explicit save and uses the last revision', () async {
    final api = MemoryTablePlanApi();
    final c = api.controller();
    await c.begin('main');
    c.reset();
    expect(api.writes, isEmpty);
    expect(c.dirty, isTrue);
    await c.save();
    expect(api.writes.single.body, {
      'revision': 0,
      'table_layout_config': null,
    });
    expect(c.groups.first.layout, isNull);
  });
  test(
    'offline blocks edits/save; reconnect never automatically submits',
    () async {
      final api = MemoryTablePlanApi();
      final c = api.controller();
      await c.begin('main');
      c.move('t1', const Offset(10, 0), 1);
      final draft = c.draft.value;
      c.online.value = false;
      c.move('t1', const Offset(50, 0), 1);
      expect(c.draft.value, same(draft));
      expect(await c.save(), isFalse);
      expect(api.writes, isEmpty);
      c.online.value = true;
      await c.refreshDisplay();
      expect(api.writes, isEmpty);
      expect(c.draft.value, same(draft));
    },
  );
  for (final status in [400, 401, 402, 403, 404]) {
    test('HTTP $status preserves draft and saved revision', () async {
      final api = MemoryTablePlanApi();
      final c = api.controller();
      await c.begin('main');
      c.move('t1', const Offset(10, 0), 1);
      final draft = c.draft.value;
      api.saveError = PosApiError(status, 'FAIL', 'Failure');
      expect(await c.save(), isFalse);
      expect(c.draft.value, same(draft));
      expect(c.selected.value!.revision, 0);
      expect(c.dirty, isTrue);
      expect(c.pending.value, isNull);
    });
  }
  test(
    'duplicate saves are blocked and late responses cannot cross profiles',
    () async {
      final api = MemoryTablePlanApi();
      final c = api.controller();
      await c.begin('main');
      c.move('t1', const Offset(10, 0), 1);
      api.saving = Completer<void>();
      final saving = c.save();
      await Future<void>.delayed(Duration.zero);
      expect(await c.save(), isFalse);
      expect(api.writes, hasLength(1));
      c.clearScope();
      api.saving!.complete();
      await saving;
      expect(c.groups, isEmpty);
      expect(c.draft.value, isNull);
    },
  );
  test('failed entry cannot expose a previously edited group', () async {
    final api = MemoryTablePlanApi();
    final c = api.controller();
    await c.begin('main');
    c.finish();
    api.readError = const PosApiError(0, 'OFFLINE', 'Offline');
    expect(await c.begin('main'), isFalse);
    expect(c.canEdit, isFalse);
    expect(c.selected.value, isNull);
  });
}
