import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../features/settings/admin_control_view.dart';
import '../shared/app_version_label.dart';
import 'login_controller.dart';
import 'widgets/access_layout.dart';
import 'widgets/login_header.dart';
import 'widgets/login_password_form.dart';
import 'widgets/login_pin_form.dart';
import 'widgets/login_profile_form.dart';
import 'widgets/login_status.dart';
import 'widgets/pair_from_login_dialog.dart';
import 'widgets/switch_business_dialog.dart';

class LoginScreen extends GetView<LoginController> {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) => AccessLayout(
    child: AutofillGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Obx(
            () => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LoginHeader(
                  title: controller.title,
                  businessSlug: controller.businessSlug,
                ),
                if (controller.canSwitchBusiness)
                  TextButton.icon(
                    onPressed: controller.busy
                        ? null
                        : () async {
                            final login = controller;
                            final selection =
                                await showDialog<BusinessSwitchSelection>(
                                  context: context,
                                  builder: (_) => SwitchBusinessDialog(
                                    saved: login
                                        .register
                                        .businessRegisters!
                                        .alternatives
                                        .toList(),
                                  ),
                                );
                            if (selection != null && context.mounted) {
                              await login.switchBusiness(
                                selection.slug,
                                identifier: selection.identifier,
                                password: selection.password,
                              );
                            }
                          },
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: Text('switch_business'.tr),
                  ),
              ],
            ),
          ),
          Obx(() {
            final message = controller.register.message.value;
            return LoginStatus(message: LoginStatus.isPinToast(message) ? null : message);
          }),
          Obx(
            () =>
                controller.register.installation.value == null &&
                    !controller.choosingProfile &&
                    !controller.needsPosProfile
                ? OutlinedButton.icon(
                    onPressed: controller.busy
                        ? null
                        : () => showDialog<void>(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) => PairFromLoginDialog(
                              service: controller.service,
                            ),
                          ),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: Text('pairing_first_open'.tr),
                  )
                : const SizedBox.shrink(),
          ),
          Obx(
            () => controller.needsPosProfile
                ? const _ProfileSetup()
                : controller.choosingProfile
                ? const LoginProfileForm()
                : controller.showPassword
                ? const LoginPasswordForm()
                : const LoginPinForm(),
          ),
          Obx(
            () => Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              children: [
                if (!controller.choosingProfile && !controller.needsPosProfile)
                  if (controller.register.pendingBusiness != null &&
                      !controller.canSwitchBusiness)
                    TextButton(
                      onPressed: controller.busy
                          ? null
                          : controller.changeSetupBusiness,
                      child: Text('setup_change_business'.tr),
                    )
                  else
                    TextButton.icon(
                      onPressed: controller.busy
                          ? null
                          : controller.openRegistration,
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text('register_business'.tr),
                    ),
                TextButton.icon(
                  onPressed: controller.busy ? null : controller.openLoginHelp,
                  icon: const Icon(Icons.help_outline, size: 18),
                  label: Text('login_help'.tr),
                ),
              ],
            ),
          ),
          const AppVersionLabel(),
        ],
      ),
    ),
  );
}

class _ProfileSetup extends GetView<LoginController> {
  const _ProfileSetup();

  Future<void> _openAdmin(BuildContext context) async {
    final service = controller.service;
    final origin = AdminControlView.configuredUrl()?.origin;
    String? code;
    if (origin != null && service.hasDiscoverySession) {
      await controller.register.run(() async {
        code = await service.setupAdminCode(origin);
      });
    }
    if (!context.mounted || !controller.needsPosProfile) return;
    try {
      await AdminControlView.openSetup(context, setupCode: code);
    } finally {
      if (code != null) await service.closeSetupAdmin();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      Text('setup_profiles_help'.tr),
      Obx(
        () => FilledButton.icon(
          icon: const Icon(Icons.storefront_outlined),
          label: Text('open_pos_profiles'.tr),
          onPressed: controller.busy ? null : () => _openAdmin(context),
        ),
      ),
      Obx(
        () => OutlinedButton.icon(
          icon: const Icon(Icons.refresh),
          label: Text(
            (controller.service.hasDiscoverySession
                    ? 'check_pos_profiles'
                    : 'sign_in')
                .tr,
          ),
          onPressed: controller.busy
              ? null
              : controller.service.checkForProfiles,
        ),
      ),
      if (!controller.canSwitchBusiness)
        Obx(
          () => TextButton(
            onPressed: controller.busy ? null : controller.changeSetupBusiness,
            child: Text('setup_change_business'.tr),
          ),
        ),
    ],
  );
}
