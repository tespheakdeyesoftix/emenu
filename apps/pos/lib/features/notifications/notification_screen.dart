import 'dart:async';

import 'package:flutter/material.dart';
import '../shifts/widgets/bill_sync_review_dialog.dart';
import 'package:get/get.dart';

import '../../ui/shift_pending_bills.dart';
import '../../ui/shift_reports_view.dart' show shiftTimestamp;
import '../online_orders/online_order_controller.dart';
import '../online_orders/online_order_model.dart';
import '../online_orders/widgets/online_order_status.dart';
import 'notification_controller.dart';

Future<void> showNotifications(BuildContext context) async {
  final controller = Get.find<NotificationController>();
  final actor = controller.register.operator.value?.id;
  final profile = controller.register.installation.value?.profileId;
  final compact = MediaQuery.sizeOf(context).width < 800;
  unawaited(controller.refreshNotifications());
  final order = compact
      ? await Navigator.of(context).push<OnlineOrder>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) =>
                NotificationScreen(controller: controller, fullscreen: true),
          ),
        )
      : await showDialog<OnlineOrder>(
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
  if (order != null &&
      context.mounted &&
      !controller.isClosed &&
      actor == controller.register.operator.value?.id &&
      profile == controller.register.installation.value?.profileId &&
      controller.register.config['accept_online_order'] == true) {
    await Get.find<OnlineOrderController>().showDetail(context, order);
  }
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
  bool? sales;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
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
            onPressed: controller.refreshNotifications,
            icon: const Icon(Icons.refresh),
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
          final showOnline =
              controller.register.config['accept_online_order'] == true;
          final showSales =
              !showOnline ||
              (sales ?? (orders.isEmpty && controller.unsyncedCount > 0));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (showOnline)
                      ChoiceChip(
                        avatar: const Icon(
                          Icons.shopping_bag_outlined,
                          size: 18,
                        ),
                        label: Text('${'online_orders'.tr} (${orders.length})'),
                        selected: !showSales,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => sales = false),
                      ),
                    ChoiceChip(
                      avatar: const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: Text(
                        '${'notification_unsynced'.tr} (${controller.unsyncedCount})',
                      ),
                      selected: showSales,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => sales = true),
                    ),
                  ],
                ),
              ),
              if (controller.actionError.value case final String error)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    error,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              if (showSales && controller.failedCount > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 4,
                  ),
                  child: Text(
                    'notification_sync_failed'.trParams({
                      'count': '${controller.failedCount}',
                    }),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              if (controller.onlineOrders.error.value case final String error
                  when !showSales)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 4,
                  ),
                  child: Text(
                    error,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              if (showSales
                  ? controller.loading.value
                  : controller.onlineOrders.loading.value)
                const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: showSales
                    ? ShiftPendingBills(
                        jobs: controller.jobs.toList(),
                        failed: controller.unavailable.value,
                        online: controller.register.online.value,
                        shiftId: null,
                        allShifts: true,
                        currency: controller.register.sales.currency,
                        timestamp: (value) => shiftTimestamp(
                          context,
                          value,
                          controller.register.sales.business['timezone']
                                  as String? ??
                              'UTC',
                        ),
                        onScopeChanged: (_) {},
                        onReview: (job) => showBillSyncReview(context, controller.register, job),
                        onSend: controller.send,
                        onRefresh: controller.refreshQueue,
                      )
                    : orders.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.notifications_none,
                              size: 48,
                              color: theme.colorScheme.outline,
                            ),
                            const SizedBox(height: 12),
                            if (controller.onlineOrders.error.value == null)
                              Text(
                                (controller.onlineOrders.loading.value
                                        ? 'online_loading'
                                        : 'notification_no_orders')
                                    .tr,
                              ),
                          ],
                        ),
                      )
                    : ListView.separated(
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
                                '#${order.number} · ${'online_table'.tr} ${order.table}',
                              ),
                              subtitle: Text(
                                '${onlineTime(context, order, controller.register.sales.business['timezone'] as String?)}\n'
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
        }),
      ),
    );
  }
}
