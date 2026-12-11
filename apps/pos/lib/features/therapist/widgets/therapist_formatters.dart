import 'package:get/get.dart';

import '../../../core/currency_format.dart';
import '../../sales/sale/employee_commission.dart';

String therapistServiceDuration(int minutes) {
  final hours = minutes ~/ 60;
  final remaining = minutes % 60;
  return [
    if (hours > 0) 'therapist_short_hours'.trParams({'count': '$hours'}),
    if (remaining > 0 || hours == 0)
      'therapist_short_minutes'.trParams({'count': '$remaining'}),
  ].join(' ');
}

String therapistCommissionAmounts(Map<String, int>? amounts) =>
    amounts == null || amounts.isEmpty
    ? '—'
    : amounts.entries
          .map((entry) => entry.value.toMinorCurrency(entry.key))
          .join(' · ');

String therapistCommissionTypeLabel(CommissionRateType type) => switch (type) {
  CommissionRateType.standard => 'therapist_standard_commission'.tr,
  CommissionRateType.overtime => 'therapist_ot_commission'.tr,
};
