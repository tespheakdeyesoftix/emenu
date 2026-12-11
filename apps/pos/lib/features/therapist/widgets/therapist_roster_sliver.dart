import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../therapist_model.dart';
import 'therapist_card.dart';

class TherapistRosterSliver extends StatelessWidget {
  const TherapistRosterSliver({
    super.key,
    required this.therapists,
    required this.columns,
    required this.photoFor,
    required this.onViewDetails,
    required this.onViewAssignments,
  });

  final List<Therapist> therapists;
  final int columns;
  final Future<Uint8List?>? Function(Therapist therapist) photoFor;
  final ValueChanged<Therapist> onViewDetails;
  final ValueChanged<Therapist> onViewAssignments;

  @override
  Widget build(BuildContext context) => SliverList.builder(
    itemCount: (therapists.length + columns - 1) ~/ columns,
    itemBuilder: (context, row) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: IntrinsicHeight(
        child: Row(
          spacing: 16,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var column = 0; column < columns; column++)
              Expanded(child: _cardAt(row * columns + column)),
          ],
        ),
      ),
    ),
  );

  Widget _cardAt(int index) {
    if (index >= therapists.length) return const SizedBox.shrink();
    final therapist = therapists[index];
    return TherapistCard(
      therapist: therapist,
      photo: photoFor(therapist),
      onViewDetails: () => onViewDetails(therapist),
      onViewAssignments: () => onViewAssignments(therapist),
    );
  }
}
