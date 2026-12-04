import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/currency_format.dart';
import '../online_order_model.dart';

String onlineMoney(num value, String currency) =>
    CurrencyFormatting.current.format(value, currency);
String _displayDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/'
    '${date.year.toString().padLeft(4, '0')}';

String onlineDate(String value) {
  final date = DateTime.tryParse(value);
  return date == null ? value : _displayDate(date);
}

Color onlineStatusColor(BuildContext context, String status) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (status) {
    'submitted' => dark ? const Color(0xFFFFC56D) : const Color(0xFF9A5A00),
    'accepted' => dark ? const Color(0xFF81D8AF) : const Color(0xFF176B49),
    'completed' => dark ? const Color(0xFF9BC5FF) : const Color(0xFF2459AB),
    'cancelled' ||
    'rejected' => dark ? const Color(0xFFFFA9B7) : const Color(0xFFAA3042),
    _ => Theme.of(context).colorScheme.onSurfaceVariant,
  };
}

String onlineTime(BuildContext context, OnlineOrder order, String? zone) {
  final utc = order.submittedAt;
  if (utc == null) return onlineDate(order.date);
  DateTime local = utc.toLocal();
  if (zone != null) {
    try {
      local = tz.TZDateTime.from(utc, tz.getLocation(zone));
    } catch (_) {}
  }
  final time = MaterialLocalizations.of(context)
      .formatTimeOfDay(TimeOfDay.fromDateTime(local));
  return '${_displayDate(local)} · $time';
}

String onlineTimeAgo(DateTime submittedAt, DateTime now) {
  final elapsed = now.difference(submittedAt);
  if (elapsed.inMinutes < 1) return 'online_just_now'.tr;
  final (unit, count) = switch (elapsed) {
    Duration(inDays: >= 365) => ('year', elapsed.inDays ~/ 365),
    Duration(inDays: >= 30) => ('month', elapsed.inDays ~/ 30),
    Duration(inDays: >= 1) => ('day', elapsed.inDays),
    Duration(inHours: >= 1) => ('hour', elapsed.inHours),
    _ => ('minute', elapsed.inMinutes),
  };
  return 'online_$unit${count == 1 ? '' : 's'}_ago'.trParams({
    'count': '$count',
  });
}

class OnlineOrderTimestamp extends StatefulWidget {
  const OnlineOrderTimestamp(this.order, {super.key, this.zone});
  final OnlineOrder order;
  final String? zone;

  @override
  State<OnlineOrderTimestamp> createState() => _OnlineOrderTimestampState();
}

class _OnlineOrderTimestampState extends State<OnlineOrderTimestamp> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(onlineTime(context, widget.order, widget.zone)),
      if (widget.order.submittedAt case final DateTime submittedAt) ...[
        const SizedBox(height: 2),
        Text(
          onlineTimeAgo(submittedAt, DateTime.now()),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    ],
  );
}

class OnlineOrderStatus extends StatelessWidget {
  const OnlineOrderStatus(this.status, {super.key, this.prominent = false});
  final String status;
  final bool prominent;
  @override
  Widget build(BuildContext context) {
    final color = onlineStatusColor(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: prominent ? .18 : .12),
        border: prominent
            ? Border.all(color: color.withValues(alpha: .45))
            : null,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (prominent)
            Icon(
              switch (status) {
                'accepted' => Icons.check_circle_outline,
                'rejected' || 'cancelled' => Icons.cancel_outlined,
                _ => Icons.schedule,
              },
              color: color,
              size: 16,
            ),
          Text(
            'online_$status'.tr,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
