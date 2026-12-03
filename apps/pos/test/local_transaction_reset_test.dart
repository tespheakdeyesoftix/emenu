import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'register_authority_test.dart' as fixture;

void main() {
  timezones.initializeTimeZones();
  late RegisterDatabase db;
  late Directory directory;
  late File backup;
  late RegisterAuthority authority;
  late LocalResetPreview preview;
  late Json cloud;
  late Json assignment;
  late Json originalOrder;

  Future<void> reset({String owner = 'owner', bool Function()? stillOwner}) =>
      db.resetLocalTransactions(
        ownerId: owner,
        businessId: 'store',
        profileId: fixture.profileId,
        expected: preview,
        cloudSnapshot: cloud,
        assignment: assignment,
        backup: backup,
        stillOwner: stillOwner ?? () => true,
      );

  Future<Json> hold() => authority.execute(
    commandId: 'original_held_bill',
    operatorId: 'owner',
    action: RegisterAction.hold,
    body: originalOrder,
  );

  Future<void> append(String id, String kind, Json activity) async {
    await db.appendStoreEvent(
      store: (await db.storeOperatingState())!,
      commandId: 'command_$id',
      resourceId: id,
      operatorId: 'owner',
      operatorName: 'Owner',
      kind: kind,
      occurredAt: fixture.overnight,
      settings: {},
      payload: {},
      activity: activity,
      profileId: fixture.profileId,
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('pos-reset-test');
    db = RegisterDatabase(
      NativeDatabase(File('${directory.path}/register.sqlite')),
    );
    backup = File('${directory.path}/backups/test.sqlite');
    await fixture.prepare(db);
    authority = RegisterAuthority(db, now: () => fixture.overnight);
    originalOrder = fixture.order();
    await hold();
    await db.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
    await db
        .update(db.storeOperatingStates)
        .write(const StoreOperatingStatesCompanion(sequence: Value(35)));
    await db.queueSale(
      id: 'missing_sale',
      profileId: fixture.profileId,
      operatorId: 'owner',
      total: 2050,
      currency: 'USD',
      request: {
        'draft': {},
        'receipt': {'document_number': 'INV-0001'},
      },
    );
    await append('missing_sale', 'checkout', {
      'working_day': {'id': 'old-day'},
    });
    preview = await db.localResetPreview();
    assignment = {
      'owned_by_device': true,
      'epoch': 'epoch',
      'last_sequence': 35,
    };
    cloud = fixture.snapshot('morning');
    cloud['context'] = {
      ...jsonObject(cloud['context']),
      'operator': {'id': 'owner', 'role': 'owner'},
      'profile': {
        'id': fixture.profileId,
        'branch_id': 'branch',
        'config': fixture.config,
      },
      'store_authority_required': true,
      'cashier_shift': null,
      'working_day': null,
    };
  });

  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });

  test('archives the bill, removes stale activity and continues from the acknowledged sequence', () async {
    expect(
      (preview.sales, preview.held, preview.queued, preview.sequence),
      (1, 1, 1, 36),
    );
    await reset();
    final current = await db.localResetPreview();
    expect(
      (current.sales, current.held, current.queued, current.sequence),
      (0, 0, 0, 35),
    );
    expect((await db.storeOperatingState())!.activity, '{}');
    expect(
      (await db.readSnapshot(fixture.profileId))!['context']['working_day'],
      isNull,
    );
    expect((await db.operatorById('owner'))?.role, 'owner');
    await expectLater(
      hold(),
      throwsA(fixture.errorCode('local_transactions_reset')),
    );
    await append('new_day', 'open_day', {});
    expect((await db.select(db.storeOperatingEvents).getSingle()).sequence, 36);
    final archived = RegisterDatabase(NativeDatabase(backup));
    try {
      expect(await archived.localResetPreview(), preview);
      expect(
        (await archived.originalSale(fixture.profileId, 'missing_sale'))?.total,
        2050,
      );
      expect(
        (await archived.select(archived.heldBills).getSingle()).id,
        'original_held_bill',
      );
    } finally {
      await archived.close();
    }
  });

  Matcher fails(String message) => throwsA(
    isA<FormatException>().having((e) => e.message, 'reason', message),
  );

  test(
    'requires both a local owner and a freshly authenticated cloud owner',
    () async {
      await expectLater(reset(owner: 'cashier'), fails('OWNER_REQUIRED'));
      cloud['context']['operator']['role'] = 'manager';
      await expectLater(reset(), fails('OWNER_REQUIRED'));
      expect(await backup.exists(), isFalse);
      expect(await db.localResetPreview(), preview);
    },
  );

  test('rejects a different authority, an open cloud period, and a changed preview', () async {
    assignment['epoch'] = 'different-host';
    await expectLater(reset(), fails('local_reset_authority'));
    assignment['epoch'] = 'epoch';
    cloud['context']['working_day'] = {'id': 'open-day'};
    await expectLater(reset(), fails('local_reset_cloud_open'));
    cloud['context']['working_day'] = null;
    await append('another_bill', 'checkout', {});
    await expectLater(reset(), fails('local_reset_changed'));
    expect(await backup.exists(), isFalse);
  });

  test(
    'preserves sales on backup failure and rolls back if the owner leaves',
    () async {
      await backup.parent.create(recursive: true);
      await backup.writeAsString('existing');
      await expectLater(reset(), fails('local_reset_backup_failed'));
      expect(await backup.readAsString(), 'existing');
      expect(await db.localResetPreview(), preview);
      backup = File('${directory.path}/another.sqlite');
      var checks = 0;
      await expectLater(
        reset(stillOwner: () => ++checks < 3),
        fails('OWNER_REQUIRED'),
      );
      expect(await db.localResetPreview(), preview);
      expect(await hold(), isA<Json>());
    },
  );

  test('blocks a paired till and waits for outstanding print work', () async {
    await db
        .into(db.storeNetworkSettings)
        .insert(StoreNetworkSettingsCompanion.insert(mode: 'till'));
    await expectLater(reset(), fails('local_reset_changed'));
    await db.delete(db.storeNetworkSettings).go();
    await db
        .into(db.kitchenPrintJobs)
        .insert(
          KitchenPrintJobsCompanion.insert(
            scope: 'kitchen',
            printerId: 'food-printer',
            payload: '{}',
          ),
        );
    await expectLater(reset(), fails('local_reset_in_progress'));
    expect(await backup.exists(), isFalse);
    expect(await db.localResetPreview(), preview);
  });

  test('leaves transactions intact if a cached profile belongs to another business', () async {
    final other = fixture.snapshot('other-shift');
    other['context']['business']['id'] = 'another-store';
    await db.saveSnapshot('other-profile', other);
    await expectLater(reset(), fails('local_reset_changed'));
    expect(await db.localResetPreview(), preview);
    expect(
      (await db.readSnapshot('other-profile'))!['context']['business']['id'],
      'another-store',
    );
  });
}
