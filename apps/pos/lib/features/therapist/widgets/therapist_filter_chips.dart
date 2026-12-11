import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../therapist_model.dart';

class TherapistFilterChips extends StatelessWidget {
  const TherapistFilterChips({
    super.key,
    required this.therapists,
    required this.selected,
    required this.onSelected,
  });

  final List<Therapist> therapists;
  final TherapistFilter selected;
  final ValueChanged<TherapistFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            for (final filter in TherapistFilter.values)
              ChoiceChip(
                label: Text(
                  '${filter.labelKey.tr} · ${therapists.where(filter.matches).length}',
                ),
                selected: selected == filter,
                showCheckmark: false,
                onSelected: (_) => onSelected(filter),
              ),
          ],
        ),
      ),
    );
  }
}
