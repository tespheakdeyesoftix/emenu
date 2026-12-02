part of 'sale_service.dart';

extension SaleReversalMethods on SaleService {
  bool canReverseSale(LocalSale sale) {
    final paid = paidSalePeriod(sale);
    return operator.value != null &&
        paid['reversed_by_sale_id'] == null &&
        allowsAction('allow_void_closed_bill') &&
        installation.value?.profileId == sale.profileId &&
        matchesCorrectionPeriod(
          config,
          operatingContext,
          paid,
        ) &&
        (context['capabilities'] as Map?)?['reversal_context_guard'] == true &&
        !busy.value &&
        !commandPending.value &&
        !storeAuthorityPending &&
        context['read_only'] != true &&
        sale.reversesSaleId == null &&
        sale.total >= 0 &&
        !pending.any((row) => row.$1.reversesSaleId == sale.id) &&
        (storeOperations
            ? (!paired.value || online.value)
            : (!paired.value && online.value && sale.settlement != null));
  }

  bool mayCorrectPaidBill(Json paid, String permission) =>
      operator.value != null &&
      installation.value?.profileId == paid['profile_id'] &&
      allowsAction(permission) &&
      context['read_only'] != true &&
      !storeAuthorityPending &&
      !busy.value &&
      !commandPending.value &&
      paid['status'] == 'paid' &&
      paid['reverses_sale_id'] == null &&
      paid['reversed_by_sale_id'] == null &&
      matchesCorrectionPeriod(config, operatingContext, paid);

  Json? paidBillForReopen(LocalSale? sale) {
    if (sale == null) return null;
    if (sale.settlement != null) return jsonObjectFromString(sale.settlement!);
    if (!storeOperations || sale.reversesSaleId != null) return null;
    final request = jsonObjectFromString(sale.request);
    if (request['register_command_id'] == null) return null;
    return {
      ...paidSalePeriod(sale),
      'id': sale.id,
      'profile_id': sale.profileId,
      'status': 'paid',
      'revision': 0,
      'checkout_command': request['register_command_id'],
    };
  }

  bool canReopenPaidBill(Json paid, LocalSale? local) =>
      context['capabilities']?['reopen_paid_sale'] == true &&
      mayCorrectPaidBill(paid, 'allow_edit_closed_bill') &&
      (storeOperations
          ? local != null && (!paired.value || online.value)
          : online.value && !paired.value) &&
      !pending.any(
        (row) =>
            row.$1.reversesSaleId != null && row.$1.reversesSaleId == local?.id,
      );

  Future<bool> reopenPaidBill(
    Json paid,
    LocalSale? local,
    String reason,
    Json expected,
  ) async {
    if (!canReopenPaidBill(paid, local)) return false;
    if (hasTableMove) {
      message.value = 'SUBMIT_TABLE_CHANGE_FIRST';
      return false;
    }
    final actor = operator.value!;
    final profile = installation.value!.profileId;
    final id = paid['id'] as String;
    final revision = paid['revision'] as int;
    bool current() =>
        operator.value?.id == actor.id &&
        installation.value?.profileId == profile;
    var saved = false;
    await register.run(() async {
      final input = {
        'revision': revision,
        'reason': reason,
        'expected_context': expected,
        'checkout_command': ?paid['checkout_command'],
      };
      if (storeOperations) {
        final result = await register.sendCommand(RegisterAction.reopenSale, {
          ...input,
          'sale_id': local!.id,
        });
        register.wakeSaleSync();
        await register.refreshAfterStoreOperation();
        if (current() &&
            paired.value &&
            !heldBills.any((bill) => bill.id == id)) {
          heldBills.add(HeldBill.fromJson(jsonObject(result['bill'])));
        }
      } else {
        final snapshot = register.snapshot.value!;
        // Check that we can reconstruct the original prices before cancelling payment.
        editableBillSnapshot(paid, snapshot, expected);
        final bill = await register.access.withSession(register.api, actor.id, (
          token,
        ) async {
          final latest = await register.api.request(
            ApiEndpoint.saleById(id),
            token: token,
          );
          if (latest['status'] == 'submitted' &&
              latest['revision'] == revision + 1 &&
              latest['receipt']?['reopened_paid_revision'] == revision &&
              matchesCorrectionPeriod(config, expected, latest)) {
            return latest;
          }
          return register.api.request(
            '${ApiEndpoint.saleById(id)}/reopen',
            method: 'POST',
            token: token,
            commandId: const Uuid().v4(),
            body: input,
          );
        });
        if (bill['status'] != 'submitted' ||
            bill['id'] != id ||
            bill['profile_id'] != profile) {
          throw const FormatException('BILL_CHANGED');
        }
        final payload = editableBillSnapshot(bill, snapshot, expected)
          ..['reopened_paid_revision'] = revision;
        await database.saveReopenedOrder(
          profileId: profile,
          payload: payload,
          original: local,
          actorId: actor.id,
          reason: bill['receipt']?['last_reopen_reason'] ?? reason,
          paidRevision: revision,
        );
      }
      if (current() && !paired.value) {
        heldBills.assignAll(
          await database.watchHeldBills(profileId: profile).first,
        );
      }
      saved = true;
    });
    if (saved && current()) await openPendingOrder(id);
    return saved;
  }

  Future<bool> reverseHostedPaidBill(
    Json paid,
    String reason,
    Json expected,
  ) async {
    if (!mayCorrectPaidBill(paid, 'allow_void_closed_bill') ||
        storeOperations ||
        !online.value ||
        paired.value) {
      return false;
    }
    var saved = false;
    await register.run(() async {
      await register.access.withSession(
        register.api,
        operator.value!.id,
        (token) => register.api.request(
          ApiEndpoint.reverseSaleFor(paid['id']),
          method: 'POST',
          token: token,
          commandId: const Uuid().v4(),
          body: {
            'reason': reason,
            'expected_context': expected,
            'revision': paid['revision'],
            'expected_total_minor': paid['total_minor'],
            'expected_tip_minor': paid['tip_minor'] ?? 0,
            'expected_currency_rounding_minor': paid['currency_rounding_minor'] ?? 0,
          },
        ),
      );
      saved = true;
    });
    return saved;
  }

  Future<void> reverseSale(
    LocalSale sale,
    String reason,
    Json expectedContext,
  ) async {
    if (!canReverseSale(sale)) {
      message.value = 'SALE_NOT_REVERSIBLE';
      return;
    }
    await register.run(() async {
      if (!storeOperations) {
        final api = register.api;
        final saved = jsonObject(jsonDecode(sale.settlement!));
        final original = await register.access.withSession(
          api,
          operator.value!.id,
          (token) => api.request(
            ApiEndpoint.saleById(saved['id'] as String),
            token: token,
          ),
        );
        if (original['status'] != 'paid' ||
            original['revision'] != saved['revision']) {
          throw const FormatException('BILL_CHANGED');
        }
        if (original['reversed_by_sale_id'] != null) {
          throw const PosApiError(
            409,
            'SALE_ALREADY_REVERSED',
            'This sale already has a reversal.',
          );
        }
      }
      await register.sendCommand(RegisterAction.reverseSale, {
        'sale_id': sale.id,
        'reason': reason,
        'expected_context': expectedContext,
      });
      if (storeOperations) {
        await register.refreshAfterStoreOperation();
        message.value = 'REVERSAL_SAVED';
      } else {
        message.value = 'REVERSAL_QUEUED';
      }
      register.wakeSaleSync();
    });
  }
}
