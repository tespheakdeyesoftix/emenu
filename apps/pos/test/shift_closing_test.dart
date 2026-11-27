import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_shift_reports.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as fixture;

void main() {
  setUpAll(tz.initializeTimeZones);
  for (final enabled in [false, true]) {
    test(
      'cashier preview enabled=$enabled and closing note survives offline storage',
      () async {
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await fixture.prepare(db);
        final data = fixture.snapshot('shift');
        data['context']['profile']['config'] = {
          ...fixture.config,
          'show_cash_float_closing_amount': enabled,
        };
        await db.saveSnapshot(fixture.profileId, data);
        await db.startStoreAuthority('closing_note_epoch', 'Asia/Phnom_Penh');
        final authority = RegisterAuthority(db, now: () => fixture.overnight);
        Future<Json> send(String id, RegisterAction action, Json input) =>
            authority.execute(
              commandId: id,
              operatorId: 'owner',
              action: action,
              body: input,
            );
        await send('day', RegisterAction.openDay, {});
        await send('shift', RegisterAction.openShift, {
          'day_id': 'day',
          'note': 'Opening float checked',
          'opening_cash': [
            {
              'payment_type_id': 'cash',
              'currency': 'USD',
              'amount_minor': 1000,
            },
          ],
        });
        final reports = RegisterShiftReports(db);
        Json? visible;
        final preview = await reports.read(fixture.profileId, 'staff', {
          'kind': 'preview',
          'id': 'shift',
        });
        final cash = jsonRows(preview['counts'])
            .firstWhere((row) => row['currency'] == 'USD');
        if (enabled) {
          expect(cash['opening_minor'], 1000);
          expect(cash['expected_minor'], 1000);
        } else {
          expect(cash.containsKey('expected_minor'), isFalse);
        }
        visible = preview;
        final input = {
          'shift_id': 'shift',
          'activity_revision': visible['activity_revision'],
          'counts': [
            for (final row in jsonRows(visible['counts']))
              {
                'payment_type_id': row['payment_type_id'],
                'currency': row['currency'],
                'declared_minor': row['currency'] == 'USD' ? 950 : 0,
              },
          ],
        };
        await expectLater(
          send('missing_note', RegisterAction.closeShift, input),
          throwsFormatException,
        );
        Json withNote(String note) => {
          ...input,
          'counts': [
            for (final row in jsonRows(input['counts']))
              {...row, 'note': row['currency'] == 'USD' ? note : ''},
          ],
        };
        await expectLater(
          send('invalid_note', RegisterAction.closeShift, withNote('x' * 501)),
          throwsFormatException,
        );
        final closed = await send(
          'close',
          RegisterAction.closeShift,
          withNote('  Short by 0.50  '),
        );
        String? savedNote(Object? counts) =>
            jsonRows(counts)
                    .firstWhere((row) => row['currency'] == 'USD')['note']
                as String?;
        expect(closed['note'], 'Opening float checked');
        expect(savedNote(closed['closing_counts']), 'Short by 0.50');
        final saved = jsonDecode((await db.savedCommand('close'))!.result);
        expect(savedNote(saved['closing_counts']), 'Short by 0.50');
        final event = await db
            .customSelect(
              'SELECT envelope FROM store_operating_events WHERE command_id=?',
              variables: [Variable('close')],
            )
            .getSingle();
        expect(
          savedNote(
            jsonDecode(event.read<String>('envelope'))['payload']['counts'],
          ),
          'Short by 0.50',
        );
        final summary = await reports.read(fixture.profileId, 'staff', {
          'kind': 'summary',
          'id': 'shift',
        });
        expect(savedNote(summary['closing_counts']), 'Short by 0.50');
        expect(
          jsonRows(summary['closing_counts'])
              .firstWhere((row) => row['currency'] == 'USD')['variance_minor'],
          -50,
        );
      },
    );
  }
}
