import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/currency_format.dart';
import '../../sales/sale/employee_commission.dart';
import '../therapist_commission_history.dart';
import 'therapist_colors.dart';
import 'therapist_formatters.dart';

class TherapistCommissionCard extends StatelessWidget {
  const TherapistCommissionCard({super.key, required this.entry});

  final TherapistCommissionEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = entry.type == CommissionRateType.standard
        ? therapistAvailableColor(theme)
        : therapistAssignedColor(theme);
    final duration = entry.durationMinutes ?? entry.serviceDurationMinutes;
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(entry.service, style: theme.textTheme.titleSmall),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            therapistCommissionTypeLabel(entry.type),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        duration == null
                            ? 'therapist_duration_unavailable'.tr
                            : therapistServiceDuration(duration),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Flexible(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  entry.earnedMinor.toMinorCurrency(entry.currency),
                  textAlign: TextAlign.end,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: therapistAvailableColor(theme),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
