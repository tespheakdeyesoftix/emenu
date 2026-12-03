import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/dialog_action_bar.dart';
import '../../features/register/register_controller.dart';
import '../login_service.dart';

class ProfileSwitchButton extends StatefulWidget {
  const ProfileSwitchButton({
    super.key,
    required this.service,
    required this.name,
  });
  final LoginService service;
  final String name;

  @override
  State<ProfileSwitchButton> createState() => _ProfileSwitchButtonState();
}

class _ProfileSwitchButtonState extends State<ProfileSwitchButton> {
  Worker? _watcher;
  String? _loadedScope;

  @override
  void initState() {
    super.initState();
    final register = widget.service.register;
    _watcher = everAll([
      register.operator,
      register.installation,
      register.stage,
      register.busy,
      register.shiftRefreshRevision,
    ], (_) => _refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  void _refresh() {
    if (!mounted) return;
    final register = widget.service.register;
    if (register.busy.value || register.stage.value != RegisterStage.ready) {
      return;
    }
    final scope =
        '${register.operator.value?.id}:${register.installation.value?.profileId}:${register.shiftRefreshRevision.value}';
    if (_loadedScope == scope) return;
    _loadedScope = scope;
    unawaited(widget.service.refreshSwitchProfiles());
  }

  Future<void> _choose() async {
    final service = widget.service;
    final register = service.register;
    final actor = register.operator.value?.id;
    final profile = register.installation.value?.profileId;
    await service.refreshSwitchProfiles();
    if (!mounted ||
        actor != register.operator.value?.id ||
        profile != register.installation.value?.profileId) {
      return;
    }
    final profiles = service.availableSwitchProfiles;
    if (profiles.length < 2) return;
    final id = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('switch_pos_profile'.tr),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final row in profiles)
                ListTile(
                  key: ValueKey('switch-profile-${row['id']}'),
                  leading: const Icon(Icons.point_of_sale_outlined),
                  title: Text(row['name'] as String),
                  subtitle: Text(row['branch_name'] as String? ?? ''),
                  trailing: row['id'] == profile
                      ? const Icon(Icons.check)
                      : null,
                  selected: row['id'] == profile,
                  onTap: () => Navigator.pop(context, row['id'] as String),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
        ],
      ),
    );
    if (id == null ||
        id == profile ||
        !mounted ||
        actor != register.operator.value?.id ||
        profile != register.installation.value?.profileId) {
      return;
    }
    var switched = await service.switchProfile(id);
    while (!switched && register.message.value == 'PASSWORD_SESSION_REQUIRED') {
      if (!mounted) return;
      final password = await showDialog<String>(
        context: context,
        builder: (_) =>
            _ProfilePasswordDialog(email: register.operator.value!.email),
      );
      if (password == null ||
          !mounted ||
          actor != register.operator.value?.id ||
          profile != register.installation.value?.profileId) {
        return;
      }
      switched = await service.switchProfile(id, password: password);
    }
  }

  @override
  void dispose() {
    _watcher?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final multiple = widget.service.availableSwitchProfiles.length > 1;
    final label = Text(
      widget.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
    if (!multiple) return label;
    return Tooltip(
      message: 'switch_pos_profile'.tr,
      child: InkWell(
        key: const ValueKey('profile-switch-button'),
        borderRadius: BorderRadius.circular(6),
        onTap: widget.service.register.busy.value ? null : _choose,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: label),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more, size: 18),
            ],
          ),
        ),
      ),
    );
  });
}

class _ProfilePasswordDialog extends StatefulWidget {
  const _ProfilePasswordDialog({required this.email});
  final String email;
  @override
  State<_ProfilePasswordDialog> createState() => _ProfilePasswordDialogState();
}

class _ProfilePasswordDialogState extends State<_ProfilePasswordDialog> {
  final password = TextEditingController();
  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('switch_pos_profile'.tr),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('profile_switch_password'.tr),
          const SizedBox(height: 12),
          Text(widget.email),
          const SizedBox(height: 12),
          TextField(
            controller: password,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(labelText: 'password'.tr),
            onSubmitted: (_) {
              if (password.text.isNotEmpty) {
                Navigator.pop(context, password.text);
              }
            },
          ),
        ],
      ),
    ),
    actions: dialogActions([
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
      FilledButton(
        onPressed: () {
          if (password.text.isNotEmpty) Navigator.pop(context, password.text);
        },
        child: Text('confirm'.tr),
      ),
    ]),
  );
}
