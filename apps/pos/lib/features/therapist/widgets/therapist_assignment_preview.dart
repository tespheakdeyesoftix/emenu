import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../therapist_model.dart';
import 'therapist_assignment_details.dart';
import 'therapist_colors.dart';
import 'therapist_service_progress.dart';

class TherapistAssignmentPreview extends StatelessWidget {
  const TherapistAssignmentPreview({
    super.key,
    required this.assignment,
    required this.additionalCount,
    required this.onView,
  });

  final TherapistAssignment assignment;
  final int additionalCount;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detailStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final details = therapistAssignmentDetails(assignment);
    final accent = therapistAssignedColor(theme);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: .06),
          theme.colorScheme.surface,
        ),
        border: Border.all(color: accent.withValues(alpha: .20)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(9, 5, 3, 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 6,
              children: [
                Icon(Icons.spa_outlined, size: 18, color: accent),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        assignment.service,
                        style: theme.textTheme.titleSmall,
                      ),
                      if (details.isNotEmpty) Text(details, style: detailStyle),
                      if (additionalCount > 0)
                        Text(
                          'therapist_more_assignments'.trParams({
                            'count': '$additionalCount',
                          }),
                          style: detailStyle,
                        ),
                    ],
                  ),
                ),
                Flexible(
                  flex: 2,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: onView,
                      style: TextButton.styleFrom(
                        foregroundColor: accent,
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                      ),
                      child: Text(
                        'therapist_view_assignments'.tr,
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (assignment.inService)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(9, 2, 9, 7),
                child: TherapistServiceProgress(timing: assignment.timing!),
              ),
          ],
        ),
      ),
    );
  }
}
