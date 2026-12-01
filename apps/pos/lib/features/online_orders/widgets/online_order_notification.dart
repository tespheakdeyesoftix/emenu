import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../online_order_service.dart';
import '../online_order_model.dart';

class OnlineOrderNotification extends StatelessWidget {
  const OnlineOrderNotification({
    super.key,
    required this.service,
    required this.onOpen,
    required this.child,
    this.enabled = true,
  });
  final OnlineOrderService service;
  final ValueChanged<OnlineOrder> onOpen;
  final Widget child;
  final bool enabled;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      Positioned(
        bottom: 16,
        right: 16,
        left: MediaQuery.sizeOf(context).width < 500 ? 16 : null,
        child: Obx(() {
          final order = service.notification.value;
          if (!enabled || order == null) return const SizedBox.shrink();
          return Semantics(
            liveRegion: true,
            child: SizedBox(
              width: 400,
              child: Material(
                elevation: 10,
                color: Theme.of(context).colorScheme.inverseSurface,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    service.notification.value = null;
                    onOpen(order);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Icon(
                              Icons.notifications_active_outlined,
                              color: Theme.of(context)
                                  .colorScheme
                                  .inversePrimary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DefaultTextStyle(
                                style: Theme.of(context).textTheme.bodyMedium!
                                    .copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onInverseSurface,
                                      height: 1.6,
                                    ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'online_new_order'.tr,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '#${order.number} · ${order.quantity} ${'online_items'.tr}',
                                    ),
                                    Text(
                                      'online_tap_review'.tr,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () =>
                                  service.notification.value = null,
                              tooltip: 'close'.tr,
                              icon: Icon(
                                Icons.close,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onInverseSurface,
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TweenAnimationBuilder<double>(
                        key: ObjectKey(order),
                        tween: Tween(begin: 1, end: 0),
                        duration: OnlineOrderService.notificationDuration,
                        onEnd: () {
                          if (identical(service.notification.value, order)) {
                            service.notification.value = null;
                          }
                        },
                        builder: (context, remaining, _) =>
                            LinearProgressIndicator(
                              key: const ValueKey(
                                'online-notification-countdown',
                              ),
                              value: remaining,
                              minHeight: 4,
                              color: Theme.of(context)
                                  .colorScheme
                                  .inversePrimary,
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .onInverseSurface
                                  .withValues(alpha: .15),
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    ],
  );
}
