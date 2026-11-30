part of 'sale_service.dart';

extension ServerBillCheckout on SaleService {
  bool canContinueServerOrder(Json bill) =>
      _serverOrderBlocker(bill) == null && _sameOpeningShift(bill);

  String serverOrderDetailsReason(Json bill) {
    final blocker = _serverOrderBlocker(bill);
    if (blocker != null) return blocker;
    if (!_sameOpeningShift(bill)) return 'server_bill_shift_unmatched';
    if (bill['status'] == 'bill_requested') return 'server_bill_printed_notice';
    if (!canAddServerItem(bill)) return 'SERVER_UPGRADE_REQUIRED';
    return 'server_bill_resume_reason';
  }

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
    // Older open bills have no opening shift recorded. In a shift-managed
    // profile they remain available through the explicit bill details flow.
    return shift == null && config['cashier_shift_enabled'] != true;
  }

  String? _serverOrderBlocker(Json bill) {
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
    if (heldBills.any((local) => local.id == bill['id']) ||
        register.pending.any(
          (row) =>
              row.$1.id == bill['id'] ||
              (row.$2.serverDraft != null &&
                  jsonObjectFromString(row.$2.serverDraft!)['id'] ==
                      bill['id']),
        )) {
      return 'BILL_CHANGED';
    }
    return null;
  }

  String? serverPaymentBlocker(Json bill, {bool requireOpeningShift = false}) {
    final reason = _serverOrderBlocker(bill);
    if (reason != null) return reason;
    if (requireOpeningShift && !_sameOpeningShift(bill)) {
      return 'SALE_CONTEXT_CHANGED';
    }
    if (!canProcessPayment) return 'PERMISSION_DENIED';
    if ((bill['total_minor'] as int) > 0 && quotePaymentTypes.isEmpty) {
      return 'PAYMENT_TYPE_REQUIRED';
    }
    return null;
  }

  bool canAddServerItem(Json bill) =>
      canContinueServerOrder(bill) &&
      bill['status'] != 'bill_requested' &&
      (context['capabilities'] as Map?)?['append_order_items'] == true;

  bool canVoidServerItems(Json bill) =>
      canAddServerItem(bill) &&
      (context['capabilities'] as Map?)?['edit_order_items'] == true;

  Future<Json> saveServerItems(
    Json bill,
    List<CartLine> lines,
    List<CartLine> voids,
    String actorId,
    String command,
  ) async {
    final actor = operator.value;
    if (actor == null || actor.id != actorId || !canAddServerItem(bill)) {
      throw const FormatException('SALE_CONTEXT_CHANGED');
    }
    final id = bill['id'] as String;
    if (lines.isEmpty && voids.isEmpty) {
      throw const FormatException('BILL_CHANGED');
    }
    if (voids.isNotEmpty && !canVoidServerItems(bill)) {
      throw const FormatException('BILL_CHANGED');
    }
    final date = DateTime.now().toUtc();
    final printContext = context;
    final expected = operatingContext;
    final items = [
      for (final line in lines)
        line.withQuantity(
          line.quantity,
          order: {
            'order_session': command,
            'ordered_at': date.toIso8601String(),
            'status': 'submitted',
          },
        ),
    ];
    final updated = await register.access.withSession(register.api, actorId, (
      token,
    ) async {
      if (operator.value?.id != actorId || !canAddServerItem(bill)) {
        throw const FormatException('SALE_CONTEXT_CHANGED');
      }
      try {
        return await register.api.request(
          voids.isEmpty
              ? ApiEndpoint.appendSaleItemsFor(id)
              : ApiEndpoint.editSaleItemsFor(id),
          method: 'POST',
          token: token,
          commandId: command,
          body: {
            'revision': bill['revision'],
            'expected_context': expected,
            'lines': [for (final item in items) item.request],
            if (voids.isNotEmpty)
              'voided_items': [
                for (final item in voids)
                  {
                    'line_key': item.order['line_key'],
                    'reason': item.order['void_reason'],
                  },
              ],
          },
        );
      } catch (error) {
        // A lost reply can follow a committed order. Only print if this exact addition exists.
        final latest = await register.api.request(
          ApiEndpoint.saleById(id),
          token: token,
        );
        if (latest['receipt']?['last_item_edit_id'] != command &&
            !jsonRows(latest['lines'])
                .any((row) => row['order_session'] == command)) {
          rethrow;
        }
        return latest;
      }
    }, profileId: bill['profile_id'] as String);
    if (updated['id'] != id ||
        (updated['receipt']?['last_item_edit_id'] != command &&
            !jsonRows(updated['lines'])
                .any((row) => row['order_session'] == command))) {
      throw const FormatException('BILL_CHANGED');
    }
    try {
      await database.transaction(
        () => KitchenOrderStore(database).enqueue(
          context: printContext,
          billId: id,
          table: bill['table_label'] as String?,
          tableNumber: bill['table_code'] as String?,
          saleNumber: bill['document_number'] as String?,
          submitter: actor.displayName,
          date: date,
          changes: [...items, ...voids],
        ),
      );
    } catch (error) {
      register.showError(error);
    }
    return updated;
  }

  Future<void> settleServerBill(
    Json bill, {
    required List<Json> payments,
    required int tip,
    required Json expectedContext,
    required String operatorId,
    bool requireOpeningShift = false,
    required bool printReceipt,
    Json? receiptTemplate,
  }) async {
    final reason = serverPaymentBlocker(
      bill,
      requireOpeningShift: requireOpeningShift,
    );
    if (reason != null) throw FormatException(reason);
    final id = bill['id'] as String;
    final printContext = context;
    final command = const Uuid().v4();
    final paid = await register.access.withSession(register.api, operatorId, (
      token,
    ) {
      final blocker = serverPaymentBlocker(
        bill,
        requireOpeningShift: requireOpeningShift,
      );
      if (blocker != null) throw FormatException(blocker);
      if (operator.value?.id != operatorId) {
        throw const FormatException('SALE_CONTEXT_CHANGED');
      }
      return register.api.request(
        ApiEndpoint.checkoutSaleFor(id),
        method: 'POST',
        token: token,
        commandId: command,
        body: {
          'revision': bill['revision'],
          'expected_total_minor': bill['total_minor'],
          'expected_context': expectedContext,
          'split_root_id': bill['split_root_id'],
          'payments': payments,
          'tip_minor': tip,
        },
      );
    }, profileId: bill['profile_id'] as String);
    if (paid['id'] != id || paid['status'] != 'paid') {
      throw const FormatException('BILL_CHANGED');
    }
    if (printReceipt) {
      try {
        final settings = jsonObject(printContext['profile']['config']);
        if (receiptTemplate != null) settings['pos_receipt'] = receiptTemplate;
        await printReceipts(
          [ReceiptData.serverPaid(paid, printContext)],
          settings,
          ReceiptPrintEvent.closeSale,
        );
      } catch (error) {
        register.showError(error);
      }
    }
  }
}
