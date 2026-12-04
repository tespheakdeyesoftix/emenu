import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/empty_state_widget.dart';
import '../bookings/booking_model.dart';
import '../bookings/booking_service.dart';
import '../bookings/widgets/booking_tile.dart';

class ArrivalNotifications extends StatefulWidget {
  const ArrivalNotifications({super.key, required this.service});

  final BookingService service;

  @override
  State<ArrivalNotifications> createState() => _ArrivalNotificationsState();
}

class _ArrivalNotificationsState extends State<ArrivalNotifications> {
  final _arrivals = <String, Booking>{};
  int _nextPage = 1;
  String? _day;
  bool _loading = false;
  bool _hasMore = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      var page = await widget.service.arrivals(
        page: _nextPage,
        search: '',
        todayOnly: true,
      );
      if (!mounted) return;
      if (_day != null && _day != page.today) {
        page = await widget.service.arrivals(
          page: 1,
          search: '',
          todayOnly: true,
        );
        if (!mounted) return;
        _arrivals.clear();
        _nextPage = 1;
      }
      _day = page.today;
      _nextPage++;
      _hasMore = page.hasMore && page.bookings.lastOrNull?.day == page.today;
      _arrivals.addEntries(
        page.bookings
            .where(
              (booking) =>
                  booking.day == page.today &&
                  (booking.status == 'requested' ||
                      booking.status == 'confirmed'),
            )
            .map((booking) => MapEntry(booking.id, booking)),
      );
    } catch (_) {
      if (mounted) _failed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_arrivals.isEmpty && !_hasMore) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      return EmptyStateWidget(
        icon: _failed
            ? Icons.cloud_off_outlined
            : Icons.event_available_outlined,
        title:
            (_failed
                    ? 'notification_arrivals_unavailable'
                    : 'notification_no_arrivals')
                .tr,
        action: _failed
            ? TextButton(onPressed: _load, child: Text('retry'.tr))
            : null,
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        for (final booking in _arrivals.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: BookingTile(
              key: ValueKey(booking.id),
              booking: booking,
              card: false,
              onTap: () => Navigator.pop(context, booking),
            ),
          ),
        if (_hasMore)
          Center(
            child: _loading
                ? const CircularProgressIndicator()
                : OutlinedButton(
                    onPressed: _load,
                    child: Text((_failed ? 'retry' : 'bk_more').tr),
                  ),
          ),
      ],
    );
  }
}
