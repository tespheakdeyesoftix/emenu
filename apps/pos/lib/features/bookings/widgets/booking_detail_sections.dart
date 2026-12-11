import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/seating_labels.dart';
import '../../../shared/surface_card.dart';
import '../booking_controller.dart';
import '../booking_model.dart';
import 'booking_seating_picker.dart';
import 'booking_tile.dart';
import 'booking_unassign_dialog.dart';

class BookingOverviewCard extends StatelessWidget {
  const BookingOverviewCard({super.key, required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guest = booking.name.isEmpty ? 'bk_no_guest_name'.tr : booking.name;
    final phone = booking.phone;
    return SurfaceCard(
      color: theme.colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              BookingStatus(booking.status),
              SelectableText(booking.id, style: theme.textTheme.bodySmall),
            ],
          ),
          Text(guest, style: theme.textTheme.headlineSmall),
          if (phone.isNotEmpty)
            _BookingCallButton(key: ValueKey(phone), phone: phone),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              Text('${booking.dateLabel} · ${booking.time}'),
              Text(
                'bk_party_size'.trParams({
                  'count': '${booking.data['pax'] ?? '—'}',
                }),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BookingCallButton extends StatefulWidget {
  const _BookingCallButton({super.key, required this.phone});

  final String phone;

  @override
  State<_BookingCallButton> createState() => _BookingCallButtonState();
}

class _BookingCallButtonState extends State<_BookingCallButton> {
  bool _opening = false;
  bool _unavailable = false;

  Future<void> _openPhoneApp() async {
    setState(() => _opening = true);
    final number = widget.phone.replaceAll(RegExp(r'[\s()-]'), '');
    var opened = false;
    try {
      opened = await launchUrl(
        Uri(scheme: 'tel', path: number),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // Some registers have no app registered to handle phone links.
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      _unavailable = !opened;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Tooltip(
        message: 'bk_call_phone'.trParams({'number': widget.phone}),
        child: TextButton.icon(
          onPressed: _opening ? null : _openPhoneApp,
          icon: const Icon(Icons.phone_outlined),
          label: Text(widget.phone, textDirection: TextDirection.ltr),
        ),
      ),
      if (_unavailable)
        Semantics(
          liveRegion: true,
          child: Text(
            'bk_call_unavailable'.tr,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ],
  );
}

class BookingSeatingSection extends StatelessWidget {
  const BookingSeatingSection({
    super.key,
    required this.booking,
    required this.controller,
  });

  final Booking booking;
  final BookingController controller;

  @override
  Widget build(BuildContext context) => Obx(() {
    final offline = controller.apiUnavailable.value;
    return BookingDetailSection(
      title: 'bk_seating',
      icon: Icons.table_restaurant_outlined,
      children: [
        BookingFields([
          ('bk_primary_table', booking.primaryTableLabel ?? 'bk_unassigned'.tr),
          (
            'bk_additional_tables',
            booking.additionalTableLabels.isEmpty
                ? context.seatingText('bk_no_additional')
                : booking.additionalTableLabels.join(', '),
          ),
        ]),
        if (booking.data['tableConflict'] == true)
          Text(
            context.seatingText('bk_table_conflict'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (offline) ...[
          Text('bk_online_required'.tr),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => controller.loadDetail(booking.id),
              icon: const Icon(Icons.refresh, size: 18),
              label: Text('bk_reload_booking'.tr),
            ),
          ),
        ] else if (booking.canAssignTables && controller.service.write != null)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () =>
                    BookingSeatingPicker.open(context, controller, booking),
                icon: const Icon(Icons.table_restaurant_outlined, size: 18),
                label: Text(
                  context.seatingText(booking.primaryTableId == null
                      ? 'bk_assign'
                      : 'bk_change_tables'),
                ),
              ),
              if (booking.primaryTableId != null)
                TextButton(
                  onPressed: () =>
                      BookingUnassignDialog.open(context, controller, booking),
                  child: Text(context.seatingText('bk_unassign_tables')),
                ),
            ],
          ),
        if (controller.seatingRestrictionMessage(booking.seatingRestriction)
            case final message?)
          Text(message),
        if (booking.seatingRestriction == null &&
            booking.data['checkinPending'] == true)
          Text('bk_seating_checkin_pending'.tr),
      ],
    );
  });
}

class BookingDetailSection extends StatelessWidget {
  const BookingDetailSection({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.expandable = false,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final bool expandable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Text(context.seatingText(title), style: theme.textTheme.titleMedium);
    final sectionIcon = Icon(
      icon,
      size: 19,
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (expandable) {
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      );
      return Card.outlined(
        margin: EdgeInsets.zero,
        color: theme.colorScheme.surface,
        clipBehavior: Clip.antiAlias,
        shape: shape,
        child: ExpansionTile(
          key: PageStorageKey(title),
          leading: sectionIcon,
          title: heading,
          shape: const Border(),
          collapsedShape: const Border(),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: children,
            ),
          ],
        ),
      );
    }
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              sectionIcon,
              const SizedBox(width: 8),
              Expanded(child: heading),
            ],
          ),
          ...children,
        ],
      ),
    );
  }
}

class BookingFields extends StatelessWidget {
  const BookingFields(this.fields, {super.key, this.singleColumn = false});

  final List<(String, String)> fields;
  final bool singleColumn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, bounds) => Wrap(
        spacing: 16,
        runSpacing: 12,
        children: [
          for (final (label, value) in fields)
            SizedBox(
              width: singleColumn || bounds.maxWidth < 460
                  ? bounds.maxWidth
                  : (bounds.maxWidth - 16) / 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    context.seatingText(label),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(value.isEmpty ? 'bk_not_provided'.tr : value),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String bookingTimestamp(Booking booking, String key) {
  final text = booking.text(key);
  final hasZone = RegExp(r'(?:[zZ]|[+-]\d{2}:?\d{2})$').hasMatch(text);
  final value = DateTime.tryParse(hasZone ? text : '${text}Z');
  if (value == null) return 'bk_not_recorded'.tr;
  final zone = booking.text('timezone');
  final local = zone.isEmpty ? value.toLocal() : _bookingLocalTime(value, zone);
  String digits(int value, [int width = 2]) => '$value'.padLeft(width, '0');
  return '${digits(local.day)}/${digits(local.month)}/${digits(local.year, 4)}'
      ' · ${digits(local.hour)}:${digits(local.minute)}';
}

DateTime _bookingLocalTime(DateTime value, String zone) {
  try {
    return tz.TZDateTime.from(value, tz.getLocation(zone));
  } on tz.LocationNotFoundException {
    return value.toLocal();
  }
}
