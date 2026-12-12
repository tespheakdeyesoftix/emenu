import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/detail_dialog.dart';
import '../therapist_model.dart';
import 'therapist_assignment_tile.dart';

class TherapistAssignmentsDialog extends StatelessWidget {
  const TherapistAssignmentsDialog({
    super.key,
    required this.therapist,
    required this.canOpenBill,
    required this.bottomSheet,
  });

  final Therapist therapist;
  final bool Function(TherapistAssignment assignment) canOpenBill;
  final bool bottomSheet;

  @override
  Widget build(BuildContext context) => ResponsiveFormDialog(
    title: Text(therapist.name),
    bottomSheet: bottomSheet,
    scrollable: true,
    constraints: const BoxConstraints(maxWidth: 480),
    content: SizedBox(
      width: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text(
            'therapist_assignments_on_open_bills'.tr,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          for (final assignment in therapist.assignments)
            TherapistAssignmentTile(
              assignment: assignment,
              openBillLabel: canOpenBill(assignment)
                  ? 'therapist_open_bill'.tr
                  : null,
              onAction: (action) =>
                  Navigator.of(context)
                      .pop((assignment: assignment, action: action)),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text('close'.tr),
      ),
    ],
  );
}
