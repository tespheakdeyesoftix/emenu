import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/pos_api.dart';
import '../features/register/register_controller.dart';
import '../shared/forms/app_text_field.dart';
import 'shared_widgets.dart';

class StaffUsernameView extends StatefulWidget {
  const StaffUsernameView(
    this.register, {
    super.key,
    required this.operatorId,
    required this.username,
  });

  final RegisterController register;
  final String operatorId;
  final String? username;

  @override
  State<StaffUsernameView> createState() => _StaffUsernameViewState();
}

class _StaffUsernameViewState extends State<StaffUsernameView> {
  late final _username = TextEditingController(text: widget.username);

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final saved = await widget.register.saveOwnUsername(
      widget.operatorId,
      _username.text,
    );
    if (mounted && saved != null) Navigator.pop<Json>(context, saved);
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final register = widget.register;
    final canEdit =
        !register.busy.value &&
        register.operator.value?.id == widget.operatorId;
    return AlertDialog(
      scrollable: true,
      title: Text('change_your_username'.tr),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            RegisterNotice(register.message.value),
            AppTextField(
              controller: _username,
              enabled: canEdit,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: 40,
              decoration: InputDecoration(
                labelText: 'username'.tr,
                helperText: 'empty_removes_username'.tr,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: register.busy.value ? null : () => Navigator.pop(context),
          child: Text('back'.tr),
        ),
        RegisterButton('save', onPressed: canEdit ? _save : null),
      ],
    );
  });
}
