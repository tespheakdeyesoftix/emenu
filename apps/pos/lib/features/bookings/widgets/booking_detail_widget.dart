import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart' show displayDiscountPercent;
import '../../../shared/empty_state_widget.dart';
import '../booking_controller.dart';
import '../booking_model.dart';
import 'booking_check_in_dialog.dart';
import 'booking_detail_sections.dart';

class BookingDetailWidget extends StatelessWidget {
  const BookingDetailWidget({
    super.key,
    required this.controller,
    required this.id,
  });
  final BookingController controller;
  final String id;

  Future<void> _checkIn(BuildContext context, Booking booking) async {
    final route = ModalRoute.of(context);
    final opened = await BookingCheckInDialog.open(
      context,
      controller,
      booking,
    );
    if (!opened || route?.isActive != true) return;
    route!.navigator?.removeRoute(route);
  }

  static Future<void> open(BuildContext context, WidgetBuilder builder) async {
    if (MediaQuery.sizeOf(context).width < 600) {
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => FractionallySizedBox(
          heightFactor: .88,
          child: Builder(builder: builder),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 620,
            height: 700,
            child: Builder(builder: builder),
          ),
        ),
      );
    }
  }

  static Future<void> openById(
    BuildContext context,
    BookingController controller,
    String id,
  ) async {
    unawaited(controller.loadDetail(id));
    try {
      await open(
        context,
        (_) => BookingDetailWidget(controller: controller, id: id),
      );
    } finally {
      if (!controller.isClosed) controller.resetDetail();
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'bk_detail'.tr,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              CloseButton(onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: Obx(() {
            final error = controller.detailError.value;
            final booking = controller.detail.value;
            if (error != null) {
              return EmptyStateWidget(
                icon: Icons.event_busy_outlined,
                title: error,
                action: TextButton(
                  onPressed: () => controller.loadDetail(id),
                  child: Text('retry'.tr),
                ),
              );
            }
            if (booking == null || booking.id != id) {
              return const Center(child: CircularProgressIndicator());
            }
            return _BookingDetails(booking, controller);
          }),
        ),
        Obx(() {
          final booking = controller.detail.value;
          if (booking == null ||
              booking.id != id ||
              !booking.canCheckIn ||
              controller.detailError.value != null ||
              controller.apiUnavailable.value) {
            return const SizedBox.shrink();
          }
          final hasTable = booking.primaryTableId != null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: FilledButton.icon(
                  onPressed: hasTable ? () => _checkIn(context, booking) : null,
                  icon: const Icon(Icons.login),
                  label: Text(
                    context.seatingText(hasTable ? 'bk_checkin' : 'bk_checkin_assign_primary'),
                  ),
                ),
              ),
            ],
          );
        }),
      ],
    ),
  );
}

class _BookingDetails extends StatelessWidget {
  const _BookingDetails(this.booking, this.controller);
  final Booking booking;
  final BookingController controller;

  @override
  Widget build(BuildContext context) {
    final preference = booking.text('preference');
    final preferenceLabel =
        const {'indoor', 'outdoor', 'private-room'}.contains(preference)
        ? 'bk_$preference'.tr
        : preference;
    final source = switch (booking.text('source')) {
      'guest' => 'bk_guest'.tr,
      'staff' => 'bk_staff'.tr,
      final name => name,
    };
    final children = <Widget>[
      BookingOverviewCard(booking: booking),
      BookingSeatingSection(booking: booking, controller: controller),
      BookingDetailSection(
        title: 'bk_guest_details',
        icon: Icons.person_outline,
        expandable: true,
        children: [
          BookingFields([
            ('bk_guest_name', booking.name),
            ('bk_phone', booking.phone),
          ]),
        ],
      ),
      BookingDetailSection(
        title: 'bk_visit_details',
        icon: Icons.event_outlined,
        expandable: true,
        children: [
          BookingFields([
            ('bk_arrival', '${booking.dateLabel} · ${booking.time}'),
            (
              'bk_departure',
              booking.text('estimateAt').isEmpty
                  ? 'bk_no_estimate'.tr
                  : bookingTimestamp(booking, 'estimateAt'),
            ),
            (
              'bk_adults',
              '${booking.data['adults'] ?? booking.data['pax'] ?? ''}',
            ),
            ('bk_children', '${booking.data['children'] ?? 0}'),
            ('bk_branch', booking.text('branchName')),
            if (booking.text('checkedInAt').isNotEmpty)
              ('bk_checked_in', bookingTimestamp(booking, 'checkedInAt')),
            if (booking.text('checkedOutAt').isNotEmpty)
              ('bk_checked_out', bookingTimestamp(booking, 'checkedOutAt')),
          ]),
        ],
      ),
      BookingDetailSection(
        title: 'bk_requests',
        icon: Icons.notes_outlined,
        expandable: true,
        children: [
          BookingFields([
            (
              'bk_preference',
              [
                preferenceLabel,
                booking.text('preferenceText'),
              ].where((text) => text.isNotEmpty).join(' · '),
            ),
            ('bk_guest_note', booking.text('note')),
            ('bk_staff_note', booking.text('internalNote')),
          ], singleColumn: true),
        ],
      ),
      BookingDetailSection(
        title: 'bk_preorder',
        icon: Icons.restaurant_menu,
        expandable: true,
        children: [
          if (booking.quote.isEmpty)
            Text('bk_no_preorder'.tr)
          else
            for (final (index, item) in booking.quote.indexed) ...[
              if (index > 0) const Divider(height: 1),
              _QuoteItem(item),
            ],
        ],
      ),
      BookingDetailSection(
        title: 'bk_record',
        icon: Icons.info_outline,
        children: [
          BookingFields([
            ('bk_recorded', bookingTimestamp(booking, 'createdAt')),
            ('bk_source', source),
            if (booking.text('saleId').isNotEmpty)
              ('bk_pos_sale', booking.text('saleId')),
            if (booking.text('termsAcceptedAt').isNotEmpty)
              (
                'bk_terms_accepted',
                bookingTimestamp(booking, 'termsAcceptedAt'),
              ),
          ]),
          if (booking.text('termsText').isNotEmpty)
            Text(booking.text('termsText')),
        ],
      ),
    ];
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemBuilder: (context, index) => children[index],
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemCount: children.length,
    );
  }
}

class _QuoteItem extends StatelessWidget {
  const _QuoteItem(this.item);
  final Json item;
  @override
  Widget build(BuildContext context) {
    final currency = item['currency'] as String;
    String amount(num minor) {
      if (currency == 'KHR' && minor.remainder(1) != 0) {
        return const CurrencyFormatting(precision: {'KHR': 2})
            .format(minor, currency);
      }
      return minor.toInt().toMinorCurrency(currency);
    }

    final options = [
      if ((item['portionName'] as String? ?? '').isNotEmpty)
        item['portionName'],
      ...jsonRows(item['modifiers']).map((m) => m['name']),
      if ((item['note'] as String? ?? '').isNotEmpty) item['note'],
    ];
    final fixed = item['discountMinor'] as num? ?? 0;
    final bps = item['discountBps'] as num? ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${item['quantity']} × ${item['productName']}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (options.isNotEmpty) Text(options.join(' · ')),
        Text(
          item['isFree'] == true
              ? 'bk_free'.tr
              : 'bk_unit_price'.trParams({
                  'price': amount(item['unitPrice'] as num),
                }),
        ),
        if (fixed > 0 || bps > 0)
          Text(
            'bk_discount'.trParams({
              'discount': fixed > 0
                  ? amount(fixed)
                  : displayDiscountPercent(bps.toInt()),
            }),
          ),
      ],
    );
  }
}
