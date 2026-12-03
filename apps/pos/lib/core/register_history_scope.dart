import 'pos_api.dart';

enum RegisterHistoryPeriod {
  shift('shift', 'shift_id'),
  workingDay('working_day', 'working_day_id'),
  businessDate('business_date', 'business_date'),
  archive('archive', 'business_date');

  const RegisterHistoryPeriod(this.wireName, this.operatingField);

  final String wireName;
  final String operatingField;
}

/// Inclusive business dates, shared by the local database, store host and API.
typedef HistoryDates = ({String from, String to});

typedef HistorySelection = ({HistoryDates? dates, String? shift, String? day});

Map<String, String> historyParameters(HistorySelection? selection) => {
  'history_from': ?selection?.dates?.from,
  'history_to': ?selection?.dates?.to,
  'history_shift': ?selection?.shift,
  'history_day': ?selection?.day,
};

HistorySelection? historySelectionFrom(Json input) {
  final from = input['history_from'], to = input['history_to'];
  final shift = input['history_shift'], day = input['history_day'];
  if (from == null && to == null && shift == null && day == null) return null;
  final datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  if ((from != null || to != null) &&
          (from is! String ||
              to is! String ||
              !datePattern.hasMatch(from) ||
              !datePattern.hasMatch(to) ||
              from.compareTo(to) > 0) ||
      [shift, day].any(
        (v) =>
            v != null && (v is! String || v.trim().isEmpty || v.length > 120),
      )) {
    throw const PosApiError(
      400,
      'INVALID_INPUT',
      'Invalid sale history filters.',
    );
  }
  return (
    dates: from == null ? null : (from: from as String, to: to as String),
    shift: shift as String?,
    day: day as String?,
  );
}

class RegisterHistoryScope {
  const RegisterHistoryScope(
    this.profileId,
    this.period,
    this.id,
    this.openedAt,
  );

  const RegisterHistoryScope.archive(String profileId)
    : this(profileId, RegisterHistoryPeriod.archive, profileId, null);

  final String profileId;
  final RegisterHistoryPeriod period;
  final String id;
  final DateTime? openedAt;

  (String, RegisterHistoryPeriod, String) get key => (profileId, period, id);

  static RegisterHistoryScope? fromContext(Json context, Json operating) {
    final profile = jsonObject(context['profile']);
    final config = jsonObject(profile['config']);
    final day = _openPeriod(context['working_day']);
    final shift = _openPeriod(context['cashier_shift']);
    if (config['working_day_enabled'] == true && day == null) return null;
    final period = config['cashier_shift_enabled'] == true
        ? RegisterHistoryPeriod.shift
        : config['working_day_enabled'] == true
        ? RegisterHistoryPeriod.workingDay
        : RegisterHistoryPeriod.businessDate;
    if (period == RegisterHistoryPeriod.shift &&
        (shift == null ||
            (shift.containsKey('working_day_id') &&
                shift['working_day_id'] != day?['id']))) {
      return null;
    }
    final periodData = switch (period) {
      RegisterHistoryPeriod.shift => shift,
      RegisterHistoryPeriod.workingDay => day,
      RegisterHistoryPeriod.businessDate || RegisterHistoryPeriod.archive => null,
    };
    final id = operating[period.operatingField];
    if (id is! String || profile['id'] is! String) return null;
    return RegisterHistoryScope(
      profile['id'] as String,
      period,
      id,
      DateTime.tryParse(periodData?['opened_at'] as String? ?? ''),
    );
  }

  static Map? _openPeriod(Object? period) =>
      period is Map && period['closed_at'] == null ? period : null;

  Json toJson() => {'profile_id': profileId, 'kind': period.wireName, 'id': id};

  bool matches(Object? other) =>
      other is Map &&
      other['profile_id'] == profileId &&
      other['kind'] == period.wireName &&
      other['id'] == id;
}
