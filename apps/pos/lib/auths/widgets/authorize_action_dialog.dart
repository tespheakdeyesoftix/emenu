import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../shared/forms/app_text_field.dart';
import '../../shared/forms/pin_input_field.dart';
import '../../ui/shared_widgets.dart';
import '../login_controller.dart';
import '../login_service.dart';

class AuthorizeActionDialog extends StatefulWidget {
  const AuthorizeActionDialog({
    super.key,
    required this.service,
    required this.title,
  });

  final LoginService service;
  final String title;

  @override
  State<AuthorizeActionDialog> createState() => _AuthorizeActionDialogState();
}

class _AuthorizeActionDialogState extends State<AuthorizeActionDialog> {
  final _pin = TextEditingController();
  final _password = TextEditingController();
  late final _actor = widget.service.register.operator.value;
  late final _setup = widget.service.register.installation.value;
  late final _hasPin = widget.service.register.pinConfigured.value;
  late bool _usePassword = !_hasPin;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    _password.dispose();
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

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final register = widget.service.register;
      if (_actor == null ||
          register.operator.value?.id != _actor.id ||
          register.installation.value != _setup) {
        throw const FormatException('WRONG_REGISTER_SESSION');
      }
      await widget.service.verifyCurrentOperator(
        pin: _usePassword ? null : _pin.text,
        password: _usePassword ? _password.text : null,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = switch (error) {
            PosApiError() => error.code,
            FormatException() => error.message,
            _ => 'LOCAL_ERROR',
          },
        );
      }
    } finally {
      if (mounted) {
        _pin.clear();
        _password.clear();
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_submitting,
    child: AlertDialog(
      scrollable: true,
      title: Text(widget.title.tr),
      content: SizedBox(
        width: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text('cash_drawer_auth_hint'.tr),
            Text(_actor?.displayName ?? ''),
            if (_hasPin)
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text('sign_in_pin'.tr)),
                  ButtonSegment(value: true, label: Text('password'.tr)),
                ],
                selected: {_usePassword},
                showSelectedIcon: false,
                onSelectionChanged: _submitting
                    ? null
                    : (value) => setState(() {
                        _usePassword = value.single;
                        _pin.clear();
                        _password.clear();
                        _error = null;
                      }),
              ),
            if (_error case final error?) RegisterNotice(error),
            if (_usePassword) ...[
              AppTextField(
                controller: _password,
                label: 'password',
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                enabled: !_submitting,
                onSubmitted: _submitting ? null : (_) => _submit(),
              ),
              RegisterButton(
                'confirm',
                onPressed: _submitting ? null : _submit,
              ),
            ] else
              PinInputField(
                pin: _pin,
                length: LoginController.pinLength,
                enabled: !_submitting,
                onDigit: _editPin,
                onBackspace: () => _editPin(''),
                onSubmit: _submit,
                submitLabel: 'confirm',
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context, false),
          child: Text('cancel'.tr),
        ),
      ],
    ),
  );
}
