import 'pos_api.dart';
import 'device_mode.dart';

const changeCurrencyExchangeRatePermission =
    'allow_change_currency_exchange_rate';

bool allowsUserAction(Json context, String role, String permission) {
  if (isMobileOrderContext(context) &&
      mobileOrderBlockedPermissions.contains(permission)) {
    return false;
  }
  if (role == 'owner') return true;
  final settings = jsonObject(jsonObject(context['operator'] ?? const {})['permissions'] ?? const {});
  final value = settings[permission];
  if (value is bool) return value;
  if (const [
    'allow_process_payment',
    'allow_void_bill',
    'allow_void_closed_bill',
    'allow_edit_closed_bill',
    'allow_change_tax_rule',
    changeCurrencyExchangeRatePermission,
  ].contains(permission)) {
    return false;
  }
  return role == 'manager' ||
      !const ['allow_start_working_day', 'allow_close_working_day'].contains(permission);
}

void requireUserAction(Json context, String role, String permission) {
  if (!allowsUserAction(context, role, permission)) {
    throw const PosApiError(403, 'PERMISSION_DENIED', 'You do not have permission for this action.');
  }
}
