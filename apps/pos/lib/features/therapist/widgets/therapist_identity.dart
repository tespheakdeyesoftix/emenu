import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../sales/sale/widgets/employee_avatar.dart';
import '../therapist_model.dart';

class TherapistIdentity extends StatelessWidget {
  const TherapistIdentity({
    super.key,
    required this.therapist,
    required this.photo,
    required this.accent,
  });

  final Therapist therapist;
  final Future<Uint8List?>? photo;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final words = therapist.name.trim().split(RegExp(r'\s+'));
    final initials = words.length > 1
        ? '${words.first.characters.first}${words.last.characters.first}'
              .toUpperCase()
        : null;
    return Row(
      spacing: 12,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: accent.withValues(alpha: .25)),
            color: accent.withValues(alpha: .09),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: EmployeeAvatar(
              name: therapist.name,
              size: 46,
              photo: photo,
              fallback: initials == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.all(9),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          initials,
                          style: text.titleMedium?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                therapist.name,
                style: text.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (therapist.code.isNotEmpty)
                    Text(
                      therapist.code,
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .13),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: accent,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              (therapist.inService
                                      ? 'therapist_in_service'
                                      : therapist.assigned
                                      ? 'therapist_assigned'
                                      : 'therapist_available')
                                  .tr,
                              style: text.labelMedium?.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
