import '../../core/pos_api.dart';
import '../sales/sale/employee_commission.dart';

class TherapistCommissionHistory {
  TherapistCommissionHistory.fromJson(Json json)
    : branchId = json['branch_id'] as String,
      therapistId = json['employee_id'] as String,
      workDate = DateTime.parse(json['work_date'] as String),
      workingDayId = json['working_day_id'] as String?,
      currency = json['currency'] as String,
      entries = List.unmodifiable(
        jsonRows(json['commissions']).map(TherapistCommissionEntry.fromJson),
      );

  final String branchId, therapistId, currency;
  final DateTime workDate;
  final String? workingDayId;
  final List<TherapistCommissionEntry> entries;

  late final performance = TherapistCommissionPerformance._(entries, currency);
}

class TherapistCommissionEntry {
  TherapistCommissionEntry.fromJson(Json json)
    : lineId = json['line_id'] as String,
      service = json['product_name'] as String,
      durationMinutes = json['duration_min'] as int?,
      serviceDurationMinutes = json['service_duration_min'] as int?,
      type = CommissionRateType.values.firstWhere(
        (type) => type.code == json['rate_type'],
      ),
      earnedMinor = json['rate_minor'] as int,
      currency = json['currency'] as String;

  final String lineId, service, currency;
  final int? durationMinutes, serviceDurationMinutes;
  final CommissionRateType type;
  final int earnedMinor;
}

class TherapistCommissionPerformance {
  factory TherapistCommissionPerformance._(
    List<TherapistCommissionEntry> entries,
    String currency,
  ) {
    final services = <String, int>{};
    final total = <String, int>{};
    final standard = <String, int>{};
    final overtime = <String, int>{};
    for (final entry in entries) {
      services[entry.lineId] = entry.serviceDurationMinutes ?? 0;
      total.update(
        entry.currency,
        (amount) => amount + entry.earnedMinor,
        ifAbsent: () => entry.earnedMinor,
      );
      final breakdown = entry.type == CommissionRateType.standard
          ? standard
          : overtime;
      breakdown.update(
        entry.currency,
        (amount) => amount + entry.earnedMinor,
        ifAbsent: () => entry.earnedMinor,
      );
    }
    Map<String, int> amounts(Map<String, int> sums) =>
        Map.unmodifiable(sums.isEmpty ? {currency: 0} : sums);
    return TherapistCommissionPerformance._totals(
      services.length,
      services.values.fold(0, (sum, duration) => sum + duration),
      amounts(total),
      amounts(standard),
      amounts(overtime),
    );
  }

  const TherapistCommissionPerformance._totals(
    this.services,
    this.minutes,
    this.total,
    this.standard,
    this.overtime,
  );

  final int services, minutes;
  final Map<String, int> total, standard, overtime;
}
