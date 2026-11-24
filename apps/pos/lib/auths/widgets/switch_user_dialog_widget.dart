import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/forms/app_selection_field.dart';
import '../../shared/forms/app_text_field.dart';
import '../../shared/forms/pin_input_field.dart';
import '../../ui/shared_widgets.dart';
import '../login_controller.dart';
import '../login_service.dart';

enum _SwitchMethod { pin, password }

class SwitchUserDialogWidget extends StatefulWidget {
  const SwitchUserDialogWidget({
    super.key,
    required this.service,
    this.usePassword = false,
  });

  final bool usePassword;

  final LoginService service;

  @override
  State<SwitchUserDialogWidget> createState() => _SwitchUserDialogWidgetState();
}

class _SwitchUserDialogWidgetState extends State<SwitchUserDialogWidget> {
  final _account = TextEditingController();
  final _password = TextEditingController();
  final _pin = TextEditingController();
  late var _method = widget.usePassword || widget.service.register.staff.isEmpty
      ? _SwitchMethod.password
      : _SwitchMethod.pin;
  String? _staffId;
  bool _submitting = false;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    _pin.dispose();
    super.dispose();
  }

  void _editPin(String digit) {
    final value = _pin.value;
    final selection = value.selection;
    final end = selection.isValid ? selection.end : value.text.length;
    var start = selection.isValid ? selection.start : value.text.length;
    if (digit.isEmpty && start == end && start > 0) start--;
    final text = value.text.replaceRange(start, end, digit);
    if (text.length > LoginController.pinLength) return;
    _pin.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + digit.length),
    );
  }

  Future<void> _submit(Future<bool> Function() authenticate) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final switched = await authenticate();
    if (!mounted) return;
    _password.clear();
    _pin.clear();
    setState(() => _submitting = false);
    if (switched) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final service = widget.service;
    final register = service.register;
    final busy = register.busy.value || _submitting;
    final staff = register.staff;
    final currentId = register.operator.value?.id;
    final defaultStaff =
        staff.firstWhereOrNull((user) => user.id != currentId) ??
        staff.firstOrNull;
    final staffId = staff.any((user) => user.id == _staffId)
        ? _staffId
        : defaultStaff?.id;
    final method = staffId == null ? _SwitchMethod.password : _method;
    void signIn() => _submit(
      () => service.switchWithPassword(_account.text, _password.text),
    );

    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        scrollable: true,
        title: Text('switch_user'.tr),
        content: SizedBox(
          width: 360,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              SegmentedButton<_SwitchMethod>(
                segments: [
                  ButtonSegment(
                    value: _SwitchMethod.pin,
                    label: Text('sign_in_pin'.tr),
                    enabled: staffId != null,
                  ),
                  ButtonSegment(
                    value: _SwitchMethod.password,
                    label: Text('password'.tr),
                  ),
                ],
                selected: {method},
                showSelectedIcon: false,
                onSelectionChanged: busy
                    ? null
                    : (selection) => setState(() {
                        _pin.clear();
                        _password.clear();
                        register.message.value = null;
                        _method = selection.single;
                      }),
              ),
              if (register.message.value case final message?)
                RegisterNotice(message),
              if (method == _SwitchMethod.pin) ...[
                AppSelectionField<String>(
                  key: ValueKey(staffId),
                  label: 'staff',
                  initialValue: staffId,
                  isExpanded: true,
                  items: [
                    for (final user in staff)
                      DropdownMenuItem(
                        value: user.id,
                        child: Text(
                          user.displayName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (id) => setState(() {
                          _staffId = id;
                          _pin.clear();
                          register.message.value = null;
                        }),
                ),
                PinInputField(
                  pin: _pin,
                  length: LoginController.pinLength,
                  enabled: !busy,
                  onDigit: _editPin,
                  onBackspace: () => _editPin(''),
                  onSubmit: () =>
                      _submit(() => service.switchWithPin(staffId!, _pin.text)),
                  submitLabel: 'switch_user',
                ),
              ] else ...[
                AppTextField(
                  controller: _account,
                  label: 'username_or_email',
                  enabled: !busy,
                ),
                AppTextField(
                  controller: _password,
                  label: 'password',
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enabled: !busy,
                  onSubmitted: busy ? null : (_) => signIn(),
                ),
                RegisterButton('switch_user', onPressed: busy ? null : signIn),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
        ],
      ),
    );
  });
}
