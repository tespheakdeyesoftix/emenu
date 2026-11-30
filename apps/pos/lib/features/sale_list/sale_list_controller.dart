import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../sales/sale/sale_history_entry.dart';
import 'sale_list_services.dart';
import 'widgets/sale_detail_dialog_widget.dart';

class SaleListController extends GetxController {
  SaleListController(this.service);
  final SaleListService service;
  final tab = SaleHistoryStatus.all.obs;
  final cards = RxnBool();
  final tableScroll = ScrollController();
  Worker? _scopeWorker;

  void start() {
    _scopeWorker ??= ever(
      service.scopeVersion,
      (_) => tab.value = SaleHistoryStatus.all,
    );
    service.start();
  }

  void stop() {
    service.stop();
    _scopeWorker?.dispose();
    _scopeWorker = null;
  }

  Future<void> open(
    BuildContext context,
    SaleHistoryEntry entry,
    tz.Location zone, {
    bool fromDesk = false,
  }) async {
    final actor = service.operatorId;
    if (actor == null) return;
    final generation = service.generation;
    final detail = SaleDetailDialogWidget(
      entry: entry,
      service: service.sales,
      operatorId: actor,
      timeZone: zone,
      isCurrent: () => service.isCurrent(generation),
      afterChange: service.refresh,
      loadServer: entry.serverOnly
          ? () => service.loadDetail(entry, generation)
          : null,
    );
    if (fromDesk && entry.serverOnly) {
      await detail.openFromDesk(context);
    } else {
      await showDialog<void>(context: context, builder: (_) => detail);
    }
  }

  @override
  void onClose() {
    stop();
    tableScroll.dispose();
    super.onClose();
  }
}
