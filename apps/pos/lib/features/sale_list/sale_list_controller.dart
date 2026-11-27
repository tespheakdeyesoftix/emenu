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

  void open(BuildContext context, SaleHistoryEntry entry, tz.Location zone) {
    final actor = service.operatorId;
    if (actor == null) return;
    final generation = service.generation;
    showDialog<void>(
      context: context,
      builder: (_) => SaleDetailDialogWidget(
        entry: entry,
        service: service.sales,
        operatorId: actor,
        timeZone: zone,
        isCurrent: () => service.isCurrent(generation),
        afterChange: service.refresh,
        loadServer: entry.serverOnly
            ? () => service.loadDetail(entry, generation)
            : null,
      ),
    );
  }

  @override
  void onClose() {
    stop();
    tableScroll.dispose();
    super.onClose();
  }
}
