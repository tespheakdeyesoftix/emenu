import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/currency_format.dart';
import '../therapist_model.dart';
import 'therapist_colors.dart';
import 'therapist_formatters.dart';

class TherapistDailySummary extends StatelessWidget {
  const TherapistDailySummary({super.key, required this.therapist});

  final Therapist therapist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final earnings = therapist.earnedToday ?? const <String, int>{};
    final minutes = therapist.servedMinutesToday;
    final amountStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w800,
      color: earnings.values.any((amount) => amount > 0)
          ? therapistAvailableColor(theme)
          : colors.onSurface,
      letterSpacing: -.45,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(
              flex: 10,
              child: _DailyMetric(
                label: 'therapist_commission_earned'.tr,
                value: Wrap(
                  spacing: 8,
                  children: [
                    if (earnings.isEmpty) Text('—', style: amountStyle),
                    for (final entry in earnings.entries)
                      Text(
                        entry.value.toMinorCurrency(entry.key),
                        style: amountStyle,
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 4,
              child: _DailyMetric(
                label: 'therapist_served_label'.tr,
                value: Text('${therapist.completedToday}'),
              ),
            ),
            Expanded(
              flex: 7,
              child: _DailyMetric(
                label: 'therapist_time_label'.tr,
                value: Text(
                  minutes == null ? '—' : therapistServiceDuration(minutes),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyMetric extends StatelessWidget {
  const _DailyMetric({required this.label, required this.value});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        DefaultTextStyle.merge(
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          child: value,
        ),
      ],
    );
  }
}
