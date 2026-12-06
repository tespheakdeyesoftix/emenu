part of 'sale_service.dart';

extension HeldBillMethods on SaleService {
  String? get activeBillId => _activeBill.value?.id;

  Iterable<CartLine> get visibleDeletedItems {
    if (screenSettings.value.showSubmittedDeletions) return voidedLines;
    final bill = activeHeldBill;
    if (bill == null || voidedLines.isEmpty) return voidedLines;
    final saved = jsonObjectFromString(bill.payload);
    final submittedKeys = {
      for (final row in jsonRows(saved['voided_lines']))
        if (row['kitchen_pending'] != true && row['line_key'] is String)
          row['line_key'],
    };
    return voidedLines.where((line) => !submittedKeys.contains(line.order['line_key']));
  }

  String? get activeDocumentNumber {
    final bill = activeHeldBill;
    return bill == null ? null : jsonObjectFromString(bill.payload)['document_number'] as String?;
  }

  bool get supportsBillSplit =>
      (context['capabilities'] as Map?)?['split_bill'] == true &&
      (!paired.value || context['store_split_bill'] == true);

  bool get supportsRepeatBillSplit =>
      (context['capabilities'] as Map?)?['repeat_bill_split'] == true &&
      (!paired.value || context['store_repeat_bill_split'] == true);

  bool get supportsTableBillSplit =>
      (context['capabilities'] as Map?)?['table_bill_split'] == true &&
      (!paired.value || context['store_table_bill_split'] == true);

  bool get canOpenBillSplit =>
      !busy.value && !commandPending.value && activeBillId != null &&
      !storeAuthorityPending && (!paired.value || online.value);

  List<HeldBill> splitGroup(String rootId) => heldBills.where((bill) =>
    jsonObjectFromString(bill.payload)['split_root_id'] == rootId,
  ).toList()
    ..sort((a, b) => a.id == rootId ? -1 : b.id == rootId ? 1 :
        (jsonObjectFromString(a.payload)['split_index'] as int? ?? 0)
            .compareTo(jsonObjectFromString(b.payload)['split_index'] as int? ?? 0));

  Future<bool> applyBillSplit(
    HeldBill source, {
    List<List<int>>? quantities,
    List<HeldBill> tableBills = const [],
    bool requestBill = false,
  }) async {
    if (!canOpenBillSplit || !supportsBillSplit || activeHeldBill != source) return false;
    if (requestBill && (!canRequestSplitBills || quantities == null)) return false;
    if (hasUnsavedBillChanges || !CartLine.billItemsSubmitted(jsonObjectFromString(source.payload))) {
      message.value = 'SPLIT_SUBMIT_REQUIRED';
      return false;
    }
    var completed = false;
    Json? printResult;
    final printContext = jsonObject(jsonDecode(jsonEncode(context)));
    if (requestBill && (!await _chooseRequestTemplate(printContext) ||
        !canRequestSplitBills || activeHeldBill != source || hasUnsavedBillChanges)) return false;
    await register.run(() async {
      final actor = operator.value!;
      await flushCart();
      final result = await register.sendCommand(RegisterAction.hold, {
        'bill_id': source.id,
        'bill_revision': source.revision,
        'expected_context': operatingContext,
        if (requestBill) 'request_bill': true,
        if (requestBill) 'requested_template_name': ?printContext['profile']['config']['pos_receipt']?['template_name'],
        if (quantities == null)
          'restore_split': true
        else if (tableBills.isEmpty)
          'split_parts': quantities
        else
          'table_split': {
            'bills': [
              for (final bill in tableBills) {'id': bill.id, 'revision': bill.revision},
            ],
            'parts': quantities,
          },
        if (register.directOnlineSales && tableBills.isNotEmpty)
          'split_sources': [for (final bill in tableBills) {
            ...jsonObjectFromString(bill.payload), 'id': bill.id,
          }],
      });
      if (requestBill) printResult = result;
      register.wakeSaleSync();
      await loadCart(actor);
      completed = activeBillId == result['bill_id'];
      if (paired.value) {
        await register.refreshAfterStoreOperation();
      } else if (!register.directOnlineSales) {
        heldBills.assignAll(await database.watchHeldBills(profileId: source.profileId).first);
      }
      message.value = completed
          ? (requestBill ? 'BILL_REQUESTED' : quantities == null ? 'BILLS_MERGED' : tableBills.isEmpty ? 'BILL_SPLIT' : 'TABLE_BILLS_UPDATED')
          : 'BILL_CHANGED';
    });
    if (printResult != null) await _printRequested(printResult, printContext);
    return completed;
  }

  HeldBill? get activeHeldBill {
    final active = _activeBill.value;
    if (active == null) return null;
    return heldBills
        .where((bill) => bill.id == active.id && bill.revision == active.revision)
        .firstOrNull;
  }

  bool get canVoidBills =>
      !busy.value &&
      !commandPending.value &&
      operator.value != null &&
      allowsAction('allow_void_bill') &&
      !storeAuthorityPending &&
      (!paired.value || (online.value && context['store_void_bill'] == true));

  bool get hasUnsavedBillChanges {
    if (hasTableMove) return true;
    final active = _activeBill.value;
    if (active == null) return cart.isNotEmpty;
    final bill = heldBills.where((bill) => bill.id == active.id).firstOrNull;
    if (bill == null || bill.revision != active.revision) return true;

    final saved = jsonObjectFromString(bill.payload);
    final savedConfig = jsonObject(
      jsonObject(jsonObject(saved['quote_context'])['profile'])['config'],
    );
    final savedTaxRule = defaultTaxRule(billRequested
        ? savedConfig
        : withCurrentTaxSettings(savedConfig, config));
    String requests(Iterable<CartLine> lines) =>
        jsonEncode(lines.map((line) => line.request).toList());
    return tableId.value != bill.tableId ||
        effectiveCustomerId != (saved['customer_id'] ?? defaultCustomerId) ||
        saleType != (saved['sale_type'] ?? saleTypes.defaultType) ||
        (saleType == 'delivery' && deliveryCompany != (saved['delivery_company'] ?? saleTypes.defaultCompany)) ||
        _selectedPriceListRule.value != saved['price_list_rule_id'] ||
        guestCover.value != saved['guest_cover'] ||
        saleNote.value != saved['note'] ||
        selectedTaxRuleId != savedTaxRule?['id'] ||
        billDiscount != readBillDiscount(saved['bill_discount']) ||
        selectedPostingDate.value != saved['posting_date'] ||
        requests(cart) != requests(CartLine.billLines(saved)) ||
        requests(voidedLines) !=
            requests(
              jsonRows(saved['voided_lines']).map(CartLine.fromHeldSnapshot),
            );
  }

  DateTime? get activeBillSavedAt {
    final active = _activeBill.value;
    if (active == null) return null;
    return heldBills.where((bill) => bill.id == active.id).firstOrNull?.updatedAt;
  }

  String get activeSaleStatus {
    final active = _activeBill.value;
    if (active == null) return 'new';
    final bill = heldBills
        .where(
          (entry) => entry.id == active.id && entry.revision >= active.revision,
        )
        .firstOrNull;
    if (bill != null) {
      final saved = jsonObject(jsonDecode(bill.payload));
      return saved['table_status'] as String? ??
          (saved['status'] == 'bill_requested' ? 'bill_requested' : saved['status'] == 'submitted' ? 'occupied' : 'hold');
    }
    return cart.any((line) => line.submitted) || voidedLines.isNotEmpty
        ? 'occupied'
        : 'hold';
  }

  bool isHeldTable(String id) => heldBills.any(
    (bill) => bill.tableId == id && bill.id != _activeBill.value?.id,
  );

  Future<bool> printBill() async {
    if (hasTableMove) {
      message.value = 'SUBMIT_TABLE_CHANGE_FIRST';
      return false;
    }
    if (!canSubmit) return false;
    if ((context['capabilities'] as Map?)?['bill_request_lock'] != true) {
      message.value = 'SERVER_UPGRADE_REQUIRED';
      return false;
    }
    return _saveOpenOrder('bill_requested', returnToTables: tableMode == 'required', submit: true);
  }

  bool get canRequestSplitBills =>
      canOpenBillSplit &&
      (context['capabilities'] as Map?)?['bill_request_lock'] == true &&
      (!paired.value || context['store_split_bill_request'] == true);

  Future<void> reprintRequestedBill() async {
    var bill = activeHeldBill;
    final activityOperatorId = operator.value?.id;
    if (bill == null ||
        activityOperatorId == null ||
        !billRequested ||
        busy.value ||
        commandPending.value) {
      return;
    }
    try {
      if (register.directOnlineSales) {
        final profile = bill.profileId;
        final actor = operator.value!.id;
        final id = bill.id;
        bill = (await register.readPendingBills(profile, actor, {id})).firstOrNull;
        if (bill == null || bill.id != activeBillId || actor != operator.value?.id) {
          throw const FormatException('BILL_CHANGED');
        }
      }
      await ReceiptPrinting.instance.reprint(
        ReceiptData.requested(bill, context, operatorName: operator.value?.displayName), _printerConfig(config), ReceiptPrintEvent.requestBill,
      );
      await register.recordRecentActivity(
        RecentActivityType.requestBill,
        operatorId: activityOperatorId,
        saleId: bill.id,
        saleNumber:
            jsonObjectFromString(bill.payload)['document_number'] as String?,
        tableId: bill.tableId,
      );
    } catch (error) { register.showError(error); }
  }

  String? get _cancelPrintBillBlocker {
    if (commandPending.value) return 'STORE_COMMAND_PENDING';
    if (!billRequested) return 'BILL_CHANGED';
    if (!allowsAction('allow_cancel_print_bill')) {
      return 'CANCEL_PRINT_BILL_PERMISSION_REQUIRED';
    }
    if (storeAuthorityPending) return 'STORE_AUTHORITY_PENDING';
    if (paired.value && !online.value) return 'STORE_UNREACHABLE';
    return null;
  }

  bool checkCancelPrintBill() {
    if (busy.value) return false;
    final blocker = _cancelPrintBillBlocker;
    if (blocker == null) return true;
    message.value = blocker;
    return false;
  }

  Future<bool> cancelPrintBill(String reason) async {
    final bill = _activeBill.value;
    final text = reason.trim();
    if (!checkCancelPrintBill() ||
        bill == null ||
        text.isEmpty ||
        text.length > 500) {
      return false;
    }
    var cancelled = false;
    await register.run(() async {
      await flushCart();
      final command = {
        'bill_id': bill.id,
        'bill_revision': bill.revision,
        'cancel_print_bill': true,
        'reason': text,
      };
      await register.sendCommand(RegisterAction.hold, command);
      applyReopenedBill(RegisterAction.hold.reopenedBill(command)!, reason: text);
      cancelled = true;
      message.value = 'PRINT_BILL_CANCELLED';
      register.wakeSaleSync();
    });
    return cancelled;
  }

  void applyReopenedBill(
    ({String id, int revision}) bill, {
    String? reason,
  }) {
    final previousRevision = bill.revision - 1;
    final index = heldBills.indexWhere(
      (held) => held.id == bill.id && held.revision == previousRevision,
    );
    if (index >= 0) {
      final previous = heldBills[index];
      heldBills[index] = previous.copyWith(
        revision: bill.revision,
        updatedAt: DateTime.now().toUtc(),
        payload: jsonEncode({
          ...jsonObjectFromString(previous.payload),
          'status': 'submitted',
          'table_status': 'occupied',
          'cancel_print_reason': ?reason,
        }),
      );
    }
    if (_activeBill.value == (id: bill.id, revision: previousRevision)) {
      _activeBill.value = bill;
    }
  }

  Future<bool> startNewAfterRequestedBill() async {
    if (commandPending.value) {
      message.value = 'STORE_COMMAND_PENDING';
      return false;
    }
    if (hasTableMove) {
      message.value = 'SUBMIT_TABLE_CHANGE_FIRST';
      return false;
    }
    final nextTableId = tableMode == 'disabled' ? null : tableId.value;
    if (needsTableSelection) {
      message.value = 'TABLE_REQUIRED';
      return false;
    }
    if (nextTableId != null && selectedTable == null) {
      message.value = 'SELECTION_CHANGED';
      return false;
    }
    if (nextTableId != null && !supportsAdditionalTableBills) {
      message.value = 'SERVER_UPGRADE_REQUIRED';
      return false;
    }
    var started = false;
    await register.run(() async {
      final actor = operator.value;
      final setup = installation.value;
      if (actor == null || setup == null) {
        throw const FormatException('SIGN_IN_REQUIRED');
      }
      await _cartWrites;
      if (!identical(operator.value, actor) ||
          installation.value?.profileId != setup.profileId ||
          !billRequested ||
          hasUnsavedBillChanges) {
        throw const FormatException('BILL_CHANGED');
      }
      // The requested bill is already saved. Replace only the register draft.
      await database.finishCartCommand(
        actor.id,
        setup.profileId,
        nextTableId: nextTableId,
      );
      clearCart(keepTable: nextTableId != null);
      _cartSaveFailed = false;
      started = true;
    });
    return started;
  }

  Future<bool> submitOrder({bool startNew = false, bool showLoading = true}) async {
    if (startNew ? !canSubmitAndNew : !canSubmit) return false;
    return _saveOpenOrder(
      billRequested ? 'bill_requested' : 'occupied',
      returnToTables: !startNew && tableMode == 'required',
      submit: true,
      keepTable: startNew,
      showLoading: showLoading,
    );
  }

  Future<bool> holdCart({String tableStatus = 'hold', bool showLoading = true}) async {
    if (!cancelTableMove()) return false;
    return _saveOpenOrder(
      tableStatus,
      returnToTables: tableMode == 'required' || tableStatus != 'hold',
      showLoading: showLoading,
    );
  }

  Future<bool> _saveOpenOrder(
    String tableStatus, {
    required bool returnToTables,
    bool submit = false,
    bool keepTable = false,
    bool showLoading = true,
  }) async {
    var saved = false;
    Json? printResult;
    final printContext = jsonObject(jsonDecode(jsonEncode(context)));
    if (tableStatus == 'bill_requested' &&
        (!await _chooseRequestTemplate(printContext) || !canSubmit || hasTableMove)) return false;
    await register.run(() async {
      await flushCart();
      final continueAtTable =
          keepTable && tableMode != 'disabled' && tableId.value != null;
      if (submit && cart.any((line) => !line.submitted && line.order['online_order'] != null)) {
        final verify = verifyOnlineOrders;
        if (verify == null) throw const FormatException('Connect online orders before submitting this bill.');
        await verify(List.of(cart));
      }
      final result = await register.sendCommand(RegisterAction.hold, {
        ..._cartCommand(),
        'table_status': tableStatus,
        if (tableStatus == 'bill_requested') 'requested_template_name': ?printContext['profile']['config']['pos_receipt']?['template_name'],
        if (submit) 'submit_order': true,
        if (continueAtTable) 'start_new_at_table': true,
      });
      if (tableStatus == 'bill_requested') printResult = result;
      clearCart(keepTable: continueAtTable);
      if (returnToTables) tab.value = SaleService.tablesTab;
      message.value = switch (tableStatus) {
        'bill_requested' => 'BILL_REQUESTED',
        'occupied' => 'ORDER_SAVED',
        _ => 'BILL_HELD',
      };
      saved = true;
      if (submit) register.wakeSaleSync();
    }, showLoading: showLoading);
    if (printResult != null) await _printRequested(printResult, printContext);
    return saved;
  }

  Future<bool> openHeldBillFromHistory(HeldBill bill) {
    if (bill.profileId != installation.value?.profileId) {
      message.value = 'WRONG_PROFILE';
      return Future.value(false);
    }
    return openPendingOrder(bill.id, refresh: true);
  }

  Future<bool> _refreshPendingBills(
    Set<String> ids, {
    required bool Function() isCurrent,
  }) async {
    final profile = installation.value?.profileId;
    final actor = operator.value;
    if (profile == null || actor == null) return false;
    try {
      final bills = await register.readPendingBills(profile, actor.id, ids);
      if (!isCurrent() || busy.value || commandPending.value) return false;
      heldBills.assignAll([
        for (final bill in heldBills)
          if (bill.profileId != profile || !ids.contains(bill.id)) bill,
        ...bills,
      ]);
      return true;
    } catch (error) {
      if (isCurrent()) register.showError(error);
      return false;
    }
  }

  /// Opens a closing-shift order directly without losing the current draft.
  Future<bool> openPendingOrder(
    String id, {
    bool refresh = false,
    bool navigate = true,
  }) async {
    if (busy.value || commandPending.value || operator.value == null) return false;
    final profile = installation.value?.profileId;
    final actor = operator.value;
    if (profile == null || actor == null) return false;
    final pairedAtStart = paired.value;
    bool isCurrent() => installation.value?.profileId == profile &&
        identical(operator.value, actor) && paired.value == pairedAtStart;
    HeldBill? find(String key) => heldBills.where((bill) =>
        bill.id == key && bill.profileId == profile).firstOrNull;
    final active = _activeBill.value;
    final ids = {id, ?active?.id};
    Future<bool> refreshBills() => _refreshPendingBills(ids, isCurrent: isCurrent);
    final stale = active != null && find(active.id)?.revision != active.revision;
    if ((refresh || stale || find(id) == null) && !await refreshBills()) return false;
    if (_activeBill.value != active) return false;
    var target = find(id);
    if (target == null) {
      message.value = 'pending_bill_no_longer_open';
      return false;
    }
    if (active?.id == id && active?.revision == target.revision) {
      if (navigate) showOpenedBill();
      return true;
    }
    if (hasTableMove) {
      message.value = 'SUBMIT_TABLE_CHANGE_FIRST';
      return false;
    }
    if (hasCartDraft) {
      if (active != null && find(active.id)?.revision != active.revision) {
        final choice = await _reviewStaleDraft(
          table: target.tableId,
          findTarget: () => find(id),
          destinationAvailable: () => find(id) != null,
          navigate: navigate,
        );
        if (choice != UnsavedItemsChoice.discard) return choice != null;
      } else if (emptyCounterSelection || (activeBillId != null && !hasUnsavedBillChanges)) {
        if (!await discardCart()) return false;
      } else if (activeBillId == null && tableId.value != null) {
        if (!await _parkTableDraft(tableId.value!)) return false;
      } else {
        final status = activeSaleStatus;
        if (!await holdCart(tableStatus: status == 'new' ? 'hold' : status)) return false;
      }
    }
    if (!isCurrent()) return false;
    target = find(id);
    if (target == null) {
      message.value = 'pending_bill_no_longer_open';
      return false;
    }
    resumeBill(target, navigate: navigate);
    return activeBillId == id;
  }

  void resumeBill(HeldBill bill, {bool navigate = true}) {
    if (bill.profileId != installation.value?.profileId) {
      message.value = 'WRONG_PROFILE';
      return;
    }
    if (!cartEditable) return;
    if (hasCartDraft) {
      message.value = 'HOLD_CURRENT_BILL';
      return;
    }
    final saved = jsonObject(jsonDecode(bill.payload));
    if (saved['hosted_revision'] != null &&
        bill.workingDayId != operatingContext['working_day_id']) {
      message.value = 'SALE_CONTEXT_CHANGED';
      return;
    }
    _quoteContext.value = jsonObject(saved['quote_context']);
    _saleType.value = saved['sale_type'] as String?;
    _deliveryCompany.value = saved['delivery_company'] as String?;
    final taxRule = _baseQuoteConfig['sale_tax_rule'];
    _selectedTaxRule.value = taxRule is Map ? jsonObject(taxRule) : null;
    _selectedPriceListRule.value = saved['price_list_rule_id'] as String?;
    tableId.value = bill.tableId;
    _additionalTableBill.value = saved['additional_table_bill'] == true;
    guestCover.value = saved['guest_cover'] as int?;
    selectedPostingDate.value = saved['posting_date'] as String?;
    billGeneration++;
    customerId.value = saved['customer_id'] as String?;
    saleNote.value = saved['note'] as String?;
    _billDiscount.value = readBillDiscount(saved['bill_discount']);
    _activeBill.value = (id: bill.id, revision: bill.revision);
    _savedLineQuantities = CartLine.savedQuantities(saved);
    cart.assignAll(CartLine.billLines(saved));
    _lastAdded.value = null;
    voidedLines.assignAll(
      jsonRows(saved['voided_lines']).map(CartLine.fromHeldSnapshot),
    );
    message.value = null;
    if (navigate) showOpenedBill();
    _saveCart();
  }

  Future<bool> discardBill(HeldBill bill, {required String reason}) async {
    if (!canVoidBills || installation.value?.profileId != bill.profileId) {
      return false;
    }
    var voided = false;
    await register.run(() async {
      await flushCart();
      await register.sendCommand(RegisterAction.discard, {
        'bill_id': bill.id,
        'bill_revision': bill.revision,
        'reason': reason,
      });
      if (_activeBill.value?.id == bill.id) {
        clearCart();
        if (tableMode == 'required' ||
            (tableMode == 'optional' && bill.tableId != null)) {
          tab.value = SaleService.tablesTab;
        }
      }
      voided = true;
      message.value = 'BILL_VOIDED';
      register.wakeSaleSync();
      if (paired.value) await register.refreshAfterStoreOperation();
    });
    return voided;
  }
}
