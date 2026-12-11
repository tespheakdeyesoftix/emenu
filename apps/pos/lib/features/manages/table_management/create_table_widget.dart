import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../../shared/forms/app_selection_field.dart';
import '../../../shared/forms/app_text_form_field.dart';
import '../../../ui/shared_widgets.dart';
import '../../table_plan/table_plan_models.dart';
import 'table_appearance_fields.dart';

class CreateTableWidget extends StatefulWidget {
  const CreateTableWidget({
    super.key,
    required this.groups,
    required this.initialGroup,
    required this.onCreate,
  });

  final List<TablePlanGroup> groups;
  final String initialGroup;
  final Future<void> Function(
    String groupId,
    String number,
    TableAppearance appearance,
    String commandId,
  )
  onCreate;

  @override
  State<CreateTableWidget> createState() => _CreateTableWidgetState();
}

class _CreateTableWidgetState extends State<CreateTableWidget> {
  final _form = GlobalKey<FormState>();
  final _number = TextEditingController();
  late String _groupId = widget.initialGroup;
  TableAppearance _appearance = (
    shape: TablePlanShape.roundedRectangle,
    color: null,
  );
  (String, String, TableAppearance)? _lastSubmission;
  String? _commandId;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final number = _number.text.trim();
    final submission = (_groupId, number, _appearance);
    if (submission != _lastSubmission) {
      _lastSubmission = submission;
      _commandId = const Uuid().v4();
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onCreate(_groupId, number, _appearance, _commandId!);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = switch (error) {
          PosApiError(code: 'TABLE_NUMBER_EXISTS') => 'TABLE_NUMBER_EXISTS',
          PosApiError(status: 401) ||
          FormatException(
            message: 'WRONG_REGISTER_SESSION',
          ) => 'SIGN_IN_REQUIRED',
          PosApiError(status: 402) => 'READ_ONLY',
          PosApiError(status: 403) => 'table_plan_access_denied',
          PosApiError(status: 404) => 'table_plan_group_missing',
          FormatException(:final message) => message,
          _ => 'table_create_failed',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(context.seatingText('table_create')),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (_error != null) RegisterNotice(_error),
              AppSelectionField<String>(
                label: context.seatingKey('table_plan_group'),
                initialValue: _groupId,
                isExpanded: true,
                items: [
                  for (final group in widget.groups)
                    DropdownMenuItem(value: group.id, child: Text(group.name)),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _groupId = value!),
              ),
              AppTextFormField(
                controller: _number,
                label: context.seatingKey('table_number'),
                autofocus: true,
                enabled: !_saving,
                validator: (value) {
                  final length = value?.trim().length ?? 0;
                  return length == 0 || length > 30
                      ? context.seatingText('table_number_required')
                      : null;
                },
                onFieldSubmitted: (_) => _save(),
              ),
              TableAppearanceFields(
                appearance: _appearance,
                onChanged: _saving
                    ? null
                    : (appearance) => setState(() => _appearance = appearance),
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
