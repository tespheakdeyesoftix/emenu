part of 'register_database.dart';

typedef LocalResetPreview = ({
  int sales,
  int held,
  int drafts,
  int queued,
  int commands,
  int sequence,
});

extension LocalTransactionReset on RegisterDatabase {
  Future<LocalResetPreview> localResetPreview() async {
    final row = await customSelect('''
      SELECT (SELECT count(*) FROM local_sales) AS sales,
        (SELECT count(*) FROM held_bills) AS held,
        (SELECT count(*) FROM register_cart_drafts) + (SELECT count(*) FROM parked_table_drafts) AS drafts,
        (SELECT count(*) FROM sale_outbox WHERE status!='synced' AND sale_id NOT IN
          (SELECT resource_id FROM store_operating_events WHERE status!='synced' AND kind IN ('checkout','reversal')))
          + (SELECT count(*) FROM submitted_order_jobs) +
          (SELECT count(*) FROM store_operating_events WHERE status!='synced') AS queued,
        (SELECT count(*) FROM register_commands) AS commands,
        coalesce((SELECT sequence FROM store_operating_states WHERE id=1),0) AS seq
    ''').getSingle();
    return (
      sales: row.read<int>('sales'),
      held: row.read<int>('held'),
      drafts: row.read<int>('drafts'),
      queued: row.read<int>('queued'),
      commands: row.read<int>('commands'),
      sequence: row.read<int>('seq'),
    );
  }

  /// The caller pauses uploads and serializes commands from this register and its tills.
  Future<void> resetLocalTransactions({
    required String ownerId,
    required String businessId,
    required String profileId,
    required LocalResetPreview expected,
    required Json cloudSnapshot,
    required Json? assignment,
    required File backup,
    required bool Function() stillOwner,
  }) async {
    Future<void> check() async {
      final actor = await operatorById(ownerId);
      final setup = await installation();
      final context = jsonObject(cloudSnapshot['context']);
      if (!stillOwner() ||
          actor?.role != 'owner' ||
          actor!.accessRevoked ||
          context['operator']?['id'] != ownerId ||
          context['operator']?['role'] != 'owner') {
        throw const FormatException('OWNER_REQUIRED');
      }
      if (setup?.businessId != businessId ||
          setup?.profileId != profileId ||
          context['business']?['id'] != businessId ||
          context['profile']?['id'] != profileId ||
          context['profile']?['branch_id'] != setup?.branchId ||
          (await networkSettings())?.mode == 'till' ||
          await localResetPreview() != expected) {
        throw const FormatException('local_reset_changed');
      }
      final store = await storeOperatingState();
      if (context['store_authority_required'] != (assignment != null) ||
          (assignment != null &&
              (store == null ||
                  store.phase != 'active' ||
                  assignment['owned_by_device'] != true ||
                  assignment['epoch'] != store.epoch ||
                  assignment['last_sequence'] is! int ||
                  (assignment['last_sequence'] as int) < 0 ||
                  (assignment['last_sequence'] as int) > store.sequence))) {
        throw const FormatException('local_reset_authority');
      }
      if (store != null &&
          (!context.containsKey('working_day') ||
              !context.containsKey('cashier_shift') ||
              context['working_day'] != null ||
              context['cashier_shift'] != null)) {
        throw const FormatException('local_reset_cloud_open');
      }
      if (await (select(kitchenPrintJobs)
                    ..where((j) => j.status.isIn(['pending', 'sending']))
                    ..limit(1))
                  .getSingleOrNull() !=
              null ||
          await (select(tillCommands)..limit(1)).getSingleOrNull() != null) {
        throw const FormatException('local_reset_in_progress');
      }
    }

    await check();
    try {
      await backup.parent.create(recursive: true);
      if (await backup.exists()) {
        throw const FormatException('local_reset_backup_failed');
      }
      await customStatement('VACUUM INTO ?', [backup.path]);
      if (!await backup.exists() || await backup.length() == 0) {
        throw const FormatException('local_reset_backup_failed');
      }
    } on Exception {
      throw const FormatException('local_reset_backup_failed');
    }
    await transaction(() async {
      await check();
      await delete(saleOutbox).go();
      await delete(localSales).go();
      await delete(submittedOrderJobs).go();
      await delete(heldBills).go();
      await delete(discardedBills).go();
      await delete(registerCartDrafts).go();
      await delete(parkedTableDrafts).go();
      await delete(receiptPrints).go();
      await delete(kitchenPrintJobs).go();
      await delete(storeOperatingEvents).go();
      await customStatement('DELETE FROM telegram_notification_outbox');
      await customStatement('DELETE FROM paid_correction_archive');
      await customStatement('DELETE FROM order_sync_reconciliations');
      await customStatement('DELETE FROM cart_item_deletions');
      await customStatement(
        "DELETE FROM online_order_reviews WHERE state='staged'",
      );
      // Keep command IDs so a till retry cannot recreate a cleared bill.
      await update(registerCommands).write(
        const RegisterCommandsCompanion(
          result: Value('{"local_transactions_reset":true}'),
        ),
      );
      if (assignment != null) {
        await update(storeOperatingStates).write(
          StoreOperatingStatesCompanion(
            sequence: Value(assignment['last_sequence'] as int),
            activity: const Value('{}'),
          ),
        );
      } else {
        await delete(storeOperatingStates).go();
      }
      for (final cached in await select(profileSnapshots).get()) {
        if (cached.profileId == profileId) continue;
        final data = jsonObjectFromString(cached.payload);
        final ctx = jsonObject(data['context']);
        if (ctx['business']?['id'] != businessId) {
          throw const FormatException('local_reset_changed');
        }
        await saveSnapshot(cached.profileId, {
          ...data,
          'context': {...ctx, 'working_day': null, 'cashier_shift': null},
          'tables': [
            for (final t in jsonRows(data['tables']))
              {
                ...t,
                if (t['status'] == 'occupied') 'status': 'available',
                'open_sale_id': null,
                'pending_sales': [],
                'submitted_sales': [],
              },
          ],
        });
      }
      await saveSnapshot(profileId, cloudSnapshot);
      if (!stillOwner()) throw const FormatException('OWNER_REQUIRED');
    });
  }
}
