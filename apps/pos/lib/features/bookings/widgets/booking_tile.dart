import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../booking_model.dart';

class BookingStatus extends StatelessWidget {
  const BookingStatus(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final foreground = switch (status) {
      'requested' => dark ? const Color(0xFFFFC56D) : const Color(0xFF8A5000),
      'confirmed' => dark ? const Color(0xFF81D8AF) : const Color(0xFF176B49),
      'checked_in' => dark ? const Color(0xFF9BC5FF) : const Color(0xFF2459AB),
      'checked_out' => dark ? const Color(0xFFD1B6F4) : const Color(0xFF69459B),
      'no_show' || 'cancelled' => colors.onErrorContainer,
      _ => colors.onSurfaceVariant,
    };
    final background = switch (status) {
      'no_show' || 'cancelled' => colors.errorContainer,
      _ => Color.alphaBlend(foreground.withValues(alpha: .12), colors.surface),
    };
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: background,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          'bk_$status'.tr,
          style: theme.textTheme.labelMedium?.copyWith(
            color: foreground,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class BookingTile extends StatelessWidget {
  const BookingTile({
    super.key,
    required this.booking,
    required this.card,
    required this.onTap,
    this.showSeating = true,
  });
  final Booking booking;
  final bool card, showSeating;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guest = booking.name.isEmpty ? 'bk_guest'.tr : booking.name;
    final phone = booking.phone;
    final phoneLine = phone.isEmpty ? null : _BookingPhone(phone);
    final party = 'bk_party_size'.trParams({'count': '${booking.data['pax']}'});
    final tables = booking.tables;
    final seating = showSeating
        ? '$party · ${tables.isEmpty ? 'bk_unassigned'.tr : tables.join(', ')}'
        : party;
    final schedule = '${booking.dateLabel} · ${booking.time}';
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(card ? 16 : 12),
          child: card
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.event_outlined, size: 20),
                        const Spacer(),
                        BookingStatus(booking.status),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      guest,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    ?phoneLine,
                    Text(schedule, style: theme.textTheme.bodyMedium),
                    const Divider(height: 22),
                    Text(seating, style: theme.textTheme.bodySmall),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(guest, style: theme.textTheme.titleSmall),
                          ?phoneLine,
                          const SizedBox(height: 3),
                          Text(schedule, style: theme.textTheme.bodyMedium),
                          Text(
                            seating,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    BookingStatus(booking.status),
                    const Icon(Icons.chevron_right, size: 18),
                  ],
                ),
        ),
      ),
    );
  }
}

class _BookingPhone extends StatelessWidget {
  const _BookingPhone(this.number);

  final String number;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Icon(Icons.phone_outlined, size: 14, color: color),
        Flexible(
          child: Text(
            number,
            semanticsLabel: "${'bk_phone'.tr} $number",
            textDirection: TextDirection.ltr,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
