import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../shared/dialog_action_bar.dart';
import '../core/pos_api.dart';
import '../features/register/register_controller.dart';
import '../shared/forms/app_text_field.dart';
import '../shared/forms/number_pad.dart';

import 'shared_widgets.dart';
import 'staff_username_view.dart';

String operatorRoleLabel(String role) => switch (role) {
  'owner' => 'profile_owner'.tr,
  'manager' => 'profile_manager'.tr,
  'editor' => 'staff'.tr,
  _ => role,
};

class OperatorProfileView extends StatelessWidget {
  const OperatorProfileView(this.controller, {super.key});

  final RegisterController controller;

  @override
  Widget build(BuildContext context) => Obx(() {
    final actor = controller.operator.value;
    if (actor == null) return const SizedBox.shrink();
    return _ProfileDetails(
      key: ValueKey((
        controller.installation.value?.profileId,
        actor.id,
        controller.canEditPosUsername,
      )),
      controller: controller,
      canEdit: controller.canEditPosUsername,
    );
  });
}

class _ProfileDetails extends StatefulWidget {
  const _ProfileDetails({
    super.key,
    required this.controller,
    required this.canEdit,
  });
  final RegisterController controller;
  final bool canEdit;

  @override
  State<_ProfileDetails> createState() => _ProfileDetailsState();
}

class _ProfileDetailsState extends State<_ProfileDetails> {
  RegisterController get controller => widget.controller;
  late Future<String?> _username = widget.canEdit
      ? controller.loadOwnUsername()
      : Future.value(null);

  Future<void> _edit(String id, String displayName, String? username) async {
    controller.message.value = null;
    final saved = await showDialog<Json>(
      context: context,
      builder: (_) =>
          StaffUsernameView(controller, operatorId: id, displayName: displayName, username: username),
    );
    if (mounted && saved != null && controller.operator.value?.id == id) {
      setState(() {
        _username = Future.value(saved['username'] as String?);
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _username,
    builder: (context, username) => Obx(() {
      final actor = controller.operator.value;
      if (actor == null) return const SizedBox.shrink();
      final loaded = username.connectionState == ConnectionState.done;
      final role = operatorRoleLabel(actor.role);
      final configured = controller.pinConfigured.value;
      final colors = Theme.of(context).colorScheme;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Column(
              spacing: 16,
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  tileColor: colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                  leading: CircleAvatar(
                    backgroundColor: colors.primaryContainer,
                    child: Icon(
                      Icons.person_outline,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  title: Text(
                    actor.displayName,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Text(actor.email),
                      Text('${'profile_role'.tr}: $role'),
                      if (username.hasError)
                        TextButton.icon(
                          icon: const Icon(Icons.refresh, size: 16),
                          label: Text('retry_profile_username'.tr),
                          onPressed: () => setState(() {
                            _username = controller.loadOwnUsername();
                          }),
                        )
                      else
                        Text(
                          '${'username'.tr}: ${!loaded ? 'loading'.tr : username.data ?? 'profile_username_unset'.tr}',
                        ),
                    ],
                  ),
                ),
                ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  tileColor: colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                  leading: const Icon(Icons.translate),
                  title: Text('language'.tr),
                  trailing: const LanguageButton(),
                ),
                ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  tileColor: colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                  leading: const Icon(Icons.pin_outlined),
                  title: Text('pin'.tr),
                  subtitle: Text(
                    (configured ? 'pin_enabled' : 'pin_not_set').tr,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: controller.busy.value
                      ? null
                      : () => showPinEditor(context, controller),
                ),
                if (controller.canEditPosUsername)
                  ListTile(
                    contentPadding: const EdgeInsets.all(16),
                    tileColor: colors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(color: colors.outlineVariant),
                    ),
                    leading: const Icon(Icons.badge_outlined),
                    title: Text('edit_profile_names'.tr),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: !loaded || username.hasError || controller.busy.value
                        ? null
                        : () => _edit(actor.id, actor.displayName, username.data),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: controller.busy.value ? null : controller.lock,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.error,
                      side: BorderSide(color: controller.busy.value ? colors.outlineVariant : colors.error),
                    ),
                    icon: const Icon(Icons.logout),
                    label: Text('logout'.tr),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }),
  );
}

Future<void> showPinOffer(
  BuildContext context,
  RegisterController controller,
) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.pin_outlined),
      title: Text('offer_pin'.tr),
      content: Text('offer_pin_info'.tr),
      actions: dialogActions([
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('skip'.tr),
        ),
        RegisterButton(
          'set_pin',
          onPressed: () => Navigator.pop(context, true),
        ),
      ]),
    ),
  );
  if (accepted == true && context.mounted) {
    await showPinEditor(context, controller);
  }
}

Future<void> showPinEditor(
  BuildContext context,
  RegisterController controller,
) => showDialog<void>(
  context: context,
  builder: (context) => _PinEditor(controller),
);

class _PinEditor extends StatefulWidget {
  const _PinEditor(this.controller);

  final RegisterController controller;

  @override
  State<_PinEditor> createState() => _PinEditorState();
}

class _PinEditorState extends State<_PinEditor> {
  final pin = TextEditingController();
  final confirmation = TextEditingController();
  final pinFocus = FocusNode();
  final confirmationFocus = FocusNode();
  bool saving = false;

  @override
  void dispose() {
    pin.dispose();
    confirmation.dispose();
    pinFocus.dispose();
    confirmationFocus.dispose();
    super.dispose();
  }

  Future<void> save() async {
    setState(() => saving = true);
    final saved = await widget.controller.configurePin(pin.text);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final input = confirmationFocus.hasFocus ? confirmation : pin;
    final matches = pin.text.length == 6 && pin.text == confirmation.text;
    Widget field(TextEditingController input, FocusNode focus, String label) =>
        AppTextField(
          controller: input,
          focusNode: focus,
          autofocus: identical(focus, pinFocus),
          enabled: !saving,
          onTap: () => setState(() {}),
          onChanged: (_) => setState(() {}),
          obscureText: true,
          keyboardType: TextInputType.none,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: InputDecoration(labelText: label.tr),
        );

    return AlertDialog(
      scrollable: true,
      title: Text(
        (widget.controller.pinConfigured.value ? 'change_pin' : 'set_pin').tr,
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field(pin, pinFocus, 'pin'),
            field(confirmation, confirmationFocus, 'confirm_pin'),
            if (confirmation.text.length == 6 && !matches)
              Text(
                'PIN_MATCH'.tr,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            NumberPad(
              enterDigit: saving
                  ? null
                  : (digit) {
                      if (input.text.length == 6) return;
                      setState(() => input.text += digit);
                      if (input == pin && pin.text.length == 6) {
                        confirmationFocus.requestFocus();
                        setState(() {});
                      }
                    },
              backspace: saving || input.text.isEmpty
                  ? null
                  : () => setState(
                      () => input.text = input.text.substring(
                        0,
                        input.text.length - 1,
                      ),
                    ),
              clear: saving || input.text.isEmpty
                  ? null
                  : () => setState(input.clear),
            ),
            Obx(() => RegisterNotice(widget.controller.message.value)),
          ],
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text('back'.tr),
        ),
        RegisterButton('save', onPressed: saving || !matches ? null : save),
      ]),
    );
  }
}
