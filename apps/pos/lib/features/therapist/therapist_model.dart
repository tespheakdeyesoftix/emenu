import '../../core/pos_api.dart';

enum TherapistFilter {
  all('therapist_all'),
  available('therapist_available'),
  assigned('therapist_assigned'),
  male('therapist_male'),
  female('therapist_female'),
  unserved('therapist_unserved');

  const TherapistFilter(this.labelKey);

  final String labelKey;

  bool matches(Therapist therapist) => switch (this) {
    all => true,
    available => !therapist.assigned,
    assigned => therapist.assigned,
    male => therapist.gender == 'male',
    female => therapist.gender == 'female',
    unserved => therapist.completedToday == 0,
  };
}

class TherapistBoard {
  TherapistBoard.fromJson(Json json)
    : date = DateTime.parse(json['work_date'] as String),
      branchId = json['branch_id'] as String,
      workingDayId = json['working_day_id'] as String?,
      absentOrDayOffToday = json['absent_or_day_off_today'] as int?,
      therapists = List.unmodifiable(
        jsonRows(json['therapists']).map(Therapist.fromJson).toList()
          ..sort((first, second) {
            final name = first.name.toLowerCase().compareTo(
              second.name.toLowerCase(),
            );
            return name == 0 ? first.code.compareTo(second.code) : name;
          }),
      );

  final DateTime date;
  final String branchId;
  final String? workingDayId;
  final int? absentOrDayOffToday;
  final List<Therapist> therapists;
}

class Therapist {
  Therapist.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      code = json['code'] as String? ?? '',
      gender = json['gender'] as String?,
      hasPhoto = json['has_photo'] == true,
      completedToday = json['completed_today'] as int,
      servedMinutesToday = json['served_minutes_today'] as int?,
      earnedToday = switch (json['earned_today']) {
        final Map earnings => Map<String, int>.unmodifiable(earnings),
        _ => null,
      },
      assignments = List.unmodifiable(
        jsonRows(json['assignments']).map(TherapistAssignment.fromJson),
      );

  final String id;
  final String name;
  final String code;
  final String? gender;
  final bool hasPhoto;
  final int completedToday;
  final int? servedMinutesToday;
  final Map<String, int>? earnedToday;
  final List<TherapistAssignment> assignments;

  bool get assigned => assignments.isNotEmpty;
}

class TherapistAssignment {
  TherapistAssignment.fromJson(Json json)
    : saleId = json['sale_id'] as String,
      service = json['product_name'] as String,
      billNumber = json['document_number'] as String?,
      room = json['room'] as String?,
      durationMinutes = json['duration_min'] as int?;

  final String saleId;
  final String service;
  final String? billNumber;
  final String? room;
  final int? durationMinutes;
}
