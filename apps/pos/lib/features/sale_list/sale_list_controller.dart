import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../sales/sale/sale_history_entry.dart';
import '../../core/sale_types.dart';
import '../../core/register_history_scope.dart';
import 'history_browser.dart';
import 'sale_list_services.dart';
import 'widgets/sale_detail_dialog_widget.dart';
import '../../shared/detail_dialog.dart';

class SaleListController extends GetxController {
  SaleListController(this.service);
  final SaleListService service;
  final tab = SaleHistoryStatus.all.obs;
  final cards = RxnBool();
  final tableScroll = ScrollController();
  Worker? _scopeWorker;
  final searchText = TextEditingController();
  final searchExpanded = false.obs;
  final keyword = ''.obs;
  final filters = const HistoryFilters().obs;
  final syncFilter = HistorySync.all.obs;
  final sort = HistorySort.newest.obs;
  final layout = ColumnLayout.defaults().obs;
  final limit = 20.obs;
  final vertical = ScrollController();
  Timer? _debounce;
  Object? _indexSource;
  String? _indexLanguage;
  List<HistoryRow> _index = [];
  int resultCount = 0;
  static const _layoutKey = 'epos.sales.columns.v1';
  int _layoutVersion = 0;

  List<HistoryRow> index(tz.Location zone) {
    final entries = service.rows;
    final language = Get.locale?.toString();
    if (!identical(entries, _indexSource) || language != _indexLanguage) {
      final context = service.register.context;
      final tables = {
        for (final t in service.register.tables) t['id'] as String: t,
      };
      final types = ProfileSaleTypes(context);
      _index = [
        for (final e in entries) HistoryRow(e, context, tables, types, zone),
      ];
      _indexSource = entries;
      _indexLanguage = language;
    }
    return _index;
  }

  void search(String value) {
    _debounce?.cancel();
    void commit() {
      keyword.value = value.trim().toLowerCase();
      firstPage();
    }

    if (value.isEmpty) {
      commit();
    } else {
      _debounce = Timer(const Duration(milliseconds: 320), commit);
    }
  }

  void firstPage() {
    limit.value = 20;
    if (vertical.hasClients) vertical.jumpTo(0);
  }

  void nextPage() {
    if (limit.value < resultCount) limit.value += 20;
  }

  void scrollChanged() {
    if (vertical.hasClients &&
        vertical.position.extentAfter < 96 &&
        vertical.offset > 0) {
      nextPage();
    }
  }

  void applyFilters(HistoryFilters next) {
    filters.value = next;
    final shift = next.fields[HistoryField.shift],
        day = next.fields[HistoryField.day];
    service.selectPeriod(
      next.dates == null && shift == null && day == null
          ? null
          : (dates: next.dates, shift: shift, day: day),
    );
    firstPage();
  }

  Future<void> loadLayout() async {
    final version = ++_layoutVersion;
    try {
      final raw = await service.register.access.vault.read(key: _layoutKey);
      if (version == _layoutVersion) layout.value = ColumnLayout.decode(raw);
    } on FormatException {
      if (version == _layoutVersion) layout.value = ColumnLayout.defaults();
    } catch (_) {
      /* Device storage may be temporarily unavailable. */
    }
  }

  Future<void> saveLayout(ColumnLayout next) async {
    ++_layoutVersion;
    await service.register.access.vault.write(
      key: _layoutKey,
      value: next.encode(),
    );
    layout.value = next;
  }

  void start() {
    _scopeWorker ??= ever(service.scopeVersion, (_) {
      tab.value = SaleHistoryStatus.all;
      _debounce?.cancel();
      searchText.clear();
      searchExpanded.value = false;
      keyword.value = '';
      filters.value = const HistoryFilters();
      syncFilter.value = HistorySync.all;
      firstPage();
    });
    vertical.removeListener(scrollChanged);
    vertical.addListener(scrollChanged);
    service.start();
  }

  void stop() {
    _debounce?.cancel();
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
    if (service.sales.mobileOrderMode &&
        (!fromDesk || !service.isPendingOrder(entry))) {
      return;
    }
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
      readOnly: service.scope?.period == RegisterHistoryPeriod.archive,
      loadServer: entry.serverOnly
          ? () => service.loadDetail(entry, generation)
          : null,
      loadBooking: !entry.serverOnly && entry.data['booking_id'] is String
          ? () => service.loadDetail(entry, generation)
          : null,
    );
    if (fromDesk && entry.serverOnly) {
      await detail.openFromDesk(context);
    } else {
      await showDetailDialog(context, (_) => detail);
    }
  }

  @override
  void onClose() {
    stop();
    searchText.dispose();
    vertical.dispose();
    tableScroll.dispose();
    super.onClose();
  }
}
