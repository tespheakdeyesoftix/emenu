import 'package:flutter/material.dart';
import 'package:get/get.dart' show Trans;

import '../../../shared/dialog_action_bar.dart';
import '../../../core/pos_api.dart';
import '../setting_services.dart';

class TemplateActionBar extends StatelessWidget {
  const TemplateActionBar({super.key, this.selector, required this.children});
  final Widget? selector;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: selector == null
        ? WrapAlignment.end
        : WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 8,
    children: [
      ?selector,
      Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      ),
    ],
  );
}

class TemplateProfileButton extends StatelessWidget {
  const TemplateProfileButton({
    super.key,
    required this.service,
    required this.scope,
    required this.targets,
    required this.onChanged,
    this.hostLocal = false,
  });
  final SettingService service;
  final String scope;
  final TemplateProfileTargets targets;
  final bool hostLocal;
  final ValueChanged<TemplateProfileTargets>? onChanged;

  @override
  Widget build(BuildContext context) {
    final label = targets.all
        ? 'template_all_profiles'.tr
        : targets.ids.isEmpty
        ? 'template_current_profile'.tr
        : 'template_selected_profiles'.trParams({
            'count': '${targets.ids.length}',
          });
    return OutlinedButton.icon(
      icon: const Icon(Icons.storefront_outlined, size: 18),
      label: Text(label),
      onPressed: onChanged == null
          ? null
          : () async {
              final result = await showDialog<TemplateProfileTargets>(
                context: context,
                builder: (_) => _ProfilePicker(
                  service: service,
                  scope: scope,
                  initial: targets,
                  hostLocal: hostLocal,
                ),
              );
              if (result != null && context.mounted) onChanged?.call(result);
            },
    );
  }
}

class _ProfilePicker extends StatefulWidget {
  const _ProfilePicker({
    required this.service,
    required this.scope,
    required this.initial,
    required this.hostLocal,
  });
  final SettingService service;
  final String scope;
  final TemplateProfileTargets initial;
  final bool hostLocal;
  @override
  State<_ProfilePicker> createState() => _ProfilePickerState();
}

class _ProfilePickerState extends State<_ProfilePicker> {
  late Future<List<Json>> profiles = widget.service.templateProfiles(
    widget.scope,
  );
  late final current = widget.service.register.installation.value!.profileId;
  late final ids = {
    if (widget.initial.ids.isEmpty) current else ...widget.initial.ids,
  };
  late bool all = widget.initial.all;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Json>>(
    future: profiles,
    builder: (context, result) {
      final choices = result.data ?? [];
      return AlertDialog(
        title: Text('template_apply_profiles'.tr),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text((widget.hostLocal ? 'template_host_scope_hint' : 'template_receipt_scope_hint').tr),
                const SizedBox(height: 8),
                if (result.connectionState == ConnectionState.waiting)
                  const LinearProgressIndicator()
                else if (result.hasError) ...[
                  Text('template_profiles_unavailable'.tr),
                  TextButton(
                    onPressed: () => setState(
                      () => profiles = widget.service.templateProfiles(
                        widget.scope,
                      ),
                    ),
                    child: Text('retry'.tr),
                  ),
                ] else ...[
                  CheckboxListTile(
                    title: Text('template_all_profiles'.tr),
                    value: all,
                    onChanged: (v) => setState(() => all = v == true),
                  ),
                  const Divider(),
                  for (final profile in choices)
                    CheckboxListTile(
                      title: Text(profile['name'] as String),
                      subtitle: profile['branch_name'] is String
                          ? Text(profile['branch_name'] as String)
                          : null,
                      value: all || ids.contains(profile['id']),
                      onChanged: all
                          ? null
                          : (v) => setState(() {
                              if (v == true) {
                                ids.add(profile['id'] as String);
                              } else {
                                ids.remove(profile['id']);
                              }
                            }),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
          if (result.hasError)
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, const TemplateProfileTargets()),
              child: Text('template_current_profile'.tr),
            ),
          FilledButton(
            onPressed: choices.isEmpty || (!all && ids.isEmpty)
                ? null
                : () => Navigator.pop(
                    context,
                    TemplateProfileTargets(
                      all: all,
                      ids: ids.length == 1 && ids.contains(current)
                          ? const {}
                          : Set.of(ids),
                    ),
                  ),
            child: Text('bill_cell_apply'.tr),
          ),
        ]),
      );
    },
  );
}
