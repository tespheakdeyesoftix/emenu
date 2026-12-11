part of 'online_order_controller.dart';

extension OnlineOrderMethod on OnlineOrderController {
  Future<void> showDetail(BuildContext context, OnlineOrder row) async {
    if (busy.value || _viewingDetail) return;
    busy.value = true;
    final actor = service.register.operator.value;
    final profile = service.register.installation.value;
    try {
      final order = await service.detail(row.id);
      if (!context.mounted ||
          isClosed ||
          actor != service.register.operator.value ||
          profile != service.register.installation.value) {
        return;
      }
      busy.value = false;
      _viewingDetail = true;
      ModalRoute<dynamic>? detailRoute;
      Widget detail(BuildContext routeContext, {bool bottomSheet = false}) {
        detailRoute = ModalRoute.of(routeContext);
        return OnlineOrderDetailDialogWidget(
          controller: this,
          order: order,
          bottomSheet: bottomSheet,
        );
      }

      final OnlineOrderDetailResult? result;
      if (usesFullScreenDetail(context)) {
        result = await showModalBottomSheet<OnlineOrderDetailResult>(
          context: context,
          useRootNavigator: true,
          useSafeArea: true,
          isScrollControlled: true,
          isDismissible: false,
          enableDrag: false,
          backgroundColor: Theme.of(context).colorScheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          builder: (_) => LayoutBuilder(
            builder: (routeContext, constraints) => ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: constraints.maxWidth,
                maxHeight: constraints.maxHeight * .92,
              ),
              child: detail(routeContext, bottomSheet: true),
            ),
          ),
        );
      } else {
        result = await showDialog<OnlineOrderDetailResult>(
          context: context,
          barrierDismissible: false,
          builder: (routeContext) => detail(routeContext),
        );
      }
      final register = service.register;
      final generation = register.sales.billGeneration;
      // The pop result arrives before the dialog's exit transition finishes.
      await detailRoute?.completed;
      if (!context.mounted ||
          isClosed ||
          actor != register.operator.value ||
          profile != register.installation.value ||
          generation != register.sales.billGeneration) {
        return;
      }
      switch (result) {
        case OnlineOrderDetailResult.review:
          register.selectTab(RegisterController.sellTab);
          register.message.value = 'online_review_in_pos';
        case OnlineOrderDetailResult.sell:
          register.selectTab(RegisterController.sellTab);
        case OnlineOrderDetailResult.bill:
          register.sales.showOpenedBill();
        case OnlineOrderDetailResult.close || null:
          break;
      }
    } catch (e) {
      if (context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('online_orders'.tr),
            content: Text('$e'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('close'.tr),
              ),
            ],
          ),
        );
      }
    } finally {
      _viewingDetail = false;
      if (!isClosed) busy.value = false;
    }
  }

  CartLine mapItem(OnlineOrder order, Json item) => mapOnlineOrderLine(
    order,
    item,
    service.register.sales.products,
    priceCatalog: service.register.sales.catalog,
  );

  Future<bool> accept(
    BuildContext context,
    OnlineOrder order,
    Set<String> selected,
  ) async {
    final register = service.register;
    final sales = register.sales;
    final actor = register.operator.value;
    final setup = register.installation.value;
    if (actor == null || setup == null || selected.isEmpty) return false;
    bool current() =>
        context.mounted &&
        !isClosed &&
        register.operator.value == actor &&
        register.installation.value == setup;
    final latest = await service.detail(order.id);
    if (!current()) return false;
    if (!latest.submitted && !latest.canReaccept) {
      throw const FormatException(
        'This order has already been reviewed. Refresh the list.',
      );
    }
    if (latest.tableId == null || latest.currency != sales.currency) {
      throw const FormatException(
        'The table or currency does not match this POS profile.',
      );
    }
    final records = await service.store.records(
      setup.businessId,
      orderIds: {order.id},
    );
    if (!current()) return false;
    if (records.any(
          (r) =>
              r['order_id'] == order.id &&
              (!latest.canReaccept || r['state'] != 'acknowledged'),
        ) ||
        sales.cart.any(
          (line) =>
              line.order['online_order']?['id'] == order.id &&
              (!latest.canReaccept || !line.submitted),
        )) {
      throw const FormatException(
        'This online order is already in POS. Open its existing bill.',
      );
    }
    if (!selected.every(
      (id) => latest.products.any((p) => p['id'] == id && latest.canSelect(p)),
    )) {
      throw const FormatException(
        'The online items changed. Open the order again.',
      );
    }
    final items = [
      for (final item in latest.products)
        if (selected.contains(item['id'])) mapItem(latest, item),
    ];
    final table = sales.tables
        .where((t) => t['id'] == latest.tableId)
        .firstOrNull;
    if (table == null || sales.tableMode == 'disabled') {
      throw const FormatException(
        'This table is not available in the current POS profile.',
      );
    }
    final generation = sales.billGeneration;
    final bills = sales.pendingTableBills([table])[latest.tableId] ?? [];
    TableBillChoice choice = (billId: null, startNew: false);
    if (!context.mounted) return false;
    if (bills.isNotEmpty) {
      final result = await showDialog<TableBillChoice>(
        context: context,
        builder: (ctx) => TableBillsDialog(
          tableName: '${context.seatingText('online_table')} ${latest.table}',
          bills: bills,
          currency: sales.currency,
          configuredColors: {},
          hasDraft: false,
          canCreateBill: sales.canStartTableBill(latest.tableId!),
          onViewServerBill: (_, bill) =>
              Navigator.pop(ctx, (billId: bill.id, startNew: false)),
        ),
      );
      if (!current() || result == null || generation != sales.billGeneration) {
        return false;
      }
      choice = result;
    }
    if (sales.cart.isNotEmpty || sales.activeBillId != null) {
      if (sales.activeBillId != choice.billId || sales.hasUnsavedBillChanges) {
        if (!context.mounted) return false;
        final keep = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('online_current_bill'.tr),
            content: Text('online_hold_prompt'.tr),
            actions: dialogActions([
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('cancel'.tr),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('online_hold_continue'.tr),
              ),
            ]),
          ),
        );
        if (!current() || keep != true || generation != sales.billGeneration) {
          return false;
        }
        final saved = sales.activeBillId != null && !sales.hasUnsavedBillChanges
            ? await sales.discardCart()
            : await sales.holdCart();
        if (!saved || !current()) return false;
      }
    }
    if (choice.billId case final String id) {
      final local = sales.heldBills.any((bill) => bill.id == id);
      final opened = local
          ? await sales.openPendingOrder(id, refresh: true, navigate: false)
          : await sales.resumeHostedBill(
              await register.readSalesHistory(actor.id, saleId: id),
              id,
              actor.id,
              navigate: false,
            );
      if (!opened || !current()) return false;
    } else {
      await sales.openTable(
        latest.tableId!,
        startNew: choice.startNew,
        dialogContext: context,
        navigate: false,
      );
    }
    if (!current() ||
        sales.tableId.value != latest.tableId ||
        !sales.cartEditable ||
        sales.billRequested ||
        (choice.billId != null && sales.activeBillId != choice.billId) ||
        (choice.startNew && sales.activeBillId != null)) {
      throw const FormatException(
        'The selected bill cannot be edited. Choose another bill or create a new one.',
      );
    }
    // Recheck server state after dialogs, before changing the cart.
    final fresh = await service.detail(order.id);
    if (!current()) return false;
    if (fresh.status != latest.status ||
        !selected.every(
          (id) =>
              fresh.products.any((p) => p['id'] == id && fresh.canSelect(p)),
        )) {
      throw const FormatException(
        'Another cashier has already reviewed this order.',
      );
    }
    if (sales.cart.length + items.length > 60) {
      throw const FormatException(
        'This bill has too many items. Create a new bill.',
      );
    }
    await sales.addOnlineOrderItems(items);
    return current();
  }

  Future<OnlineOrderDetailResult?> resume(OnlineOrder order) async {
    final review = service.review(order.id);
    final sales = service.register.sales;
    if (sales.cart.any(
      (line) =>
          line.order['online_order']?['id'] == order.id &&
          (review?['state'] != 'staged' ||
              !line.submitted ||
              review?['bill_id'] == sales.activeBillId),
    )) {
      return OnlineOrderDetailResult.sell;
    }
    if (review == null) return null;
    final opened = await sales.openPendingOrder(
      review['bill_id'] as String,
      refresh: true,
      navigate: false,
    );
    return opened ? OnlineOrderDetailResult.bill : null;
  }
}
