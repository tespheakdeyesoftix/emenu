part of '../sale_controller.dart';

extension TableViewMethods on SaleController {
  Future<void> changeMergeTable(BuildContext context) async {
    if (openingTable.value || !service.canOpenTable) return;
    if (!service.supportsTableChanges) {
      service.message.value = 'SERVER_UPGRADE_REQUIRED';
      return;
    }
    openingTable.value = true;
    final generation = service.billGeneration;
    bool isCurrent() =>
        context.mounted &&
        !isClosed &&
        generation == service.billGeneration &&
        service.canOpenTable;
    try {
      final choice = await showDialog<Json>(
        context: context,
        builder: (_) => const SelectTableNumberWidget(selectDestination: true),
      );
      if (choice == null || !context.mounted || !isCurrent()) return;
      final id = choice['id'] as String;
      final sameTable = id == service.tableId.value;
      final table = service.tables.where((row) => row['id'] == id).firstOrNull;
      if (table == null) {
        service.message.value = 'SELECTION_CHANGED';
        return;
      }
      final bills = service.pendingTableBills([table])[id] ?? const [];
      if (id == service.originalTableBeforeMove || bills.isEmpty) {
        if (sameTable) return;
        if (id != service.originalTableBeforeMove &&
            service.tableStatus(table) == 'booked' &&
            (!await app.onConfirm('seat_booked_table'.tr) || !isCurrent())) {
          return;
        }
        service.stageTableMove(id);
        return;
      }
      final configured = service.config['table_status_colors'];
      String? warning;
      final destination = await showDialog<TableBillChoice>(
        context: context,
        builder: (_) => StatefulBuilder(
          builder: (context, setDialogState) => RegisterToastHost(
            message: warning,
            onDismissed: (_) => setDialogState(() => warning = null),
            child: TableBillsDialog(
              tableName: tableLabel(table),
              bills: bills,
              currency: service.currency,
              configuredColors:
                  configured is Map ? jsonObject(configured) : {},
              hasDraft: false,
              canCreateBill: !sameTable && service.canStartTableBill(id),
              activeBillId: service.activeBillId,
              onTapCurrentBill: () =>
                  setDialogState(() => warning = 'MERGE_SAME_BILL'),
              canMerge: service.canMergeTableBill,
            ),
          ),
        ),
      );
      if (destination == null || !isCurrent()) return;
      if (destination.startNew) {
        service.stageTableMove(id, additional: true);
        return;
      }
      final billId = destination.billId;
      if (billId != null &&
          service.checkTableBillMerge(table, billId) &&
          await app.onConfirm('table_merge_confirm'.tr) &&
          isCurrent() &&
          await service.mergeTableBill(table, billId) &&
          !isClosed) {
        selectedLine.value = null;
      }
    } finally {
      openingTable.value = false;
    }
  }

  Future<void> openTable(
    BuildContext context,
    Json table, {
    bool fromSale = false,
  }) async {
    if (openingTable.value || !service.canOpenTable) return;
    openingTable.value = true;
    final generation = service.billGeneration;
    LoadingHandle? loading;
    try {
      final id = table['id'] as String;
      final held = service.isHeldTable(id) || service.hasParkedTable(id);
      final current = service.tableId.value == id;
      final bills = service.pendingTableBills([table])[id] ?? const [];
      final hasDraft =
          (current && service.isStartingAdditionalTableBill) ||
          service.hasParkedTable(id);
      TableBillChoice? choice;
      if (bills.length == 1 && !hasDraft) {
        final bill = bills.single;
        if (!bill.canResume) {
          if (service.online.value) {
            await _viewServerBill(context, bill);
          } else {
            service.message.value = 'sales_details_unavailable';
          }
          return;
        }
        choice = (billId: bill.id, startNew: false);
      } else if (bills.isNotEmpty) {
        final configured = service.config['table_status_colors'];
        var requestBills = false;
        choice = await showDialog<TableBillChoice>(
          context: context,
          builder: (dialogContext) => TableBillsDialog(
            tableName: tableLabel(table),
            bills: bills,
            currency: service.currency,
            configuredColors: configured is Map ? jsonObject(configured) : {},
            hasDraft: hasDraft,
            canCreateBill: service.canStartTableBill(id),
            activeBillId: current ? service.activeBillId : null,
            onViewServerBill: service.online.value
                ? (_, bill) => Navigator.pop<TableBillChoice>(
                    dialogContext, (billId: bill.id, startNew: false))
                : null,
            onRequestBills: service.canRequestSubmittedTableBills(table)
                ? () {
                    requestBills = true;
                    Navigator.pop(dialogContext);
                  }
                : null,
          ),
        );
        if (requestBills && context.mounted && !isClosed &&
            generation == service.billGeneration) {
          await service.requestSubmittedTableBills(table);
          return;
        }
        if (choice == null || !context.mounted || isClosed) return;
        final selectedId = choice.billId;
        final remote = bills.where((bill) => bill.id == selectedId && !bill.canResume).firstOrNull;
        if (remote != null) {
          if (generation == service.billGeneration) await _viewServerBill(context, remote);
          return;
        }
      }
      final startNew = choice?.startNew == true;
      int? cover;
      if (startNew || (!held && !current && service.canAssignTable(id))) {
        if (service.promptGuestCover) {
          cover = await inputGuestCover(
            table,
            startNew ? null : table['booking_pax'] as int?,
          );
          if (cover == null || !context.mounted) return;
        } else if (!startNew && service.tableStatus(table) == 'booked') {
          final seat = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(tableLabel(table)),
              content: Text('seat_booked_table'.tr),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('back'.tr),
                ),
                RegisterButton(
                  'seat_table',
                  onPressed: () => Navigator.pop(context, true),
                ),
              ],
            ),
          );
          if (seat != true || !context.mounted) return;
        }
      }
      if (!context.mounted ||
          isClosed ||
          generation != service.billGeneration) {
        return;
      }
      final billId = choice?.billId;
      final preferDraft = !startNew && choice != null && billId == null;
      final switchingBill =
          startNew ||
          (preferDraft && !service.isStartingAdditionalTableBill) ||
          (billId != null && billId != service.activeBillId);
      SaleExitChoice? saveChoice;
      var closeSavedBill = false;
      if (fromSale && switchingBill && !service.billRequested) {
        if (service.hasUnsavedBillChanges) {
          saveChoice = await showDialog<SaleExitChoice>(
            context: context,
            builder: (_) => ConfirmExitSaleDialogWidget(
              canSubmit: service.canSubmit,
              switchingBill: true,
            ),
          );
          if (saveChoice == null || !context.mounted || isClosed) return;
        } else {
          closeSavedBill = service.activeBillId != null;
        }
      }
      if (generation != service.billGeneration || !service.canOpenTable) return;
      loading = await app.showLoading();
      if (!context.mounted ||
          isClosed ||
          generation != service.billGeneration ||
          !service.canOpenTable) {
        return;
      }
      if ((saveChoice != null || closeSavedBill) && !service.cartEditable) {
        return;
      }
      if (closeSavedBill && service.hasUnsavedBillChanges) {
        service.message.value = 'BILL_CHANGED';
        return;
      }
      final ready = await switch (saveChoice) {
        SaleExitChoice.hold => service.holdCart(),
        SaleExitChoice.submit => service.submitOrder(),
        SaleExitChoice.continueWithoutSaving => Future.value(false),
        null => closeSavedBill ? service.discardCart() : Future.value(true),
      };
      if (!ready || !context.mounted || isClosed) return;
      await service.openTable(
        id,
        cover: cover,
        billId: billId,
        preferDraft: preferDraft,
        startNew: startNew,
      );
    } finally {
      loading?.close();
      openingTable.value = false;
    }
  }

  Future<void> _viewServerBill(
    BuildContext context,
    TablePendingBill bill,
  ) async {
    final operatorId = service.operator.value?.id;
    final profileId = service.installation.value?.profileId;
    if (operatorId == null) return;
    final timezone = service.business['timezone'] as String?;
    final desk = context.getInheritedWidgetOfExactType<OrderDeskData>();
    final zone = timezone == null ? tz.local : tz.getLocation(timezone);
    await SaleDetailDialogWidget(
        entry: SaleHistoryEntry(
          id: bill.id,
          status: switch (bill.status) {
            'submitted' => SaleHistoryStatus.submitted,
            'bill_requested' => SaleHistoryStatus.billRequested,
            _ => SaleHistoryStatus.hold,
          },
          activity: bill.updatedAt ?? DateTime.now(),
          currency: bill.data['currency'] as String? ?? service.currency,
          amount: bill.data['total_minor'] as int? ?? 0,
          quantity: 0,
          data: bill.data,
          serverOnly: true,
        ),
        service: service,
        operatorId: operatorId,
        timeZone: zone,
        isCurrent: () =>
            !isClosed &&
            service.operator.value?.id == operatorId &&
            service.installation.value?.profileId == profileId,
        afterChange: () => desk?.history.service.refresh(),
        loadServer: () =>
            service.register.readSalesHistory(operatorId, saleId: bill.id),
    ).openFromDesk(context);
  }

  Future<void> chooseTable(BuildContext context, String? id) async {
    final table = service.tables.where((row) => row['id'] == id).firstOrNull;
    if (table != null &&
        service.promptGuestCover &&
        id != service.tableId.value) {
      final cover = await inputGuestCover(table, table['booking_pax'] as int?);
      if (!context.mounted) return;
      if (cover == null || !service.canAssignTable(id!)) {
        tablePickerVersion.value++;
        return;
      }
      service.selectTable(id, cover: cover);
    } else {
      service.selectTable(id);
    }
  }

  Future<void> editGuestCover(BuildContext context, Json table) async {
    final id = table['id'] as String;
    final cover = await inputGuestCover(table, service.guestCover.value);
    if (context.mounted && cover != null && service.tableId.value == id) {
      service.selectTable(id, cover: cover);
    }
  }

  Future<int?> inputGuestCover(Json table, int? value) async =>
      (await app.input_number(
        title: tableLabel(table),
        value: value,
        min: 1,
        max: 1000,
        label: 'guest_cover'.tr,
        confirmText: 'seat_table'.tr,
      ))?.toInt();
}
