import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../therapist_model.dart';
import 'therapist_board_summary.dart';
import 'therapist_filter_chips.dart';

class TherapistBoardHeader extends StatelessWidget {
  const TherapistBoardHeader({
    super.key,
    required this.board,
    required this.failed,
    required this.filter,
    required this.onFilterChanged,
  });

  final TherapistBoard board;
  final bool failed;
  final TherapistFilter filter;
  final ValueChanged<TherapistFilter> onFilterChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final roster = board.therapists;
    final assigned = roster.where((therapist) => therapist.assigned).length;
    final available = roster.length - assigned;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        TherapistBoardSummary(
          total: roster.length,
          available: available,
          assigned: assigned,
          absentOrDayOff: failed ? null : board.absentOrDayOffToday,
        ),
        TherapistFilterChips(
          therapists: roster,
          selected: filter,
          onSelected: onFilterChanged,
        ),
        if (failed)
          Text(
            'therapist_showing_previous'.tr,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
          ),
      ],
    );
  }
}
