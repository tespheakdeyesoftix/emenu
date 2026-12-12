import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../therapist_model.dart';
import 'therapist_assignment_details.dart';
import 'therapist_service_progress.dart';

class TherapistAssignmentTile extends StatelessWidget {
  const TherapistAssignmentTile({
    super.key,
    required this.assignment,
    required this.onAction,
    this.openBillLabel,
  });

  final TherapistAssignment assignment;
  final ValueChanged<TherapistAssignmentAction> onAction;
  final String? openBillLabel;

  @override
  Widget build(BuildContext context) {
    final details = therapistAssignmentDetails(assignment, showBill: true);
    final billLabel = openBillLabel;
    final actions = [
      if (assignment.canStart)
        FilledButton.tonal(
          onPressed: () => onAction(TherapistAssignmentAction.start),
          child: Text('therapist_start_service'.tr),
        ),
      if (assignment.canFinish)
        FilledButton.tonal(
          onPressed: () => onAction(TherapistAssignmentAction.finish),
          child: Text('therapist_finish_service'.tr),
        ),
      if (billLabel != null)
        TextButton(
          onPressed: () => onAction(TherapistAssignmentAction.openBill),
          child: Text(billLabel),
        ),
    ];
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    assignment.service,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (details.isNotEmpty) Text(details),
                  if (assignment.inService)
                    TherapistServiceProgress(timing: assignment.timing!),
                  if (assignment.timing?.completedAt != null)
                    Text('therapist_service_finished'.tr),
                ],
              ),
            ),
            if (actions.isNotEmpty)
              Flexible(
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: actions,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
