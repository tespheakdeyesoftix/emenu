import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../sale_list/sale_list_controller.dart';
import '../../sale_list/sale_list_services.dart';
import '../sale/sale_history_entry.dart';
import '../sale/sale_service.dart';
import '../sale_controller.dart';

const pendingOrderStatuses = [
  SaleHistoryStatus.hold,
  SaleHistoryStatus.submitted,
  SaleHistoryStatus.billRequested,
];

/// One profile-scoped history subscription feeds the tabs and their inbox.
class OrderDeskHistory extends StatefulWidget {
  const OrderDeskHistory({super.key, required this.sales, required this.child});
  final SaleService sales;
  final Widget child;

  @override
  State<OrderDeskHistory> createState() => _OrderDeskHistoryState();
}

class _OrderDeskHistoryState extends State<OrderDeskHistory> {
  late final history = SaleListController(SaleListService(widget.sales));

  @override
  void initState() {
    super.initState();
    history.start();
  }

  @override
  void dispose() {
    history.onClose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      OrderDeskData.watch(history, widget.child);
}

class OrderDeskData extends InheritedWidget {
  static Widget watch(SaleListController history, Widget child) => Obx(() {
    final service = history.service;
    service.revision.value;
    final rows = service.rows
        .where((r) => pendingOrderStatuses.contains(r.status))
        .toList();
    return OrderDeskData(
      history: history,
      bills: rows,
      deliveryCount: rows
          .where((r) => r.data['sale_type'] == 'delivery')
          .length,
      loading: service.loading || service.loadingServer,
      child: child,
    );
  });
  const OrderDeskData({
    super.key,
    required this.history,
    required this.bills,
    required this.deliveryCount,
    required this.loading,
    required super.child,
  });
  final SaleListController history;
  final List<SaleHistoryEntry> bills;
  final int deliveryCount;
  final bool loading;

  static OrderDeskData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OrderDeskData>()!;

  Future<void> openBill(
    BuildContext context,
    SaleController controller,
    SaleHistoryEntry row,
    tz.Location zone,
  ) async {
    final sales = controller.service;
    if (controller.openingTable.value ||
        sales.busy.value ||
        sales.commandPending.value) {
      return;
    }
    controller.openingTable.value = true;
    try {
      if (row.serverOnly) {
        await history.open(context, row, zone, fromDesk: true);
      } else {
        await sales.openPendingOrder(row.id);
      }
    } finally {
      controller.openingTable.value = false;
    }
  }

  @override
  bool updateShouldNotify(OrderDeskData oldWidget) => bills != oldWidget.bills;
}
