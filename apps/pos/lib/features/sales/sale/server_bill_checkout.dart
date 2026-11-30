part of 'sale_service.dart';

extension HostedBillResume on SaleService {
  bool _sameOpeningShift(Json bill) {
    final shift = operatingContext['shift_id'];
    if (bill['opening_shift_id'] != null) {
      return bill['opening_shift_id'] == shift;
    }
    final receipt = bill['receipt'];
    if (receipt is Map && receipt.containsKey('opening_shift_id')) {
      return receipt['opening_shift_id'] == shift;
    }
    if (bill['shift_id'] != null) return bill['shift_id'] == shift;
    // A shift-managed register needs evidence of the opening shift.
    return shift == null && config['cashier_shift_enabled'] != true;
  }

  String? hostedBillBlocker(Json bill) {
    final setup = installation.value;
    if (setup == null ||
        bill['profile_id'] != setup.profileId ||
        bill['business_id'] != setup.businessId) {
      return 'WRONG_PROFILE';
    }
    if (!const {
      'open',
      'submitted',
      'bill_requested',
    }.contains(bill['status'])) {
      return 'BILL_CLOSED';
    }
    if (bill['revision'] is! int || bill['total_minor'] is! int) {
      return 'sales_details_unavailable';
    }
    if (context['read_only'] == true) return 'SUBSCRIPTION_EXPIRED';
    if (commandPending.value) return 'STORE_COMMAND_PENDING';
    if (storeAuthorityPending) return 'STORE_AUTHORITY_PENDING';
    if (storeOperations || context['store_authority_required'] == true) {
      return 'STORE_REGISTER_REQUIRED';
    }
    if (!online.value) return 'server_bill_online_required';
    if (register.needsOperatingSetup) {
      return config['working_day_enabled'] == true &&
              context['working_day'] == null
          ? 'WORKING_DAY_REQUIRED'
          : 'CASHIER_SHIFT_REQUIRED';
    }
    if (operatingContext['working_day_id'] != bill['working_day_id']) {
      return 'BILL_WORKING_DAY_CHANGED';
    }
    if (!_sameOpeningShift(bill)) return 'server_bill_shift_unmatched';
    if (register.pending.any(
      (row) =>
          row.$1.id == bill['id'] ||
          (row.$2.serverDraft != null &&
              jsonObjectFromString(row.$2.serverDraft!)['id'] == bill['id']),
    )) {
      return 'BILL_CHANGED';
    }
    return null;
  }

  Future<bool> resumeHostedBill(Json bill, String id, String actorId) async {
    if (bill['id'] != id || operator.value?.id != actorId) {
      throw const FormatException('SALE_CONTEXT_CHANGED');
    }
    final reason = hostedBillBlocker(bill);
    if (reason != null) throw FormatException(reason);
    final profileId = bill['profile_id'] as String;
    final payload = editableBillSnapshot(bill, register.snapshot.value!, operatingContext);
    await database.transaction(() async {
      final existing = await database.heldBill(profileId, id);
      if (existing == null) {
        if (await database.hasFinishedBill(profileId, id)) {
          throw const FormatException('BILL_CHANGED');
        }
        if (operator.value?.id != actorId || hostedBillBlocker(bill) != null) {
          throw const FormatException('SALE_CONTEXT_CHANGED');
        }
        await database.holdBill(
          id: id,
          profileId: profileId,
          tableId: bill['table_id'] as String?,
          workingDayId: bill['working_day_id'] as String?,
          payload: payload,
          allowOccupiedTable: true,
        );
      }
    });
    final local = await database.watchHeldBills(profileId: profileId).first;
    if (operator.value?.id != actorId ||
        installation.value?.profileId != profileId ||
        hostedBillBlocker(bill) != null) {
      throw const FormatException('SALE_CONTEXT_CHANGED');
    }
    heldBills.assignAll(local);
    return openPendingOrder(id);
  }
}
