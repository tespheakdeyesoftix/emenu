import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../shared/seating_labels.dart';
import '../../core/pos_api.dart' show jsonObject;
import '../../core/register_operating.dart' show registerLocalDate;
import '../../shared/empty_state_widget.dart';
import '../../ui/shift_pending_bills.dart';
import '../../ui/shift_reports_view.dart' show shiftTimestamp;
import '../bookings/booking_model.dart';
import '../bookings/widgets/booking_detail_widget.dart';
import '../online_orders/online_order_controller.dart';
import '../online_orders/online_order_model.dart';
import '../online_orders/widgets/online_order_status.dart'
    show onlineMoney, onlineTime, onlineTimeAgo;
import '../sale_list/sale_list_controller.dart';
import '../sales/sale/sale_history_entry.dart';
import '../shifts/widgets/bill_sync_review_dialog.dart';
import 'arrival_notifications.dart';
import 'notification_controller.dart';
import 'recent_activity.dart';

Future<void> showNotifications(BuildContext context) async {
  final controller = Get.find<NotificationController>();
  final actor = controller.register.operator.value?.id;
  final profile = controller.register.installation.value?.profileId;
  final business = controller.register.installation.value?.businessId;
  final compact = MediaQuery.sizeOf(context).width < 800;
  unawaited(controller.refreshNotifications());
  final selection = compact
      ? await Navigator.of(context).push<Object>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) =>
                NotificationScreen(controller: controller, fullscreen: true),
          ),
        )
      : await showDialog<Object>(
          context: context,
          builder: (_) => Dialog(
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 720,
              height: MediaQuery.sizeOf(context).height * .85,
              child: NotificationScreen(controller: controller),
            ),
          ),
        );
  if (!context.mounted ||
      controller.isClosed ||
      actor != controller.register.operator.value?.id ||
      profile != controller.register.installation.value?.profileId ||
      business != controller.register.installation.value?.businessId) {
    return;
  }
  switch (selection) {
    case OnlineOrder order when controller.register.canShowOnlineOrders:
      await Get.find<OnlineOrderController>().showDetail(context, order);
    case Booking booking when controller.register.posFeatureEnabled('booking'):
      await BookingDetailWidget.openById(
        context,
        controller.bookings,
        booking.id,
      );
    case RecentActivity activity:
      await _openRecentActivity(context, controller, activity);
  }
}

Future<void> _openRecentActivity(
  BuildContext context,
  NotificationController notifications,
  RecentActivity activity,
) async {
  final register = notifications.register;
  final actor = register.operator.value?.id;
  final setup = register.installation.value;
  if (actor == null ||
      setup == null ||
      setup.businessId != activity.businessId ||
      setup.profileId != activity.profileId) {
    return;
  }
  final controller = Get.find<SaleListController>();
  final service = controller.service;
  service.start();
  try {
    await service.refresh();
    if (!context.mounted ||
        register.operator.value?.id != actor ||
        register.installation.value?.profileId != activity.profileId ||
        register.installation.value?.businessId != activity.businessId) {
      return;
    }

    var entry = service.rows
        .where((row) => row.id == activity.saleId)
        .firstOrNull;
    final scope = service.scope;
    if (entry == null && scope != null) {
      final local = await register.database.watchSalesHistory(scope).first;
      entry = buildSalesHistory(
        local,
        const [],
        scope,
        storeOperations: register.storeOperations,
        businessDate: (time) => registerLocalDate(register.context, time),
      ).where((row) => row.id == activity.saleId).firstOrNull;
      if (entry == null) {
        final sale = await register.readSalesHistory(
          actor,
          saleId: activity.saleId,
        );
        entry = buildSalesHistory(
          local,
          [sale],
          scope,
          storeOperations: register.storeOperations,
          businessDate: (time) => registerLocalDate(register.context, time),
        ).where((row) => row.id == activity.saleId).firstOrNull;
      }
    }
    if (!context.mounted ||
        register.operator.value?.id != actor ||
        register.installation.value?.profileId != activity.profileId ||
        register.installation.value?.businessId != activity.businessId) {
      return;
    }
    if (entry == null) {
      throw const FormatException('notification_sale_unavailable');
    }
    final business = jsonObject(register.context['business']);
    final zone = tz.getLocation(business['timezone'] as String? ?? 'UTC');
    await controller.open(context, entry, zone);
  } catch (error) {
    if (context.mounted &&
        register.operator.value?.id == actor &&
        register.installation.value?.profileId == activity.profileId &&
        register.installation.value?.businessId == activity.businessId) {
      register.showError(error);
    }
  }
}

enum _NotificationCategory {
  recentActivities,
  onlineOrders,
  unsyncedSales,
  arrivals,
}

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({
    super.key,
    required this.controller,
    this.fullscreen = false,
  });
  final NotificationController controller;
  final bool fullscreen;

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  _NotificationCategory? _selected;
  int _arrivalRefresh = 0;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.fullscreen ? const BackButton() : null,
        title: Obx(
          () => Text('${'online_notifications'.tr} (${controller.count})'),
        ),
        actions: [
          IconButton(
            tooltip: 'refresh'.tr,
            onPressed: () {
              setState(() => _arrivalRefresh++);
              unawaited(controller.refreshNotifications());
            },
            icon: const Icon(Icons.refresh),
          ),
          Obx(
            () => controller.recentActivities.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'notification_clear_recent_activities'.tr,
                    onPressed: () => _confirmClearRecentActivities(context),
                    icon: const Icon(Icons.delete_sweep_outlined),
                  ),
          ),
          if (!widget.fullscreen)
            IconButton(
              tooltip: 'close'.tr,
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Obx(() {
          final orders = controller.orders;
          final unsynced = controller.unsyncedCount;
          final arrivals = controller.arrivalCount;
          final tabs = [
            (
              _NotificationCategory.recentActivities,
              Icons.history,
              'notification_recent_activities',
              controller.recentActivities.length,
            ),
            if (orders.isNotEmpty)
              (
                _NotificationCategory.onlineOrders,
                Icons.shopping_bag_outlined,
                'online_orders',
                orders.length,
              ),
            if (unsynced > 0)
              (
                _NotificationCategory.unsyncedSales,
                Icons.cloud_upload_outlined,
                'notification_unsynced',
                unsynced,
              ),
            if (arrivals > 0)
              (
                _NotificationCategory.arrivals,
                Icons.event_available_outlined,
                'notification_arrival_booking',
                arrivals,
              ),
          ];
          final selected = tabs.any((tab) => tab.$1 == _selected)
              ? _selected
              : tabs.firstOrNull?.$1;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (tabs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (category, icon, label, count) in tabs)
                        ChoiceChip(
                          avatar: Icon(icon, size: 18),
                          label: Text('${label.tr} ($count)'),
                          selected: selected == category,
                          showCheckmark: false,
                          onSelected: (_) =>
                              setState(() => _selected = category),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: switch (selected) {
                  _NotificationCategory.recentActivities => _recentActivities(
                    controller.recentActivities,
                  ),
                  _NotificationCategory.onlineOrders => _onlineOrders(orders),
                  _NotificationCategory.unsyncedSales => _unsyncedSales(
                    context,
                  ),
                  _NotificationCategory.arrivals => ArrivalNotifications(
                    key: ValueKey((
                      controller.register.installation.value?.profileId,
                      controller.register.operator.value?.id,
                      arrivals,
                      _arrivalRefresh,
                    )),
                    service: controller.bookings.service,
                  ),
                  null => _empty(),
                },
              ),
            ],
          );
        }),
      ),
    );
  }

  Future<void> _confirmClearRecentActivities(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('notification_clear_recent_activities_title'.tr),
        content: Text('notification_clear_recent_activities_message'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('notification_clear_recent_activities'.tr),
          ),
        ],
      ),
    );
    if (!context.mounted || confirmed != true) return;
    await widget.controller.clearRecentActivities();
  }

  Widget _recentActivities(List<RecentActivity> activities) {
    final controller = widget.controller;
    if (controller.recentActivityError.value case final error?) {
      return EmptyStateWidget(
        icon: Icons.cloud_off_outlined,
        title: error.tr,
        action: TextButton(
          onPressed: controller.refreshRecentActivities,
          child: Text('retry'.tr),
        ),
      );
    }
    if (activities.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.history,
        title: 'notification_recent_empty'.tr,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      itemCount: activities.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final activity = activities[index];
        final title = switch (activity.type) {
          RecentActivityType.submitOrder => 'notification_activity_submit',
          RecentActivityType.createOrder =>
            'notification_activity_create_order',
          RecentActivityType.updateOrder =>
            'notification_activity_update_order',
          RecentActivityType.requestBill =>
            'notification_activity_request_bill',
          RecentActivityType.closeBill => 'notification_activity_close_bill',
        };
        final details = [
          '${'notification_activity_sale'.tr} #${activity.displaySaleNumber}',
          if (activity.table != null)
            '${context.seatingText('notification_activity_table')}: ${activity.table}',
          '${'notification_activity_user'.tr}: ${activity.operatorName}',
        ].join('\n');
        return Card.outlined(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            leading: Icon(switch (activity.type) {
              RecentActivityType.submitOrder ||
              RecentActivityType.createOrder => Icons.send_outlined,
              RecentActivityType.updateOrder => Icons.edit_outlined,
              RecentActivityType.requestBill => Icons.print_outlined,
              RecentActivityType.closeBill => Icons.payments_outlined,
            }),
            title: Text(title.tr),
            subtitle: Text(details),
            trailing: Text(
              onlineTimeAgo(activity.occurredAt, DateTime.now()),
              textAlign: TextAlign.end,
            ),
            onTap: () => Navigator.pop(context, activity),
          ),
        );
      },
    );
  }

  Widget _empty() {
    final controller = widget.controller;
    final orders = controller.onlineOrders;
    final onlineEnabled = controller.register.canShowOnlineOrders;
    final error = controller.unavailable.value
        ? 'queue_unavailable'.tr
        : onlineEnabled
        ? orders.error.value
        : null;
    if (controller.loading.value || (onlineEnabled && orders.loading.value)) {
      return const Center(child: CircularProgressIndicator());
    }
    return EmptyStateWidget(
      icon: Icons.notifications_none,
      title: error ?? 'notification_empty'.tr,
    );
  }

  Widget _message(String message) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );

  Widget _unsyncedSales(BuildContext context) {
    final controller = widget.controller;
    final register = controller.register;
    final failures = controller.failedCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.actionError.value case final error?) _message(error),
        if (failures > 0)
          _message('notification_sync_failed'.trParams({'count': '$failures'})),
        if (controller.loading.value)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ShiftPendingBills(
            jobs: controller.jobs.toList(),
            failed: controller.unavailable.value,
            online: register.online.value,
            shiftId: null,
            allShifts: true,
            currency: register.sales.currency,
            timestamp: (value) => shiftTimestamp(
              context,
              value,
              register.sales.business['timezone'] as String? ?? 'UTC',
            ),
            onScopeChanged: (_) {},
            onReview: (job) => showBillSyncReview(context, register, job),
            onSend: controller.send,
            onRefresh: controller.refreshQueue,
          ),
        ),
      ],
    );
  }

  Widget _onlineOrders(List<OnlineOrder> orders) {
    final controller = widget.controller;
    final timezone = controller.onlineOrderTimezone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.onlineOrders.error.value case final error?)
          _message(error),
        if (controller.onlineOrders.loading.value)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            itemCount: orders.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final order = orders[index];
              return Card.outlined(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: const Icon(Icons.shopping_bag_outlined),
                  title: Text(
                    '#${order.number} · ${context.seatingText('online_table')} ${order.table}',
                  ),
                  subtitle: Text(
                    '${onlineTime(context, order, timezone)}\n'
                    '${order.quantity} ${'online_items'.tr} · ${onlineMoney(order.total, order.currency)}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(context, order),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
