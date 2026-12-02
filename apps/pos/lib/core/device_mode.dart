enum DeviceMode {
  pos('pos', 'device_mode_pos'),
  mobileOrder('mobile_order', 'device_mode_mobile');

  const DeviceMode(this.value, this.label);
  final String value;
  final String label;

  static const storageKey = 'epos.device.mode.v1';
  static DeviceMode parse(String? value) =>
      value == 'mobile_order' ? mobileOrder : pos;
}

// Local device restrictions are additional to the operator's permissions.
bool isMobileOrderContext(Map<String, dynamic> context) =>
    context['_device_mode'] == DeviceMode.mobileOrder.value;

const mobileOrderBlockedPermissions = {
  'allow_process_payment',
  'allow_void_bill',
  'allow_void_closed_bill',
  'allow_edit_closed_bill',
  'allow_start_working_day',
  'allow_close_working_day',
  'allow_start_cashier_shift',
  'allow_close_cashier_shift',
};
