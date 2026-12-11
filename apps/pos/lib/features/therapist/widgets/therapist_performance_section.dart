import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../therapist_commission_history.dart';
import '../therapist_model.dart';
import 'therapist_colors.dart';
import 'therapist_formatters.dart';

class TherapistPerformanceSection extends StatelessWidget {
  const TherapistPerformanceSection({
    super.key,
    required this.therapist,
    required this.performance,
  });

  final Therapist therapist;
  final TherapistCommissionPerformance? performance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = therapistAvailableColor(theme);
    final minutes = performance?.minutes ?? therapist.servedMinutesToday;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text('therapist_performance'.tr, style: theme.textTheme.titleMedium),
        Row(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Card.outlined(
                margin: EdgeInsets.zero,
                child: _Metric(
                  label: 'therapist_services_provided'.tr,
                  value: '${performance?.services ?? therapist.completedToday}',
                ),
              ),
            ),
            Expanded(
              child: Card.outlined(
                margin: EdgeInsets.zero,
                child: _Metric(
                  label: 'therapist_service_hours'.tr,
                  value: minutes == null
                      ? '—'
                      : therapistServiceDuration(minutes),
                ),
              ),
            ),
          ],
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              accent.withValues(alpha: .08),
              theme.colorScheme.surface,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Metric(
                label: 'therapist_total_commission'.tr,
                value: therapistCommissionAmounts(
                  performance?.total ?? therapist.earnedToday,
                ),
                accent: accent,
              ),
              if (performance case final totals?) ...[
                const Divider(height: 1, indent: 12, endIndent: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _Metric(
                        label: 'therapist_standard_commission'.tr,
                        value: therapistCommissionAmounts(totals.standard),
                        compact: true,
                      ),
                    ),
                    Expanded(
                      child: _Metric(
                        label: 'therapist_ot_commission'.tr,
                        value: therapistCommissionAmounts(totals.overtime),
                        compact: true,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.accent,
    this.compact = false,
  });

  final String label, value;
  final Color? accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = compact
        ? theme.textTheme.titleMedium
        : theme.textTheme.headlineSmall;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: amount?.copyWith(color: accent, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
