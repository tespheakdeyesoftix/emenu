import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../booking_model.dart';
import 'booking_tile.dart';

class BookingSaleReference extends StatelessWidget {
  const BookingSaleReference({
    super.key,
    required this.bookingId,
    required this.booking,
    required this.loadSale,
  });

  final String? bookingId;
  final Object? booking;
  final Future<Json>? loadSale;

  @override
  Widget build(BuildContext context) {
    if (booking is Map) return _reference(context, jsonObject(booking));
    if (bookingId == null) return const SizedBox.shrink();
    if (loadSale == null) return _reference(context, const {});
    return FutureBuilder<Json>(
      future: loadSale,
      builder: (context, result) {
        final details = result.data?['booking'];
        return _reference(
          context,
          details is Map ? jsonObject(details) : const {},
        );
      },
    );
  }

  Widget _reference(BuildContext context, Json details) {
    final reference = (details['id'] ?? bookingId) as String?;
    if (reference == null) return const SizedBox.shrink();
    final date = details['arrival_date'] as String?;
    final time = details['arrival_time'] as String?;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${'bk_sale_booking'.tr} $reference',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (details['status'] case final String status) BookingStatus(status),
          if (date != null && date.length == 10)
            Text([bookingDateLabel(date), ?time].join(' · ')),
        ],
      ),
    );
  }
}
