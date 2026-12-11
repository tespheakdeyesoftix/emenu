import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../../shared/forms/app_text_form_field.dart';
import '../../../ui/shared_widgets.dart';

class CreateTableGroupWidget extends StatefulWidget {
  const CreateTableGroupWidget({super.key, required this.onCreate});

  final Future<String> Function(String name, String commandId) onCreate;

  @override
  State<CreateTableGroupWidget> createState() => _CreateTableGroupWidgetState();
}

class _CreateTableGroupWidgetState extends State<CreateTableGroupWidget> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  ({String name, String key})? _submission;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final name = _name.text.trim();
    if (_submission?.name != name) {
      _submission = (name: name, key: const Uuid().v4());
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await widget.onCreate(name, _submission!.key);
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = switch (error) {
          PosApiError(code: 'TABLE_GROUP_NAME_EXISTS') =>
            'TABLE_GROUP_NAME_EXISTS',
          PosApiError(status: 401) ||
          FormatException(
            message: 'WRONG_REGISTER_SESSION',
          ) => 'SIGN_IN_REQUIRED',
          PosApiError(status: 402) => 'READ_ONLY',
          PosApiError(status: 403) => 'table_plan_access_denied',
          FormatException(:final message) => message,
          _ => 'table_group_create_failed',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(context.seatingText('table_group_add')),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (_error != null) RegisterNotice(_error),
              AppTextFormField(
                controller: _name,
                label: context.seatingKey('table_group_name'),
                autofocus: true,
                enabled: !_saving,
                validator: (value) {
                  final length = value?.trim().length ?? 0;
                  return length == 0 || length > 80
                      ? 'table_group_name_required'.tr
                      : null;
                },
                onFieldSubmitted: (_) => _save(),
              ),
            ],
          ),
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        RegisterButton(
          _saving ? 'table_plan_saving' : 'save',
          onPressed: _saving ? null : _save,
        ),
      ]),
    ),
  );
}
