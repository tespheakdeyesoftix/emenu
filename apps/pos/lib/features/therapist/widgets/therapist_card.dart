import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../therapist_model.dart';
import 'therapist_assignment_preview.dart';
import 'therapist_colors.dart';
import 'therapist_daily_summary.dart';
import 'therapist_identity.dart';

class TherapistCard extends StatelessWidget {
  const TherapistCard({
    super.key,
    required this.therapist,
    required this.photo,
    required this.onViewDetails,
    required this.onViewAssignments,
  });

  final Therapist therapist;
  final Future<Uint8List?>? photo;
  final VoidCallback onViewDetails;
  final VoidCallback onViewAssignments;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = therapist.assigned
        ? therapistAssignedColor(theme)
        : therapistAvailableColor(theme);
    final colors = theme.colorScheme;
    final assignment = therapist.assignments.firstOrNull;
    final assigned = assignment != null;
    final surface = assigned
        ? Color.alphaBlend(accent.withValues(alpha: .04), colors.surface)
        : colors.surfaceContainerLowest;
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: surface,
      elevation: 1.5,
      shadowColor: colors.shadow.withValues(alpha: .16),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: Color.alphaBlend(
            (assigned ? accent : colors.outline).withValues(
              alpha: assigned ? .45 : .38,
            ),
            surface,
          ),
        ),
      ),
      child: InkWell(
        onTap: onViewDetails,
        child: Stack(
          children: [
            if (assigned)
              PositionedDirectional(
                start: 0,
                top: 0,
                bottom: 0,
                width: 4,
                child: ColoredBox(color: accent),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: TherapistIdentity(
                          therapist: therapist,
                          photo: photo,
                          accent: accent,
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            Icons.chevron_right_rounded,
                            color: colors.onSurfaceVariant,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (assignment != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TherapistAssignmentPreview(
                        assignment: assignment,
                        additionalCount: therapist.assignments.length - 1,
                        onView: onViewAssignments,
                      ),
                    ),
                  // Align the metrics on the last row when cards have different content.
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TherapistDailySummary(therapist: therapist),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
