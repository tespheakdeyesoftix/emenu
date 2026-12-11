import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'therapist_colors.dart';

class TherapistBoardSummary extends StatelessWidget {
  const TherapistBoardSummary({
    super.key,
    required this.total,
    required this.available,
    required this.assigned,
    required this.absentOrDayOff,
  });

  final int total, available, assigned;
  final int? absentOrDayOff;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final metrics = [
      ('therapist_roster', total, Icons.groups_outlined, colors.primary),
      (
        'therapist_available',
        available,
        Icons.check_circle_outline,
        therapistAvailableColor(theme),
      ),
      (
        'therapist_assigned',
        assigned,
        Icons.assignment_ind_outlined,
        therapistAssignedColor(theme),
      ),
      if (absentOrDayOff case final count?)
        (
          'therapist_absent_or_day_off',
          count,
          Icons.person_off_outlined,
          colors.error,
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final vertical =
            constraints.maxWidth < 300 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        final tiles = [
          for (final (label, value, icon, accent) in metrics)
            Card.outlined(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        if (constraints.maxWidth >= 430)
                          Icon(icon, color: accent, size: 18),
                        Flexible(
                          child: Text(
                            '$value',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      label.tr,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ];
        Widget row(Iterable<Widget> items) => IntrinsicHeight(
          child: Row(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final tile in items) Expanded(child: tile)],
          ),
        );
        if (!vertical &&
            (absentOrDayOff == null || constraints.maxWidth >= 480)) {
          return row(tiles);
        }
        return Column(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: vertical ? tiles : [row(tiles.take(2)), row(tiles.skip(2))],
        );
      },
    );
  }
}
