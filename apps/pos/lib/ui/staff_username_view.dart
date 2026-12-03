import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../shared/dialog_action_bar.dart';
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
    required this.displayName,
  });

  final RegisterController register;
  final String operatorId;
  final String displayName;
  final String? username;

  @override
  State<StaffUsernameView> createState() => _StaffUsernameViewState();
}

class _StaffUsernameViewState extends State<StaffUsernameView> {
  late final _username = TextEditingController(text: widget.username);
  late final _displayName = TextEditingController(text: widget.displayName);
  bool _invalidName = false;

  @override
  void dispose() {
    _username.dispose();
    _displayName.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _displayName.text.trim();
    if (name.isEmpty || name.length > 120) {
      setState(() => _invalidName = true);
      return;
    }
    final username = _username.text.trim();
    if (name == widget.displayName && username == (widget.username ?? '')) {
      Navigator.pop(context);
      return;
    }
    final saved = await widget.register.saveOwnProfile(
      widget.operatorId,
      username: username == (widget.username ?? '') ? null : username,
      displayName: name == widget.displayName ? null : name,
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
      title: Text('edit_profile_names'.tr),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            RegisterNotice(register.message.value),
            AppTextField(
              controller: _displayName,
              enabled: canEdit,
              autofocus: true,
              maxLength: 120,
              onChanged: (_) {
                if (_invalidName) setState(() => _invalidName = false);
              },
              decoration: InputDecoration(
                labelText: 'profile_display_name'.tr,
                errorText: _invalidName ? 'profile_display_name_required'.tr : null,
              ),
            ),
            AppTextField(
              controller: _username,
              enabled: canEdit,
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
      actions: dialogActions([
        TextButton(
          onPressed: register.busy.value ? null : () => Navigator.pop(context),
          child: Text('back'.tr),
        ),
        RegisterButton('save', onPressed: canEdit ? _save : null),
      ]),
    );
  });
}
