import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../features/shifts/widgets/bill_sync_review_dialog.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../auths/login_service.dart';
import '../auths/widgets/authorize_action_dialog.dart';
import '../core/currency_format.dart';
import '../core/api_endpoint.dart';
import '../core/pos_api.dart';
import '../core/pricing.dart';
import '../core/register_database.dart';
import '../core/register_shift_reports.dart';
import '../features/register/register_controller.dart';
import '../features/sale_list/widgets/sale_detail_dialog_widget.dart';
import '../features/shifts/summary_report_settings.dart';
import '../features/shifts/widgets/close_shift_dialog_widget.dart';
import '../features/shifts/widgets/open_shift_dialog_widget.dart';
import '../features/shifts/widgets/pending_shift_orders_dialog.dart';
import '../features/sales/sale/sale_history_entry.dart';
import '../features/sales/sale/sale_service.dart';
import '../shared/app_theme.dart';
import '../shared/detail_dialog.dart';
import '../shared/forms/app_selection_field.dart';
import '../shared/forms/app_text_field.dart';
import '../shared/surface_card.dart';
import '../shared/mobile_pull_to_refresh.dart';
import 'shared_widgets.dart';
import 'shift_reports_view.dart';
import 'shift_pending_bills.dart';
import 'local_transaction_reset_dialog.dart';

enum _ShiftTab { current, pending, reports }

class ShiftView extends StatefulWidget {
  const ShiftView(this.controller, {super.key, this.layout});
  final Widget Function(Widget body, {Widget? trailing})? layout;

  final RegisterController controller;

  @override
  State<ShiftView> createState() => _ShiftViewState();
}

class _ShiftViewState extends State<ShiftView> {
  RegisterController get controller => widget.controller;
  late final Worker watcher;
  Timer? refreshDelay;
  Json? report, sync;
  String? reportOperator, reportProfile;
  DateTime? updatedAt;
  bool loading = false, unavailable = false;
  _ShiftTab tab = _ShiftTab.current;
  StreamSubscription<List<Json>>? queueSubscription;
  (String, String, bool)? queueScope;
  List<Json>? queue;
  bool queueError = false, allShifts = false;
  int remoteRequest = 0;
  bool readingRemoteQueue = false;
  bool authorizingDrawer = false;
  int request = 0;

  Json get business => jsonObject(controller.context['business']);
  bool get manager => shiftManager(controller.operator.value?.role ?? '');
  bool get detailsEnabled => controller.storeOperations
      ? controller.supportsStoreShiftManagement
      : controller.supportsShiftManagement;

  @override
  void initState() {
    super.initState();
    watcher = everAll([
      controller.snapshot,
      controller.installation,
      controller.paired,
      controller.shiftRefreshRevision,
      controller.pending,
      controller.storeSyncHead,
      controller.operator,
      controller.online,
    ], (_) => _schedule());
    _schedule();
  }

  @override
  void dispose() {
    watcher.dispose();
    refreshDelay?.cancel();
    queueSubscription?.cancel();
    super.dispose();
  }

  void _bindQueue() {
    final profile = controller.installation.value?.profileId;
    final operator = controller.operator.value?.id;
    final scope = profile == null || operator == null
        ? null
        : (profile, operator, controller.paired.value);
    if (scope == queueScope) return;
    queueSubscription?.cancel();
    queueScope = scope;
    remoteRequest++;
    readingRemoteQueue = false;
    setState(() {
      queue = null;
      queueError = false;
      allShifts = false;
    });
    if (scope == null || scope.$3) return;
    queueSubscription = controller.database
        .pendingBillJobs(scope.$1)
        .watch()
        .listen(
          (rows) {
            if (mounted && queueScope == scope) {
              setState(() {
                queue = rows;
                queueError = false;
              });
            }
          },
          onError: (Object error) {
            if (mounted && queueScope == scope) {
              setState(() => queueError = true);
            }
          },
        );
  }

  Future<void> _readRemoteQueue() async {
    final scope = queueScope;
    if (scope == null || !scope.$3 || readingRemoteQueue) return;
    readingRemoteQueue = true;
    final ticket = ++remoteRequest;
    try {
      if (controller.context['store_bill_sync_queue'] != true) {
        throw const FormatException('SERVER_UPGRADE_REQUIRED');
      }
      final result = await controller.network
          .shiftManagement(scope.$2, {'kind': 'pending_bills'})
          .timeout(const Duration(seconds: 6));
      final rows = jsonRows(result['jobs']);
      if (mounted && ticket == remoteRequest) {
        setState(() {
          queue = rows;
          queueError = false;
        });
      }
    } catch (_) {
      if (mounted && ticket == remoteRequest) setState(() => queueError = true);
    } finally {
      if (ticket == remoteRequest) readingRemoteQueue = false;
    }
  }

  void _openQueue({required bool all}) {
    setState(() {
      allShifts = all;
      tab = _ShiftTab.pending;
    });
    unawaited(_readRemoteQueue());
  }

  void _schedule() {
    _bindQueue();
    refreshDelay?.cancel();
    refreshDelay = Timer(const Duration(milliseconds: 120), _load);
  }

  Future<void> _load() async {
    final operator = controller.operator.value?.id;
    final profile = controller.installation.value?.profileId;
    if (!mounted ||
        operator == null ||
        profile == null ||
        controller.snapshot.value == null) {
      return;
    }
    final ticket = ++request;
    unawaited(_readRemoteQueue());
    final shift = controller.context['cashier_shift'] as Map?;
    final id = shift?['id'];
    setState(() => loading = true);
    try {
      final responses = await Future.wait<Json?>([
        _readSummary(profile, shift == null ? null : jsonObject(shift)),
        _readSync(),
      ]);
      if (!mounted ||
          ticket != request ||
          operator != controller.operator.value?.id ||
          profile != controller.installation.value?.profileId ||
          id != (controller.context['cashier_shift'] as Map?)?['id']) {
        return;
      }
      setState(() {
        final summary = responses[0];
        final keepPrevious =
            summary == null &&
            id != null &&
            report?['id'] == id &&
            reportOperator == operator &&
            reportProfile == profile;
        if (!keepPrevious) {
          report = summary;
          updatedAt = summary == null ? null : DateTime.now();
        }
        sync = responses[1];
        reportOperator = operator;
        reportProfile = profile;
        unavailable = id != null && summary == null;
      });
    } catch (_) {
      if (mounted && ticket == request) setState(() => unavailable = true);
    } finally {
      if (mounted && ticket == request) setState(() => loading = false);
    }
  }

  Future<Json?> _readSummary(String profileId, Json? shift) async {
    final shiftId = shift?['id'];
    if (shiftId is! String || shift == null) return null;
    final store = controller.storeOperations;
    final standalone = !controller.paired.value && !store;
    if (detailsEnabled && (store || controller.online.value)) {
      try {
        return await controller
            .readShiftManagement({'kind': 'summary', 'id': shiftId})
            .timeout(const Duration(seconds: 6));
      } catch (_) {
        if (!standalone) return null;
      }
    }
    if (!standalone) return null;
    final cash = _readCashFallback(shiftId);
    final local = await RegisterShiftReports(controller.database)
        .readLocalSummary(profileId, shift, controller.paymentTypes);
    return {...local, ...await cash};
  }

  Future<Json> _readCashFallback(String shiftId) async {
    if (!controller.online.value) return {};
    final canViewOpening = manager;
    try {
      final rows = await controller
          .readShiftCashMovements(shiftId)
          .timeout(const Duration(seconds: 6));
      return {
        'cash': [
          for (final row in rows)
            if (canViewOpening || row['kind'] != 'opening') row,
        ],
        'movements': rows.reversed
            .where((row) => row['kind'] != 'opening')
            .take(10)
            .toList(),
        'tenders': [
          for (final (id: id, name: name, currency: currency, cash: _)
              in floatTypes)
            {
              'payment_type_id': id,
              'payment_type_name': name,
              'currency': currency,
            },
        ],
      };
    } catch (_) {
      return {};
    }
  }

  Future<Json?> _readSync() async {
    if (!controller.supportsStoreShiftManagement) return null;
    try {
      return await controller
          .readShiftManagement({'kind': 'sync'})
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      return null;
    }
  }

  Future<void> _refresh() async {
    if (loading || controller.busy.value) return;
    await controller.refreshRegister();
    if (!mounted) return;
    refreshDelay?.cancel();
    await _load();
  }

  Future<void> _recover(StoreOperatingEvent event) async {
    final payload = jsonObject(jsonObjectFromString(event.envelope)['payload']);
    final amount = payload['total_minor'] ?? payload['amount_minor'];
    final currency = payload['currency'];
    final profile = await controller.database.readSnapshot(
      event.profileId ?? controller.installation.value!.profileId,
    );
    if (!mounted) return;
    final name = ((profile?['context'] as Map?)?['profile'] as Map?)?['name'];
    final action = switch (event.kind) {
      'checkout' => 'pay',
      'reversal' => 'reverse_sale',
    'reopen_sale' => 'reopen_order',
      'cash_movement' => payload['kind'] as String,
      _ => event.kind,
    };
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => ReasonDialog(
        'approve_store_sync',
        details: [
          if (name is String) Text(name),
          Text('${action.tr} · ${event.operatorName ?? event.operatorId}'),
          if (amount is int && currency is String)
            Text(amount.toMinorCurrency(currency)),
          Text('recover_original_operator'.tr),
        ],
      ),
    );
    if (reason != null) await controller.approveStoreSync(event, reason);
  }

  List<_CountRow> get floatTypes => [
    for (final type in controller.paymentTypes.where(allowsCashFloat))
      for (final currency in paymentCurrencies(type))
        (
          id: type['id'] as String,
          name: type['name'] as String,
          currency: currency,
          cash: true,
        ),
  ];

  Future<void> _cashMovement(String id, String kind) async {
    final input = await showResponsiveForm<Json>(
      context: context,
      builder: (_, bottomSheet) =>
          _CashMovementDialog(kind, floatTypes, bottomSheet: bottomSheet),
    );
    if (input != null && mounted) {
      final saved = await controller.operation(
        ApiEndpoint.cashierShiftCashFloatsFor(id),
        input,
      );
      if (saved && mounted) {
        refreshDelay?.cancel();
        await _load();
      }
    }
  }

  bool _closingShift = false;

  Future<void> _closeShift(String id) async {
    if (_closingShift) return;
    _closingShift = true;
    try {
      await _reconcileShift(id);
    } finally {
      _closingShift = false;
    }
  }

  Set<String> _pendingBills(Json snapshot) {
    final profile = controller.installation.value?.profileId;
    return {
      ...?(snapshot['pending_bill_ids'] as List?)?.whereType<String>(),
      for (final bill in controller.heldBills)
        if (bill.profileId == profile) bill.id,
    };
  }

  Future<void> _reconcileShift(String id) async {
    final profile = controller.installation.value?.profileId;
    final operatorId = controller.operator.value?.id;
    bool isCurrent() => mounted &&
        controller.installation.value?.profileId == profile &&
        controller.operator.value?.id == operatorId;
    Future<String?> viewOrders(Set<String> ids) async {
      final choice = await showDialog<String>(
        context: context,
        builder: (_) => PendingShiftOrdersDialog(register: controller, pendingIds: ids),
      );
      return isCurrent() ? choice : null;
    }
    var entered = <String, int>{};
    var closingNotes = <String, String>{};
    var changed = false;
    while (mounted) {
      final preview = await controller.shiftPreview(id);
      if (preview == null || !mounted) return;
      final shift = controller.context['cashier_shift'] as Map?;
      final subtitle = [
        (controller.context['profile'] as Map?)?['name'],
        shift?['document_number'],
        (controller.context['working_day'] as Map?)?['business_date'] ??
            shift?['business_date'] ??
            controller.context['local_date'],
      ].whereType<String>().join(' · ');
      final rows = jsonRows(preview['counts']);
      final showClosingAmounts =
          controller.config['show_cash_float_closing_amount'] != false;
      final result = await showResponsiveDialog<ShiftClosingInput>(
        context: context,
        builder: (_) => CloseShiftDialogWidget(
          rows: rows,
          subtitle: subtitle,
          pendingBills: _pendingBills(preview).length,
          onViewOrders: () => viewOrders(_pendingBills(preview)),
          initial: entered,
          changed: changed,
          showClosingAmounts: showClosingAmounts,
          initialNotes: closingNotes,
        ),
      );
      if (result == null || !isCurrent()) return;
      if (result.openBillId case final String billId) {
        await controller.sales.openPendingOrder(billId);
        return;
      }
      final counts = result.counts;
      closingNotes = {
        for (final row in result.counts)
          shiftCountKey(row): row['note'] as String,
      };
      entered = {
        for (final row in counts)
          shiftCountKey(row): row['declared_minor'] as int,
      };
      final input = {
        'activity_revision': preview['activity_revision'],
        'counts': counts,
      };
      Json review;
      try {
        final requiresReview =
            !controller.storeOperations &&
            jsonRows(preview['counts'])
                .any((row) => row['expected_minor'] == null);
        review = detailsEnabled || requiresReview
            ? await controller.readShiftManagement({
                'kind': 'review',
                'id': id,
                'count': input,
              })
            : reviewRegisterShift(preview, input);
      } catch (error) {
        if (error is PosApiError && error.code == 'RECONCILIATION_CHANGED') {
          await controller.refreshRegister();
          changed = true;
          continue;
        }
        controller.showError(error);
        return;
      }
      if (!mounted) return;
      final pending = _pendingBills({...preview, ...review});
      final confirmed = await showResponsiveDialog<ShiftClosingInput>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CloseShiftDialogWidget(
          rows: jsonRows(review['counts']),
          subtitle: subtitle,
          pendingBills: pending.length,
          onViewOrders: () => viewOrders(pending),
          review: true,
          showClosingAmounts: showClosingAmounts,
          initialNotes: closingNotes,
        ),
      );
      if (!isCurrent() || confirmed == null) return;
      if (confirmed.openBillId case final String billId) {
        await controller.sales.openPendingOrder(billId);
        return;
      }
      closingNotes = {
        for (final row in confirmed.counts)
          shiftCountKey(row): row['note'] as String,
      };
      if (!confirmed.confirmed) {
        changed = false;
        continue;
      }
      if (controller.heldBills.any(
        (bill) =>
            bill.profileId == controller.installation.value?.profileId &&
            !pending.contains(bill.id),
      )) {
        changed = true;
        continue;
      }
      final saved = await controller.operation(
        ApiEndpoint.closeCashierShiftFor(id),
        {
          ...input,
          'counts': confirmed.counts,
          'acknowledged_pending_bill_ids': pending.toList(),
        },
      );
      if (!mounted) return;
      if (saved) {
        if (detailsEnabled) {
          await _previewClosedReport(id, day: false);
        }
        return;
      }
      if (!const {
        'RECONCILIATION_CHANGED',
        'SHIFT_PENDING_BILLS_CHANGED',
      }.contains(controller.message.value)) {
        return;
      }
      await controller.refreshRegister();
      changed = true;
    }
  }

  Future<void> _openCashDrawer() async {
    if (authorizingDrawer || controller.busy.value) return;
    final actor = controller.operator.value?.id;
    final setup = controller.installation.value;
    final shift = (controller.context['cashier_shift'] as Map?)?['id'];
    if (actor == null || setup == null || shift == null ||
        controller.context['read_only'] == true) {
      return;
    }
    setState(() => authorizingDrawer = true);
    try {
      final authorized = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AuthorizeActionDialog(
          service: LoginService(controller),
          title: 'open_cash_drawer',
        ),
      );
      if (!mounted || authorized != true ||
          controller.stage.value != RegisterStage.ready ||
          controller.operator.value?.accessRevoked != false ||
          controller.operator.value?.id != actor ||
          controller.installation.value != setup ||
          (controller.context['cashier_shift'] as Map?)?['id'] != shift ||
          controller.context['read_only'] == true) {
        return;
      }
      await controller.run(controller.sales.openCashDrawer);
    } finally {
      if (mounted) setState(() => authorizingDrawer = false);
    }
  }

  Future<void> _closeDay(String id) async {
    final operatorId = controller.operator.value?.id;
    final installation = controller.installation.value;
    final confirmed = await confirmWorkingDayClose(context);
    if (confirmed &&
        mounted &&
        controller.operator.value?.id == operatorId &&
        controller.installation.value == installation &&
        (controller.context['working_day'] as Map?)?['id'] == id) {
      await controller.operation(ApiEndpoint.closeWorkingDayFor(id), {});
    }
  }

  Future<void> _reviewDay(String id, {bool closeRequested = false}) async {
    final operatorId = controller.operator.value?.id;
    final installation = controller.installation.value;
    bool sameRegister() =>
        controller.operator.value?.id == operatorId &&
        controller.installation.value == installation;
    Json details = jsonObject(controller.context['working_day']);
    if (details['id'] != id) return;
    var incomplete = false;
    if (detailsEnabled) {
      try {
        final report = await controller
            .readShiftManagement({'kind': 'day', 'id': id})
            .timeout(const Duration(seconds: 6));
        details = {...details, ...report};
      } catch (_) {
        incomplete = true;
      }
    }
    if (!mounted || !sameRegister()) return;
    final data = controller.context;
    if ((data['working_day'] as Map?)?['id'] != id) return;
    final register = (data['profile'] as Map?)?['name'];
    final shifts = {
      for (final row in jsonRows(details['shifts'])) row['id']: row,
    };
    final active = data['cashier_shift'] as Map?;
    if (active != null) {
      shifts.putIfAbsent(
        active['id'],
        () => {...jsonObject(active), 'profile_name': register},
      );
    }
    final bills = {
      for (final row in jsonRows(details['open_bills'])) row['id']: row,
    };
    for (final bill in controller.heldBills.where(
      (bill) => bill.workingDayId == id,
    )) {
      bills.putIfAbsent(
        bill.id,
        () => {
          'id': bill.id,
          'profile_id': bill.profileId,
          'profile_name': register,
          ...shiftDayBillFields(bill),
        },
      );
    }
    final unsent =
        !controller.storeOperations &&
        (queue?.any((job) => job['working_day_id'] == id) ??
            controller.hasUnsentSales('working_day_id', id));
    final report = {
      ...details,
      'shifts': shifts.values.toList(),
      'open_bills': bills.values.toList(),
      if (unsent) 'pending_sync': true,
    };
    final unavailable = !controller.operatingCommandsAvailable;
    final disconnected =
        !controller.online.value &&
        (controller.paired.value || !controller.storeOperations);
    final availabilityHelp = !unavailable
        ? null
        : controller.commandPending.value
        ? 'shift_day_wait_for_action'
        : controller.storeAuthorityPending
        ? 'STORE_AUTHORITY_PENDING'
        : disconnected
        ? (controller.paired.value
              ? 'shift_day_reconnect_store'
              : 'shift_day_reconnect_internet')
        : 'shift_day_wait_for_action';
    final action = await ShiftDayReview(
      report,
      business,
      allowClose: controller.allowsAction('allow_close_working_day'),
      incomplete: incomplete,
      availabilityHelp: availabilityHelp,
      register: register?.toString(),
      unsent: unsent,
      onOpenBill: manager
          ? (context, row) => _viewDayBill(context, id, row, sameRegister)
          : null,
      onReports: manager
          ? () => showResponsiveDialog<void>(
              context: context,
              builder: (_) => ShiftReportDialog(
                controller,
                id,
                day: true,
                initialReport: report,
              ),
            )
          : null,
    ).show(context, closeRequested: closeRequested);
    if (!mounted || !sameRegister()) return;
    switch (action) {
      case ShiftDayReviewAction.close:
        if ((controller.context['working_day'] as Map?)?['id'] != id) return;
        final ok = await controller.operation(
          ApiEndpoint.closeWorkingDayFor(id),
          {},
        );
        if (!mounted || !sameRegister()) return;
        if (ok && manager && detailsEnabled) {
          await _previewClosedReport(id, day: true);
        } else if (!ok &&
            controller.message.value == 'WORKING_DAY_HAS_ACTIVITY') {
          await _reviewDay(id);
        }
      case ShiftDayReviewAction.checkAgain:
        await controller.refreshRegister();
        if (mounted && sameRegister()) await _reviewDay(id);
      case ShiftDayReviewAction.openQueue:
        _openQueue(all: true);
      case null:
        break;
    }
  }

  Future<void> _viewDayBill(
    BuildContext context,
    String dayId,
    Json row,
    bool Function() sameRegister,
  ) async {
    final operatorId = controller.operator.value?.id;
    final billId = row['id'];
    if (operatorId == null || billId is! String || !sameRegister()) return;
    final route = ModalRoute.of(context);
    final sales = controller.sales;
    (Json, DateTime)? bill;
    await controller.run(() async {
      final data = await controller
          .readWorkingDayBill(
            dayId,
            billId,
            profileId: row['profile_id'] as String?,
          )
          .timeout(const Duration(seconds: 10));
      final activity = DateTime.tryParse(
        (data['updated_at'] ?? data['created_at'])?.toString() ?? '',
      );
      if (activity == null) {
        throw const FormatException('sales_details_unavailable');
      }
      bill = (data, activity);
    });
    final loaded = bill;
    if (!mounted ||
        !context.mounted ||
        route?.isCurrent != true ||
        !sameRegister() ||
        loaded == null) {
      return;
    }
    final (data, activity) = loaded;
    final entry = SaleHistoryEntry(
      id: billId,
      status: switch (data['status']) {
        'submitted' => SaleHistoryStatus.submitted,
        'bill_requested' => SaleHistoryStatus.billRequested,
        _ => SaleHistoryStatus.hold,
      },
      activity: activity,
      currency: data['currency'] as String? ?? sales.currency,
      amount: data['total_minor'] as int? ?? 0,
      quantity: 0,
      data: data,
      table: (data['table_label'] ?? data['table_code']) as String?,
      operatorName: (data['operator_name'] ?? data['created_by_name']) as String?,
    );
    await showDetailDialog(
      context,
      (_) => SaleDetailDialogWidget(
        entry: entry,
        service: sales,
        operatorId: operatorId,
        timeZone: tz.getLocation(business['timezone'] as String? ?? 'UTC'),
        isCurrent: () => mounted && sameRegister(),
        afterChange: () {},
        readOnly: true,
      ),
    );
  }

  Future<void> _previewClosedReport(String id, {required bool day}) async {
    final setup = controller.installation.value;
    if (setup == null) return;
    try {
      final settings = await controller.database.reportSettings(setup.profileId);
      if ((day ? settings.day : settings.shift).autoPrintReports.isNotEmpty) {
        return;
      }
    } catch (_) {
      // Manual printing remains available if the device preference cannot load.
    }
    if (!mounted || controller.installation.value != setup) return;
    await showResponsiveDialog<void>(context: context,
        builder: (_) => ShiftReportDialog(controller, id, day: day));
  }

  Widget _sessionOverview(List<Widget> sessions) => SurfaceCard(
    padding: EdgeInsets.zero,
    child: LayoutBuilder(
      builder: (context, constraints) {
        if (sessions.length == 1) return sessions.single;
        if (constraints.maxWidth < 820) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [sessions.first, const Divider(height: 1), sessions.last],
          );
        }
        return Row(
          children: [
            Expanded(flex: 4, child: sessions.first),
            Expanded(
              flex: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: BorderDirectional(
                    start: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                child: sessions.last,
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _syncAttention(StoreOperatingEvent? head, String? error) {
    final conflict = queue?.where((job) => job['source'] == 'store' &&
        job['job_id'] == head?.commandId && isBillSyncConflict(job)).firstOrNull;
    return SurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Icon(
              Icons.sync_problem,
              color: Theme.of(context).colorScheme.error,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    'shift_sync_attention'.tr,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (error != null) Text(error.tr),
                  if (error == 'INVALID_DOCUMENT_RANGE') ...[
                    Text('shift_sync_document_range_help'.tr),
                    if (head != null)
                      TextButton.icon(
                        icon: const Icon(Icons.copy_outlined, size: 16),
                        label: Text('sync_review_copy'.tr),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: [
                            error,
                            head.kind,
                            head.resourceId,
                            head.commandId,
                          ].join('\n')));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('sync_review_copied'.tr)),
                            );
                          }
                        },
                      ),
                  ],
                  if (const {'WORKING_DAY_REQUIRED', 'CASHIER_SHIFT_REQUIRED', 'SALE_CONTEXT_CHANGED',
                    'POS_DATA_RESET', 'SALE_RESET'}.contains(error)) ...[
                    Text('local_reset_sync_help'.tr),
                    if (controller.canAccessSettings && !controller.paired.value)
                      TextButton(onPressed: controller.busy.value ? null :
                        () => showLocalTransactionReset(context, controller),
                        child: Text('local_reset_title'.tr)),
                  ],
                  if (head != null && head.status == 'attention')
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: controller.busy.value ||
                                  controller.workingDayAndShiftSyncing.value
                              ? null
                              : conflict == null ? controller.retryStoreSync :
                                () => showBillSyncReview(context, controller, conflict),
                          child: Text((conflict == null ? 'retry' : 'sync_review').tr),
                        ),
                        if (controller.canApproveStoreSync(head))
                          OutlinedButton(
                            onPressed: controller.busy.value ||
                                    controller.workingDayAndShiftSyncing.value
                                ? null
                                : () => _recover(head),
                            child: Text('approve_store_sync'.tr),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      );
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    if (controller.mobileOrderMode) {
      return Center(child: Text('device_mode_order_only'.tr));
    }
    final compact = MediaQuery.sizeOf(context).width < 600;
    final colors = Theme.of(context).colorScheme;
    final settings = controller.context;
    final day = settings['working_day'] as Json?;
    final shift = settings['cashier_shift'] as Json?;
    final dayId = day?['id'] as String?;
    final shiftId = shift?['id'] as String?;
    final hasDay = controller.config['working_day_enabled'] == true;
    final hasShift = controller.config['cashier_shift_enabled'] == true;
    final date =
        day?['business_date'] as String? ??
        shift?['business_date'] as String? ??
        settings['local_date'] as String?;
    final zone = business['timezone'] as String? ?? 'UTC';
    final store = controller.storeOperations;
    final paired = controller.paired.value;
    final online = controller.online.value;
    final commandPending = controller.commandPending.value;
    final connected = controller.operatingCommandsAvailable;
    final canOpen = controller.canOpenOperatingSession;
    final canStartDay = controller.allowsStartingWorkingDay;
    final shiftOpeningWarning = hasShift && shift == null
        ? controller.shiftOpeningPermissionMessage
        : null;
    final showCloseDay =
        shift == null && controller.allowsAction('allow_close_working_day');
    final shiftJobs = queue?.where(
      (job) => shiftId != null && job['shift_id'] == shiftId,
    );
    final unsent =
        !store &&
        shiftId != null &&
        (shiftJobs?.isNotEmpty ??
            controller.hasUnsentSales('shift_id', shiftId));
    final billCount = queue?.map((job) => job['bill_id']).toSet().length;
    final shiftCount = shiftJobs?.map((job) => job['bill_id']).toSet().length;
    final head = controller.storeSyncHead.value;
    final pending = store ? (sync?['pending'] as int?) : billCount;
    final syncError = store
        ? (head?.status == 'attention' ? head?.lastError : null) ??
              (sync?['error'] as String?)
        : queue
                  ?.where((job) => job['status'] == 'attention')
                  .firstOrNull?['last_error']
              as String?;
    final showSyncStatus = syncError != null || head != null || (pending ?? 0) > 0;
    final operator = controller.operator.value;
    final profile = controller.installation.value?.profileId;
    final summary =
        shiftId != null &&
            report?['id'] == shiftId &&
            reportOperator == operator?.id &&
            reportProfile == profile
        ? report
        : null;
    final totals = summary == null ? null : ShiftTotals(summary, business);
    final activeReport = summary == null
        ? null
        : {
            ...summary,
            if (unavailable) 'stale': true,
            if (unsent) 'pending_sync': true,
          };
    final reportNotes = activeReport == null
        ? const <String>[]
        : shiftSummaryNotes(activeReport);
    final register =
        (settings['profile'] as Map?)?['name']?.toString() ??
        'shift_register'.tr;
    final activeTab = tab == _ShiftTab.reports && !detailsEnabled
        ? _ShiftTab.current
        : tab;
    final reportTab = activeTab == _ShiftTab.reports;
    final syncingDayAndShift = controller.workingDayAndShiftSyncing.value;
    final showDayAndShiftSync =
        activeTab == _ShiftTab.current &&
        store &&
        !paired &&
        (head != null || syncingDayAndShift);
    String stamp(Object? value) =>
        shiftTimestamp(context, value, zone, businessDate: date);
    String openingDetail(String key, String value) =>
        compact ? value : '${key.tr} $value';

    final tabs = <ButtonSegment<_ShiftTab>>[
      ButtonSegment(
        value: _ShiftTab.current,
        label: Text((compact ? 'shift_current_short' : 'shift_current').tr),
        icon: const Icon(Icons.schedule),
      ),
      ButtonSegment(
        value: _ShiftTab.pending,
        label: Text(
          (compact ? 'shift_pending_short' : 'shift_pending_bills').tr,
        ),
        icon: Badge.count(
          count: billCount ?? 0,
          isLabelVisible: (billCount ?? 0) > 0,
          child: const Icon(Icons.outbox_outlined),
        ),
      ),
      if (detailsEnabled)
        ButtonSegment(
          value: _ShiftTab.reports,
          label: Text('shift_reports'.tr),
          icon: const Icon(Icons.bar_chart_rounded),
        ),
    ];
    void selectTab(_ShiftTab next) {
      if (next == _ShiftTab.pending) {
        _openQueue(all: (shiftCount ?? 0) == 0);
      } else {
        setState(() => tab = next);
      }
    }
    final viewShiftReport = shiftId == null || activeReport == null
        ? null
        : () => showResponsiveDialog<void>(
            context: context,
            builder: (_) => ShiftReportDialog(
              controller,
              shiftId,
              initialReport: activeReport,
            ),
          );

    final sessions = [
      if (hasDay)
        _SessionPane(
          label: 'working_day',
          value: shiftBusinessDate(context, date),
          icon: Icons.calendar_today_outlined,
          open: day != null,
          compact: compact,
          inlineAction: dayId != null && manager && !showCloseDay,
          actionWidthFraction: .5,
          details: [
            if (day != null) ...[
              if (day['document_number'] case final String number) number,
              if (!compact) ...[
                "${'shift_opened_by'.tr} ${shiftPerson(day, 'opened_by')}",
                "${'shift_opened_at'.tr} ${stamp(day['opened_at'])}",
              ],
            ] else if (!canStartDay)
              'shift_wait_for_day_operator'.tr,
          ],
          detailTooltip: compact && day != null
              ? "${'shift_opened_by'.tr} ${shiftPerson(day, 'opened_by')} · "
                    "${'shift_opened_at'.tr} ${stamp(day['opened_at'])}"
              : null,
          action: dayId == null && canStartDay
              ? RegisterButton(
                  'open_day',
                  icon: Icons.play_arrow_rounded,
                  onPressed: canOpen
                      ? () => openWorkingDayWithConfirmation(
                          context,
                          controller,
                        )
                      : null,
                )
              : dayId != null && (manager || showCloseDay)
              ? Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (manager)
                      if (compact)
                        IconButton(
                          onPressed: () => _reviewDay(dayId),
                          tooltip: 'shift_day_report'.tr,
                          icon: const Icon(Icons.receipt_long_outlined),
                          color: colors.primary,
                        )
                      else
                        TextButton(
                          onPressed: () => _reviewDay(dayId),
                          child: Text('report'.tr),
                        ),
                    if (showCloseDay)
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.error,
                          foregroundColor: colors.onError,
                        ),
                        onPressed: !connected
                            ? null
                            : manager
                            ? () => _reviewDay(dayId, closeRequested: true)
                            : () => _closeDay(dayId),
                        child: Text('close_working_day'.tr),
                      ),
                  ],
                )
              : null,
        ),
      if (hasShift)
        _SessionPane(
          label: 'cashier_shift',
          value: register,
          icon: Icons.point_of_sale_outlined,
          open: shift != null,
          compact: compact,
          details: [
            if (shift != null) ...[
              if (shift['document_number'] case final String number) number,
              openingDetail(
                'shift_opened_by',
                shiftPerson({...shift, ...?summary}, 'opened_by'),
              ),
              openingDetail('shift_opened_at', stamp(shift['opened_at'])),
              if (operator != null && operator.id != shift['opened_by'])
                "${'shift_signed_in'.tr} ${operator.displayName}",
              if (shift['note'] case final String note
                  when note.trim().isNotEmpty)
                "${'cart_note'.tr} · $note",
            ] else if (!compact && shiftOpeningWarning == null)
              'shift_start_hint'.tr,
          ],
          warning: unsent ? 'UNSYNCED_SHIFT_SALES'.tr : shiftOpeningWarning?.tr,
          onWarning: unsent ? () => _openQueue(all: false) : null,
          action: shiftId == null
              ? RegisterButton(
                  'open_shift',
                  icon: Icons.play_arrow_rounded,
                  onPressed: canOpen && shiftOpeningWarning == null
                      ? () => OpenShiftDialogWidget.open(context, controller)
                      : null,
                )
              : Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (viewShiftReport != null)
                      if (compact)
                        IconButton(
                          onPressed: viewShiftReport,
                          tooltip: 'shift_view_report'.tr,
                          icon: const Icon(Icons.receipt_long_outlined),
                          color: colors.primary,
                        )
                      else
                        TextButton.icon(
                          onPressed: viewShiftReport,
                          icon: const Icon(
                            Icons.receipt_long_outlined,
                            size: 17,
                          ),
                          label: Text('shift_view_report'.tr),
                        ),
                    if (controller.allowsAction('allow_close_cashier_shift'))
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: compact
                              ? Colors.amber.withValues(alpha: .18)
                              : Colors.amber.shade700,
                          foregroundColor: compact
                              ? colors.onSurface
                              : const Color(0xFF332600),
                        ),
                        onPressed: connected && !unsent
                            ? () => _closeShift(shiftId)
                            : null,
                        icon: const Icon(Icons.warning_amber_rounded, size: 18),
                        label: Text('close_shift'.tr),
                      ),
                  ],
                ),
        ),
    ];
    final cashActions = [
      if (shiftId != null)
        OutlinedButton.icon(
          onPressed: !controller.busy.value && !authorizingDrawer && settings['read_only'] != true
              ? _openCashDrawer
              : null,
          icon: const Icon(Icons.point_of_sale_outlined, size: 18),
          label: Text('open_cash_drawer'.tr),
        ),
      if (shiftId != null && floatTypes.isNotEmpty)
        for (final (kind, icon) in [
          ('cash_in', Icons.add_rounded),
          ('cash_out', Icons.remove_rounded),
        ])
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: kind == 'cash_in'
                  ? AppColors.success
                  : Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: canOpen ? () => _cashMovement(shiftId, kind) : null,
            icon: Icon(icon, size: 18),
            label: Text(kind.tr),
          ),
    ];

    final refreshAction = loading || controller.busy.value ? null : _refresh;
    final connectionLabel =
        (online
                ? (paired ? 'shift_store_connected' : 'shift_online')
                : (paired ? 'shift_store_disconnected' : 'shift_cloud_offline'))
            .tr;
    final connection = ShiftStatusPill(
      compact ? (online ? 'shift_online' : 'offline').tr : connectionLabel,
      online ? Icons.wifi : Icons.wifi_off,
      tone: online ? ShiftStatusTone.positive : ShiftStatusTone.warning,
    );
    final appBarActions = Wrap(
      spacing: compact ? 4 : 8,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (compact && (paired || !online))
          Tooltip(message: connectionLabel, child: connection)
        else
          connection,
        if (!reportTab)
          if (compact)
            IconButton(
              onPressed: refreshAction,
              tooltip: 'refresh'.tr,
              icon: const Icon(Icons.refresh),
            )
          else
            IconButton.outlined(
              onPressed: refreshAction,
              tooltip: 'refresh'.tr,
              icon: const Icon(Icons.refresh),
            ),
      ],
    );
    final body = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1480),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: compact
                  ? const EdgeInsets.fromLTRB(14, 8, 14, 4)
                  : const EdgeInsets.fromLTRB(20, 14, 20, 10),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 10,
                children: [
                  if (compact)
                    _MobileShiftTabs(
                      tabs: tabs,
                      selected: activeTab,
                      onSelected: selectTab,
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SegmentedButton<_ShiftTab>(
                        showSelectedIcon: false,
                        segments: tabs,
                        selected: {activeTab},
                        onSelectionChanged: (value) => selectTab(value.single),
                      ),
                    ),
                  if (showSyncStatus || commandPending || showDayAndShiftSync) Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (showDayAndShiftSync)
                        OutlinedButton.icon(
                          onPressed: syncingDayAndShift || controller.busy.value
                              ? null
                              : controller.syncWorkingDayAndShift,
                          icon: const Icon(Icons.cloud_upload_outlined),
                          label: Text(
                            (syncingDayAndShift
                                    ? 'shift_day_syncing'
                                    : 'shift_day_sync_now')
                                .tr,
                          ),
                        ),
                      if (showSyncStatus)
                        InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: (billCount ?? 0) > 0
                              ? () => _openQueue(all: true)
                              : null,
                          child: ShiftStatusPill(
                            syncError != null || head?.status == 'attention'
                                ? 'shift_sync_attention'.tr
                                : pending == null
                                ? 'shift_sync_waiting'.tr
                                : '$pending ${'shift_sync_pending'.tr}',
                            Icons.sync_rounded,
                            tone: ShiftStatusTone.warning,
                          ),
                        ),
                      if (commandPending)
                        ShiftStatusPill(
                          'SHIFT_COMMAND_PENDING'.tr,
                          Icons.hourglass_top,
                          tone: ShiftStatusTone.warning,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (!compact) const Divider(height: 1),
            if (!reportTab && loading)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: activeTab == _ShiftTab.pending
                  ? ShiftPendingBills(
                      jobs: queue,
                      failed: queueError,
                      online: online,
                      shiftId: shiftId,
                      allShifts: allShifts || shiftId == null,
                      currency: business['currency'] as String?,
                      timestamp: stamp,
                      onScopeChanged: (all) => setState(() => allShifts = all),
                      onReview: (job) => showBillSyncReview(context, controller, job),
                      onRefresh: () {
                        if (!paired && queueError) {
                          queueScope = null;
                          _bindQueue();
                        }
                        return _refresh();
                      },
                      onSend: (scope, bill) async {
                        try {
                          await controller.sendPendingBills(
                            shiftId: scope,
                            billId: bill,
                          );
                          await _readRemoteQueue();
                        } catch (error) {
                          controller.showError(error);
                        }
                      },
                      storeAttention:
                          head?.status == 'attention' ||
                              (store && syncError != null)
                          ? _syncAttention(head, syncError)
                          : null,
                    )
                  : reportTab
                  ? ShiftHistoryView(
                      controller,
                      key: ValueKey((profile, operator?.id)),
                    )
                  : MobilePullToRefresh(
                      onRefresh: _refresh,
                      child: ListView(
                        padding: compact
                            ? const EdgeInsets.fromLTRB(14, 8, 14, 20)
                            : const EdgeInsets.fromLTRB(20, 16, 20, 28),
                        children: [
                          if (paired && !store)
                            const RegisterNotice('USE_STORE_REGISTER'),
                          if (store &&
                              (syncError != null ||
                                  head?.status == 'attention')) ...[
                            _syncAttention(head, syncError),
                            const SizedBox(height: 12),
                          ],
                          if (sessions.isEmpty)
                            SurfaceCard(child: Text('shift_disabled'.tr))
                          else
                            _sessionOverview(sessions),
                          if (summary != null && totals != null) ...[
                            SizedBox(height: compact ? 12 : 16),
                            _PerformanceSummary(
                              totals: totals,
                              compact: compact,
                              updated: updatedAt == null
                                  ? null
                                  : stamp(updatedAt),
                              notes: reportNotes,
                            ),
                          ],
                          if (shiftId != null) ...[
                            SizedBox(height: compact ? 12 : 16),
                            if (unavailable && summary == null)
                              const RegisterNotice('SHIFT_DETAILS_UNAVAILABLE'),
                            shiftPanels([
                              ShiftCashActivity(
                                summary ?? const {},
                                currency:
                                    totals?.currency ??
                                    business['currency'] as String,
                                timezone: zone,
                                manager: manager,
                                loading: summary == null && !unavailable,
                                actions: cashActions,
                              ),
                              if (summary != null)
                                ShiftActivity(summary, business: business),
                            ], minWidth: 440),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
    return widget.layout?.call(body, trailing: appBarActions) ??
        Scaffold(appBar: AppBar(title: Text('shift'.tr), actions: [appBarActions]), body: body);
  });
}

class _MobileShiftTabs extends StatelessWidget {
  const _MobileShiftTabs({
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<ButtonSegment<_ShiftTab>> tabs;
  final _ShiftTab selected;
  final ValueChanged<_ShiftTab> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: IntrinsicHeight(
          child: Row(
            spacing: 4,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final tab in tabs)
                Expanded(
                  child: Semantics(
                    selected: tab.value == selected,
                    child: TextButton(
                      onPressed: () => onSelected(tab.value),
                      style: TextButton.styleFrom(
                        foregroundColor: tab.value == selected
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                        backgroundColor: tab.value == selected
                            ? colors.primaryContainer
                            : null,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 2,
                        children: [
                          IconTheme.merge(
                            data: const IconThemeData(size: 18),
                            child: tab.icon!,
                          ),
                          DefaultTextStyle.merge(
                            textAlign: TextAlign.center,
                            child: tab.label!,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionPane extends StatelessWidget {
  const _SessionPane({
    required this.label,
    required this.value,
    required this.icon,
    required this.open,
    required this.compact,
    required this.details,
    this.detailTooltip,
    this.warning,
    this.onWarning,
    this.action,
    this.inlineAction = false,
    this.actionWidthFraction = .38,
  });

  final String label, value;
  final IconData icon;
  final bool open, compact, inlineAction;
  final List<String> details;
  final String? detailTooltip;
  final String? warning;
  final VoidCallback? onWarning;
  final Widget? action;
  final double actionWidthFraction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glyph = Icon(
      icon,
      size: 17,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final title = Text(label.tr, style: theme.textTheme.labelLarge);
    final status = ShiftStatusPill(
      (open ? 'open' : 'closed').tr,
      open ? Icons.check_circle_outline : Icons.lock_outline,
      tone: open ? ShiftStatusTone.positive : ShiftStatusTone.neutral,
    );
    final heading = Wrap(
      alignment: compact ? WrapAlignment.spaceBetween : WrapAlignment.start,
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (compact)
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [glyph, title],
          )
        else ...[glyph, title],
        status,
      ],
    );
    Widget info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        if (compact)
          SizedBox(width: double.infinity, child: heading)
        else
          heading,
        Text(
          value,
          style: compact
              ? theme.textTheme.titleMedium
              : theme.textTheme.titleLarge,
        ),
        if (details.isNotEmpty)
          Text(
            details.join('  ·  '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        if (warning != null && onWarning != null)
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            onPressed: onWarning,
            icon: const Icon(Icons.outbox_outlined, size: 18),
            label: Text('${warning!}  ›'),
          )
        else if (warning != null)
          Text(
            warning!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
      ],
    );
    if (detailTooltip != null) {
      info = Tooltip(message: detailTooltip, child: info);
    }
    return Padding(
      padding: compact
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
          : const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: LayoutBuilder(
        builder: (_, constraints) {
          if (action == null) return info;
          if (compact
              ? !inlineAction || constraints.maxWidth < 240
              : constraints.maxWidth < 390) {
            return Column(
              crossAxisAlignment: compact
                  ? CrossAxisAlignment.stretch
                  : CrossAxisAlignment.start,
              spacing: compact ? 4 : 8,
              children: [
                info,
                if (compact)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: action!,
                  )
                else
                  action!,
              ],
            );
          }
          return Row(
            spacing: 12,
            children: [
              Expanded(child: info),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth *
                      (compact ? .34 : actionWidthFraction),
                ),
                child: action!,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PerformanceSummary extends StatelessWidget {
  const _PerformanceSummary({
    required this.totals,
    required this.compact,
    required this.updated,
    required this.notes,
  });

  final ShiftTotals totals;
  final bool compact;
  final String? updated;
  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metricWidth = compact
        ? 128 * MediaQuery.textScalerOf(context).scale(24) / 24
        : 160.0;
    final metrics = [
      (
        'shift_net_sales',
        totals.amount(totals.netSales),
        Icons.trending_up_rounded,
      ),
      (
        'shift_paid_bills',
        totals.paidBills.toString(),
        Icons.receipt_long_outlined,
      ),
      (
        compact ? 'shift_average_bill_short' : 'shift_average_bill',
        totals.amount(totals.averageBill),
        Icons.calculate_outlined,
      ),
      if (totals.refunds != null)
        ('shift_refunds', totals.amount(totals.refunds), Icons.undo_rounded),
    ];
    final heading = Text(
      (compact ? 'shift_summary' : 'shift_performance').tr,
      style: theme.textTheme.titleMedium,
    );
    final updatedLabel = updated == null
        ? null
        : "${'shift_updated'.tr} $updated · ${totals.currency}";
    return SurfaceCard(
      padding: EdgeInsets.all(compact ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (compact && updatedLabel != null)
            Tooltip(message: updatedLabel, child: heading)
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                if (updatedLabel != null)
                  Text(
                    updatedLabel,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          if (notes.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final note in notes)
                  ShiftStatusPill(
                    note.tr,
                    Icons.info_outline_rounded,
                    tone: ShiftStatusTone.warning,
                  ),
              ],
            ),
          shiftPanels([
            for (final (label, amount, icon) in metrics)
              ShiftMetric(
                label,
                amount,
                icon: compact && label != 'shift_net_sales' ? null : icon,
                emphasized: label == 'shift_net_sales',
                embedded: true,
                compact: compact,
              ),
          ], minWidth: metricWidth),
        ],
      ),
    );
  }
}

class _CashMovementDialog extends StatefulWidget {
  const _CashMovementDialog(
    this.kind,
    this.options, {
    required this.bottomSheet,
  });

  final String kind;
  final List<_CountRow> options;
  final bool bottomSheet;

  @override
  State<_CashMovementDialog> createState() => _CashMovementDialogState();
}

class _CashMovementDialogState extends State<_CashMovementDialog> {
  final amount = TextEditingController();
  final reason = TextEditingController();
  int selected = 0;
  String? reasonCode;
  String? error;

  List<String> get reasons => [
    if (widget.kind == 'cash_in') 'add_change',
    if (widget.kind == 'cash_out') ...['safe_drop', 'petty_cash'],
    'correction',
    'other',
  ];

  @override
  void dispose() {
    amount.dispose();
    reason.dispose();
    super.dispose();
  }

  void _save() {
    final entry = widget.options[selected];
    final minor = parseAmount(amount.text, entry.currency);
    if (minor == null || minor <= 0) {
      setState(() => error = 'INVALID_AMOUNT');
      return;
    }
    final code = reasonCode;
    final note = reason.text.trim();
    if (code == null || (code == 'other' && note.isEmpty)) {
      setState(() => error = 'CASH_MOVEMENT_REASON');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'kind': widget.kind,
      'payment_type_id': entry.id,
      'currency': entry.currency,
      'amount_minor': minor,
      'reason': note.isEmpty ? code : note,
      'reason_code': code,
    });
  }

  @override
  Widget build(BuildContext context) => ResponsiveFormDialog(
    title: Text(widget.kind.tr),
    fullScreen: false,
    bottomSheet: widget.bottomSheet,
    scrollable: true,
    content: SizedBox(
      width: 390,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          RegisterNotice(error),
          AppSelectionField<int>(
            initialValue: selected,
            decoration: InputDecoration(labelText: 'payment_type'.tr),
            items: [
              for (final (index, row) in widget.options.indexed)
                DropdownMenuItem(
                  value: index,
                  child: Text('${row.name} · ${row.currency}'),
                ),
            ],
            onChanged: (value) => setState(() => selected = value!),
          ),
          AppTextField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'amount'.tr),
          ),
          AppSelectionField<String>(
            initialValue: reasonCode,
            decoration: InputDecoration(labelText: 'reason'.tr),
            items: [
              for (final code in reasons)
                DropdownMenuItem(
                  value: code,
                  child: Text('shift_reason_$code'.tr),
                ),
            ],
            onChanged: (value) => setState(() => reasonCode = value),
          ),
          AppTextField(
            controller: reason,
            maxLength: 500,
            decoration: InputDecoration(
              labelText:
                  (reasonCode == 'other'
                          ? 'shift_required_note'
                          : 'shift_optional_note')
                      .tr,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('back'.tr),
      ),
      RegisterButton('save', onPressed: _save),
    ],
  );
}

typedef _CountRow = ({String id, String name, String currency, bool cash});
