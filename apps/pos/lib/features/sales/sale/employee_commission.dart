import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';

enum CommissionRateType {
  standard('standard_rate', 'commission_standard_rate', 'standard_rates'),
  overtime('ot_rate', 'commission_ot_rate', 'overtime_rates');

  const CommissionRateType(this.code, this.label, this.settingsKey);

  final String code;
  final String label;
  final String settingsKey;
}

/// Matches a configured duration, with label matching for legacy portions.
int? matchingCommissionRateIndex(
  Json? portion,
  List<Json> rates, {
  int? serviceDurationMinutes,
}) {
  final configuredMinutes = serviceDurationMinutes ?? portion?['duration_min'];
  if (configuredMinutes is int && configuredMinutes > 0) {
    final matches = rates.indexed.where(
      (entry) => entry.$2['duration_min'] == configuredMinutes,
    );
    return matches.length == 1 ? matches.single.$1 : null;
  }
  if (portion == null || rates.isEmpty) return null;
  final labels = {
    for (final key in ['label', 'label_en', 'label_km', 'label_zh', 'name'])
      if (portion[key] case final String label when label.trim().isNotEmpty)
        _normalizeDurationLabel(label),
  };
  final durations = labels.map(_durationMinutes).whereType<int>().toSet();
  if (durations.length > 1) return null;

  final minutes = durations.firstOrNull;
  final exactLabels = labels.map((label) => label.replaceAll(' ', '')).toSet();
  final exact = <int>[];
  final sameDuration = <int>[];
  for (final (index, rate) in rates.indexed) {
    final label = _normalizeDurationLabel(rate['label'] as String? ?? '');
    final configured = rate['duration_min'];
    final labelMinutes = _durationMinutes(label);
    final rateMinutes = configured is int && configured > 0
        ? configured
        : labelMinutes ?? int.tryParse(label);
    if (minutes != null &&
        ((rateMinutes != null && rateMinutes != minutes) ||
            (labelMinutes != null && labelMinutes != minutes))) {
      continue;
    }
    if (exactLabels.contains(label.replaceAll(' ', ''))) exact.add(index);
    if (minutes != null && minutes == rateMinutes) sameDuration.add(index);
  }
  final matches = exact.isNotEmpty ? exact : sameDuration;
  return matches.length == 1 ? matches.single : null;
}

String _normalizeDurationLabel(String text) => text
    .toLowerCase()
    .trim()
    .replaceAllMapped(RegExp(r'[០-៩０-９]'), (match) {
      final digit = match[0]!.codeUnitAt(0);
      return (digit >= 0xff10 ? digit - 0xff10 : digit - 0x17e0).toString();
    })
    .replaceAll(RegExp(r'\s+'), ' ');

final _durationPart = RegExp(
  r'(?<![\d.,])(\d+(?:[.,]\d+)?)\s*(?:-\s*)?'
  r'(hours?|hrs?|h|ម៉ោង|小时|小時|minutes?|mins?|mn|m|នាទី|分钟|分鐘)(?![a-z])',
);
final _durationRange = RegExp(r'\d\s*(?:[-–—/]|to)\s*\d');
final _compactHours = RegExp(r'^(\d+)\s*h\s*([0-5]\d)$');
final _durationSeparator = RegExp(r'^[\s,]*$');
const _maxDurationMinutes = 0x1fffffffffffff;

int? _durationMinutes(String label) {
  if (_durationRange.hasMatch(label)) return null;
  if (_compactHours.firstMatch(label) case final match?) {
    final hours = int.tryParse(match[1]!);
    if (hours == null || hours > (_maxDurationMinutes - 59) ~/ 60) return null;
    final minutes = hours * 60 + int.parse(match[2]!);
    return minutes > 0 ? minutes : null;
  }

  final parts = _durationPart.allMatches(label).toList();
  bool hours(RegExpMatch part) => const {
    'h',
    'hr',
    'hrs',
    'hour',
    'hours',
    'ម៉ោង',
    '小时',
    '小時',
  }.contains(part[2]);
  if (parts.isEmpty || parts.length > 2) return null;
  if (parts.length == 2 &&
      (!hours(parts.first) ||
          hours(parts.last) ||
          !_durationSeparator.hasMatch(
            label.substring(parts.first.end, parts.last.start),
          ))) {
    return null;
  }
  var minutes = 0.0;
  for (final part in parts) {
    final amount = double.parse(part[1]!.replaceAll(',', '.'));
    minutes += hours(part) ? amount * 60 : amount;
  }
  if (minutes <= 0 || minutes > _maxDurationMinutes) return null;
  final whole = minutes.round();
  return (minutes - whole).abs() < 0.000001 ? whole : null;
}

class EmployeeCommission {
  const EmployeeCommission({
    required this.employeeId,
    required this.employeeName,
    required this.type,
    required this.rate,
    this.durationMinutes,
    this.note,
  });

  static const limit = 100;

  final String employeeId;
  final String employeeName;
  final CommissionRateType type;
  final int rate;
  final int? durationMinutes;
  final String? note;

  factory EmployeeCommission.fromJson(Json row) {
    final id = row['employee_id'];
    final type = CommissionRateType.values
        .where((type) => type.code == row['rate_type'])
        .firstOrNull;
    final rate = row['rate'];
    final duration = row['duration_min'];
    final note = row['note'];
    if (id is! String ||
        !RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(id) ||
        type == null ||
        rate is! int ||
        rate < 0 ||
        rate > maxPosAmount ||
        (duration != null &&
            (duration is! int ||
                duration < 1 ||
                duration > _maxDurationMinutes)) ||
        (note != null && (note is! String || note.length > 500))) {
      throw const FormatException('INVALID_EMPLOYEE_COMMISSION');
    }
    return EmployeeCommission(
      employeeId: id,
      employeeName: row['employee_name'] as String? ?? id,
      type: type,
      rate: rate,
      durationMinutes: duration as int?,
      note: note as String?,
    );
  }

  Json get request => {
    'employee_id': employeeId,
    'rate_type': type.code,
    'rate': rate,
    'duration_min': ?durationMinutes,
    'note': note,
  };

  Json get snapshot => {...request, 'employee_name': employeeName};

  static List<EmployeeCommission> read(Object? value) {
    if (value == null) return const [];
    if (value is! List || value.length > limit) {
      throw const FormatException('INVALID_EMPLOYEE_COMMISSION');
    }
    final keys = <(String, CommissionRateType)>{};
    return List.unmodifiable(
      value.map((row) {
        final commission = EmployeeCommission.fromJson(jsonObject(row));
        if (!keys.add((commission.employeeId, commission.type))) {
          throw const FormatException('INVALID_EMPLOYEE_COMMISSION');
        }
        return commission;
      }),
    );
  }
}

List<Json> checkoutCommissionLines(List<Json> lines) => [
  for (final line in lines)
    if (line['line_key'] is String && line.containsKey('commissions'))
      {'line_key': line['line_key'], 'commissions': line['commissions']},
];
