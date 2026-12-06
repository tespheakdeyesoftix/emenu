part of '../sale/sale_service.dart';

typedef TableSaleTotals = ({
  int guests,
  int amount,
  int pendingBills,
  DateTime? openedAt,
});
typedef TablePendingBill = ({
  String id,
  String status,
  Json data,
  DateTime? openedAt,
  DateTime? updatedAt,
  bool canResume,
});

extension TableMethods on SaleService {
  bool canRequestSubmittedTableBills(Json table) {
    if (!canOpenTable || operator.value == null || storeAuthorityPending ||
        (paired.value && (!online.value || context['store_table_bill_request'] != true)) ||
        (context['capabilities'] as Map?)?['bill_request_lock'] != true) {
      return false;
    }
    final submitted = (pendingTableBills([table])[table['id']] ?? const <TablePendingBill>[])
        .where((bill) => bill.status == 'submitted').toList();
    return submitted.isNotEmpty && (register.directOnlineSales
        ? online.value
        : submitted.every((bill) => bill.canResume)) &&
        (!submitted.any((bill) => bill.id == activeBillId) || !hasUnsavedBillChanges);
  }

  Future<bool> requestSubmittedTableBills(Json table) async {
    if (!canRequestSubmittedTableBills(table)) return false;
    final submitted = (pendingTableBills([table])[table['id']] ?? const <TablePendingBill>[])
        .where((bill) => bill.status == 'submitted').toList();
    var completed = false;
    Json? printResult;
    final printContext = jsonObject(jsonDecode(jsonEncode(context)));
    if (!await _chooseRequestTemplate(printContext) || !canRequestSubmittedTableBills(table)) return false;
    await register.run(() async {
      final actor = operator.value!;
      await flushCart();
      final ids = submitted.map((bill) => bill.id).toSet();
      final bills = register.directOnlineSales
          ? await register.readPendingBills(installation.value!.profileId, actor.id, ids)
          : heldBills.where((bill) => ids.contains(bill.id));
      if (bills.length != ids.length) throw const FormatException('BILL_CHANGED');
      final references = [for (final bill in bills) {'id': bill.id, 'revision': bill.revision}];
      printResult = await register.sendCommand(RegisterAction.requestTableBills, {
        'table_id': table['id'],
        'bills': references,
        'requested_template_name': ?printContext['profile']['config']['pos_receipt']?['template_name'],
        'expected_context': operatingContext,
      });
      if (references.any((bill) => bill['id'] == activeBillId)) {
        await loadCart(actor);
      }
      if (paired.value) {
        await register.refreshAfterStoreOperation();
      } else if (!register.directOnlineSales) {
        heldBills.assignAll(await database.watchHeldBills(profileId: installation.value!.profileId).first);
      }
      register.wakeSaleSync();
      message.value = 'BILL_REQUESTED';
      completed = true;
    });
    if (printResult != null) await _printRequested(printResult, printContext);
    return completed;
  }

  Map<String, List<TablePendingBill>> pendingTableBills(List<Json> tables) {
    final tableIds = tables.map((table) => table['id']).toSet();
    final localIds = heldBills.map((bill) => bill.id).toSet();
    final bills = <String, List<TablePendingBill>>{};
    for (final table in tables) {
      final tableId = table['id'] as String;
      final pending = table['pending_sales'];
      final serverBills = pending == null
          ? jsonRows(table['submitted_sales'])
          : jsonRows(pending);
      final seen = <String>{};
      for (final sale in serverBills) {
        final id = sale['id'] as String;
        if (!seen.add(id) || localIds.contains(id)) continue;
        final updatedAt = DateTime.tryParse(
          sale['updated_at']?.toString() ?? '',
        );
        (bills[tableId] ??= []).add((
          id: id,
          status: sale['status'] as String? ?? 'submitted',
          data: sale,
          openedAt:
              DateTime.tryParse(sale['created_at']?.toString() ?? '') ??
              updatedAt,
          updatedAt: updatedAt,
          canResume: false,
        ));
      }
      if (table['open_sale_id'] case final String id
          when pending == null &&
              !seen.contains(id) &&
              !localIds.contains(id)) {
        (bills[tableId] ??= []).add((
          id: id,
          status: 'open',
          data: {'guest_cover': table['guest_cover']},
          openedAt: null,
          updatedAt: null,
          canResume: false,
        ));
      }
    }
    for (final bill in heldBills) {
      final tableId = bill.tableId;
      if (tableId == null || !tableIds.contains(tableId)) continue;
      final sale = jsonObjectFromString(bill.payload);
      (bills[tableId] ??= []).add((
        id: bill.id,
        status: switch (sale['table_status'] ?? sale['status']) {
          'occupied' || 'submitted' => 'submitted',
          'bill_requested' => 'bill_requested',
          _ => 'hold',
        },
        data: sale,
        openedAt: heldBillOpenedAt(sale, bill.updatedAt),
        updatedAt: bill.updatedAt,
        canResume: true,
      ));
    }
    for (final entries in bills.values) {
      entries.sort(
        (a, b) => (b.updatedAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.updatedAt?.millisecondsSinceEpoch ?? 0,
        ),
      );
    }
    return bills;
  }

  Map<String, TableSaleTotals> tableSaleTotals(List<Json> tables) {
    return pendingTableBills(tables).map((table, bills) {
      var guests = 0;
      var amount = 0;
      DateTime? openedAt;
      for (final bill in bills) {
        final start = bill.openedAt;
        if (start != null && (openedAt == null || start.isBefore(openedAt))) {
          openedAt = start;
        }
        if (bill.status != 'submitted' && bill.status != 'bill_requested') {
          continue;
        }
        guests += bill.data['guest_cover'] as int? ?? 0;
        amount += bill.data['total_minor'] as int? ?? 0;
      }
      return MapEntry(table, (
        guests: guests,
        amount: amount,
        pendingBills: bills.length,
        openedAt: openedAt,
      ));
    });
  }

  bool get promptGuestCover => config['prompt_guest_cover'] == true;

  Json? get selectedTable {
    final id = tableId.value;
    return id == null
        ? null
        : tables.where((table) => table['id'] == id).firstOrNull;
  }

  bool get hasTableMove => _tableMove.value != null;
  String? get originalTableBeforeMove => _tableMove.value?.from;

  bool cancelTableMove() {
    final move = _tableMove.value;
    if (move == null) return true;
    if (busy.value || commandPending.value) return false;
    _tableMove.value = null;
    tableId.value = move.from;
    if (message.value == 'TABLE_CHANGE_PENDING') message.value = null;
    return true;
  }

  bool get supportsTableChanges =>
      (context['capabilities'] as Map?)?['table_bill_changes'] == true &&
      (!paired.value || context['store_table_bill_changes'] == true);

  void stageTableMove(String id, {bool additional = false}) {
    if (!canOpenTable || !supportsTableChanges || tableId.value == id) return;
    final from = _tableMove.value == null ? tableId.value : _tableMove.value!.from;
    if (id != from &&
        !(additional ? canStartTableBill(id) : canAssignTable(id))) {
      message.value = 'TABLE_OCCUPIED';
      return;
    }
    _tableMove.value = id == from ? null : (from: from, additional: additional);
    tableId.value = id;
    message.value = hasTableMove ? 'TABLE_CHANGE_PENDING' : null;
  }

  bool canMergeTableBill(TablePendingBill bill) =>
      bill.canResume &&
      bill.id != activeBillId &&
      cart.isNotEmpty &&
      (!billRequested && bill.status != 'bill_requested' ||
          allowsAction('allow_cancel_print_bill'));

  bool checkTableBillMerge(Json table, String billId) {
    if (billId == activeBillId) {
      message.value = 'MERGE_SAME_BILL';
      return false;
    }
    final source = heldBills.where((bill) => bill.id == activeBillId).firstOrNull;
    final target = heldBills
        .where((bill) => bill.id == billId && bill.tableId == table['id'])
        .firstOrNull;
    if (target == null) {
      message.value = 'BILL_CHANGED';
      return false;
    }
    if (source == null ||
        cart.any((line) => !line.submitted) ||
        !CartLine.billItemsSubmitted(jsonObjectFromString(source.payload)) ||
        !CartLine.billItemsSubmitted(jsonObjectFromString(target.payload))) {
      message.value = 'MERGE_SUBMIT_REQUIRED';
      return false;
    }
    return true;
  }

  Future<bool> mergeTableBill(Json table, String billId) async {
    if (!canOpenTable ||
        !supportsTableChanges ||
        !checkTableBillMerge(table, billId)) {
      return false;
    }
    final id = table['id'] as String;
    final target = heldBills.firstWhere((bill) => bill.id == billId);
    var loaded = false;
    await register.run(() async {
      final actor = operator.value;
      if (actor == null) throw const FormatException('SIGN_IN_REQUIRED');
      await flushCart();
      await register.sendCommand(RegisterAction.hold, {
        ..._cartCommand(),
        'merge_target_id': target.id,
        'merge_target_revision': target.revision,
        if (register.directOnlineSales) ...{
          'merge_target': jsonObjectFromString(target.payload),
          'merge_discount': CartLine.billTotals(cart, quoteConfig, billDiscount).billDiscount,
        },
        'merge_table_id': id,
        'table_status': 'occupied',
        'submit_order': true,
      });
      register.wakeSaleSync();
      if (!identical(operator.value, actor)) return;
      await loadCart(actor);
      if (activeBillId != billId) {
        message.value = 'BILL_CHANGED';
        return;
      }
      tableGroupId.value = table['group_id'] as String?;
      message.value = 'BILLS_MERGED';
      loaded = true;
    });
    return loaded;
  }

  bool get canRemoveTable =>
      tableMode == 'optional' &&
      !requiresBillTable &&
      tableId.value != null &&
      cartEditable;

  void removeTable() {
    if (!canRemoveTable || !cancelTableMove()) return;
    selectTable(null);
  }

  void selectTable(String? id, {int? cover}) {
    if (!cartEditable || tableMode == 'disabled') return;
    if (id == null && (tableMode == 'required' || requiresBillTable)) return;
    if (id != null && !tables.any((row) => row['id'] == id)) return;
    if (id != null && !canAssignTable(id) && id != tableId.value) return;
    if (id != tableId.value) _additionalTableBill.value = false;
    if (id != tableId.value || cover != null) {
      guestCover.value =
          cover ?? (id == null && promptGuestCover ? guestCover.value : null);
    }
    tableId.value = id;
    _saveCart();
  }

  Future<void> openTable(
    String id, {
    int? cover,
    String? billId,
    bool preferDraft = false,
    bool startNew = false,
    BuildContext? dialogContext,
    bool navigate = true,
  }) async {
    if (!canOpenTable) return;
    if (startNew && !canStartTableBill(id)) return;

    void presentTable() {
      if (navigate) showTableSale();
    }

    HeldBill? findHeld() => startNew || preferDraft
        ? null
        : heldBills
              .where(
                (bill) =>
                    bill.tableId == id && (billId == null || bill.id == billId),
              )
              .firstOrNull;

    bool checkDestination(HeldBill? held) {
      if (startNew) return canStartTableBill(id);
      if (held != null) return true;
      if (billId != null) {
        message.value = 'pending_bill_no_longer_open';
        return false;
      }
      if (hasParkedTable(id) || canAssignTable(id)) return true;
      message.value = 'TABLE_OCCUPIED';
      return false;
    }

    final active = _activeBill.value;
    if (active != null && activeHeldBill == null) {
      final actor = operator.value;
      final profile = installation.value?.profileId;
      final generation = billGeneration;
      final wasPaired = paired.value;
      bool isCurrent() =>
          canOpenTable &&
          identical(operator.value, actor) &&
          installation.value?.profileId == profile &&
          paired.value == wasPaired &&
          billGeneration == generation &&
          _activeBill.value == active;

      if (!await _refreshPendingBills(
        {active.id, ?billId},
        isCurrent: isCurrent,
      )) {
        return;
      }
      if (activeHeldBill == null) {
        if (dialogContext != null && !dialogContext.mounted) return;
        if (!checkDestination(findHeld())) return;
        final choice = await _reviewStaleDraft(
          dialogContext: dialogContext,
          table: id,
          findTarget: findHeld,
          destinationAvailable: () => checkDestination(findHeld()),
          cover: cover,
          startNew: startNew,
          navigate: navigate,
        );
        if (choice != UnsavedItemsChoice.discard || !canOpenTable ||
            !identical(operator.value, actor) ||
            installation.value?.profileId != profile) {
          return;
        }
      }
    }

    final previousTable = tableId.value;
    if (!startNew &&
        previousTable == id &&
        (billId == null
            ? !preferDraft || isStartingAdditionalTableBill
            : billId == _activeBill.value?.id)) {
      message.value = null;
      if (activeBillId != null) {
        if (navigate) showOpenedBill();
      } else {
        presentTable();
      }
      return;
    }
    if (hasTableMove) {
      message.value = 'SUBMIT_TABLE_CHANGE_FIRST';
      presentTable();
      return;
    }

    var held = findHeld();
    if (!checkDestination(held)) return;
    final parked = hasParkedTable(id);

    if (emptyCounterSelection) clearCart();
    final activeBill = _activeBill.value;
    var keptLocally = false;
    if (activeBill != null && billRequested) {
      if (activeHeldBill == null) {
        message.value = 'BILL_CHANGED';
        return;
      }
      // Close the local cart for the saved bill before switching tables.
      if (!await discardCart(showLoading: false)) return;
    } else if (activeBill != null && !hasUnsavedBillChanges) {
      // The held bill already contains this revision. Switching tables only
      // needs to release the local cart, even if the bill can't be edited now.
      if (!await discardCart(showLoading: false)) return;
    } else if (activeBill != null && cart.isEmpty) {
      message.value = 'EMPTY_CART';
      presentTable();
      return;
    } else if ((cart.isNotEmpty || saleNote.value != null) &&
        (previousTable != null || held != null || parked || startNew)) {
      if (needsTableSelection) {
        message.value = 'TABLE_REQUIRED';
        return;
      }
      if (activeBill == null) {
        if (previousTable == null) {
          message.value = 'FINISH_CURRENT_ORDER';
          presentTable();
          return;
        }
        keptLocally = await _parkTableDraft(previousTable, showLoading: false);
        if (!keptLocally) return;
      } else {
        final current = heldBills
            .where((bill) => bill.id == activeBill.id)
            .firstOrNull;
        final status = previousTable == null
            ? 'hold'
            : current == null
            ? 'occupied'
            : jsonObject(jsonDecode(current.payload))['table_status']
                      as String? ??
                  'hold';
        if (!await holdCart(tableStatus: status, showLoading: false)) return;
      }
    }
    if (!canOpenTable || !cartEditable) return;
    held = findHeld();
    if (billId != null && held == null) {
      message.value = 'pending_bill_no_longer_open';
      return;
    }

    if (startNew) {
      if (!canStartTableBill(id)) return;
      clearCart();
      _additionalTableBill.value = true;
      tableId.value = id;
      guestCover.value = cover;
      _saveCart();
      message.value = keptLocally ? 'TABLE_DRAFT_KEPT' : null;
      presentTable();
      return;
    }
    if (held != null) {
      if (cart.isEmpty && _activeBill.value == null) clearCart();
      resumeBill(held, navigate: navigate);
      return;
    }
    if (parked) {
      await register.run(() async {
        final actor = operator.value!;
        await flushCart();
        await database.restoreTableDraft(
          actor.id,
          installation.value!.profileId,
          id,
        );
        await loadCart(actor);
        presentTable();
      }, showLoading: false);
      return;
    }
    if (!canAssignTable(id)) {
      message.value = 'TABLE_OCCUPIED';
      return;
    }
    selectTable(id, cover: cover);
    message.value = keptLocally ? 'TABLE_DRAFT_KEPT' : null;
    presentTable();
  }

  Future<bool> _parkTableDraft(String id, {bool showLoading = true}) async {
    if (hasParkedTable(id)) {
      message.value = 'FINISH_CURRENT_ORDER';
      return false;
    }
    var saved = false;
    await register.run(() async {
      await flushCart();
      await database.parkTableDraft(
        operator.value!.id,
        installation.value!.profileId,
        id,
      );
      _parkedTableIds.add(id);
      clearCart();
      saved = true;
    }, showLoading: showLoading);
    return saved;
  }

  bool hasParkedTable(String id) => _parkedTableIds.contains(id);

  bool get canOpenTable =>
      tableMode != 'disabled' && !commandPending.value && !busy.value;

  bool canStartTableBill(String id) =>
      canOpenTable &&
      supportsAdditionalTableBills &&
      tables.any((row) => row['id'] == id);

  bool canAssignTable(String id) =>
      tables.any(
        (table) => table['id'] == id && table['open_sale_id'] == null,
      ) &&
      !isHeldTable(id) &&
      !hasParkedTable(id);

  String tableStatus(Json table, {bool showBooking = false}) {
    final statuses = (pendingTableBills([table])[table['id']] ??
            const <TablePendingBill>[])
        .map((bill) => bill.status)
        .toSet();
    final booking = Booking.forTable(table);
    if (showBooking && booking != null) return 'booked';
    // A table can contain several bills; color follows workflow priority,
    // independently of which bill was saved most recently.
    if (statuses.contains('hold')) return 'hold';
    if (statuses.contains('bill_requested')) return 'bill_requested';
    if (statuses.contains('submitted') || statuses.contains('open')) {
      return 'occupied';
    }
    if (table['open_sale_id'] != null) return 'occupied';
    if (table['booking'] is Map) {
      return booking == null ? 'vacant' : 'booked';
    }
    final arrival = DateTime.tryParse(
      table['booking_arrival_at'] as String? ?? '',
    );
    if (arrival != null) {
      final now = DateTime.now();
      return now.isBefore(arrival.add(const Duration(hours: 2))) &&
              !now.isBefore(arrival.subtract(const Duration(minutes: 30)))
          ? 'booked'
          : 'vacant';
    }
    return switch (table['status']) {
      'occupied' ||
      'bill_requested' ||
      'hold' ||
      'booked' => table['status'] as String,
      _ => 'vacant',
    };
  }
}
