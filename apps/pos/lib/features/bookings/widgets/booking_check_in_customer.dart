import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../shared/surface_card.dart';
import '../booking_model.dart';

class BookingCheckInCustomer extends StatelessWidget {
  const BookingCheckInCustomer({
    super.key,
    required this.booking,
    required this.matches,
    required this.selectedId,
    required this.enabled,
    required this.onSelect,
    this.onCreate,
  });

  final Booking booking;
  final List<Json> matches;
  final String? selectedId;
  final bool enabled;
  final ValueChanged<String?> onSelect;
  final VoidCallback? onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Text('bk_checkin_customer'.tr, style: theme.textTheme.titleMedium),
          _ContactLine(
            icon: Icons.person_outline,
            label: 'customer_name'.tr,
            value: booking.name.isEmpty ? 'bk_no_guest_name'.tr : booking.name,
          ),
          _ContactLine(
            icon: Icons.phone_outlined,
            label: 'customer_phone'.tr,
            value: booking.phone.isEmpty ? 'bk_not_provided'.tr : booking.phone,
          ),
          if (matches.isNotEmpty) ...[
            const Divider(height: 1),
            if (selectedId == null) Text('bk_checkin_select_customer'.tr),
            RadioGroup<String>(
              groupValue: selectedId,
              onChanged: onSelect,
              child: Column(
                children: [
                  for (final customer in matches)
                    Material(
                      type: MaterialType.transparency,
                      child: RadioListTile<String>(
                        enabled: enabled,
                        contentPadding: EdgeInsets.zero,
                        value: customer['id'] as String,
                        title: Text(customer['name'] as String),
                        subtitle: _matchContact(customer),
                      ),
                    ),
                ],
              ),
            ),
          ] else ...[
            Text(
              'bk_checkin_create_customer'.tr,
              style: theme.textTheme.bodySmall,
            ),
            if (onCreate != null)
              OutlinedButton.icon(
                onPressed: enabled ? onCreate : null,
                icon: const Icon(Icons.person_add_outlined),
                label: Text('add_customer'.tr),
              ),
          ],
        ],
      ),
    );
  }

  Widget? _matchContact(Json customer) {
    final contact = [
      customer['phone'] ?? customer['phone_number'],
      customer['email'],
    ].whereType<String>().where((value) => value.isNotEmpty).join('\n');
    return contact.isEmpty ? null : Text(contact);
  }
}

class _ContactLine extends StatelessWidget {
  const _ContactLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Tooltip(message: label, child: Icon(icon, size: 18)),
      Expanded(child: Text(value)),
    ],
  );
}
