import 'package:flutter/material.dart';

import '../therapist_model.dart';
import 'therapist_assignment_details.dart';

class TherapistAssignmentTile extends StatelessWidget {
  const TherapistAssignmentTile({
    super.key,
    required this.assignment,
    this.action,
  });

  final TherapistAssignment assignment;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final details = therapistAssignmentDetails(assignment, showBill: true);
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
                ],
              ),
            ),
            if (action != null)
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: action,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
