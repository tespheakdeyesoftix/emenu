import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/empty_state_widget.dart';

enum TherapistRosterStatus { loading, unavailable, empty, noMatches }

class TherapistRosterState extends StatelessWidget {
  const TherapistRosterState({super.key, required this.status, this.onRetry});

  final TherapistRosterStatus status;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => switch (status) {
    TherapistRosterStatus.loading => const Center(
      child: CircularProgressIndicator(),
    ),
    TherapistRosterStatus.unavailable => EmptyStateWidget(
      icon: Icons.cloud_off_outlined,
      title: 'therapist_load_failed'.tr,
      action: OutlinedButton(onPressed: onRetry, child: Text('retry'.tr)),
    ),
    TherapistRosterStatus.empty => EmptyStateWidget(
      icon: Icons.spa_outlined,
      title: 'therapist_roster_empty'.tr,
      description: 'therapist_roster_empty_hint'.tr,
    ),
    TherapistRosterStatus.noMatches => EmptyStateWidget(
      icon: Icons.spa_outlined,
      title: 'therapist_filter_empty'.tr,
    ),
  };
}
