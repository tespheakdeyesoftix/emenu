import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/forms/app_text_field.dart';
import '../../shared/forms/app_selection_field.dart';
import '../../ui/shared_widgets.dart';
import '../login_controller.dart';

class LoginPasswordForm extends GetView<LoginController> {
  const LoginPasswordForm({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final setup = controller.register.installation.value;
    final busy = controller.busy;
    final choices = controller.service.activationBusinesses;
    final canSubmit =
        !busy &&
        (choices.isEmpty || controller.activationBusiness.value != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        AppTextField(
          controller: controller.account,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: setup == null
              ? (_) => controller.resetBusinessSelection()
              : null,
          label: setup == null ? 'activation_identifier' : 'username_or_email',
          enabled: !busy,
        ),
        AppTextField(
          controller: controller.password,
          label: 'password',
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enabled: !busy,
          onSubmitted: !canSubmit ? null : (_) => controller.signIn(),
        ),
        if (setup == null && choices.isNotEmpty)
          AppSelectionField<String>(
            label: 'activation_business',
            initialValue: controller.activationBusiness.value,
            isExpanded: true,
            items: [
              for (final item in choices)
                DropdownMenuItem(
                  value: item['slug'] as String,
                  child: Text('${item['name']} · ${item['slug']}'),
                ),
            ],
            onChanged: busy
                ? null
                : (slug) => controller.activationBusiness.value = slug,
          ),
        RegisterButton(
          'sign_in',
          onPressed: canSubmit ? controller.signIn : null,
        ),
        if (setup != null && controller.register.staff.isNotEmpty)
          TextButton(
            onPressed: busy ? null : controller.showPinLogin,
            child: Text('pin_login'.tr),
          ),
      ],
    );
  });
}
