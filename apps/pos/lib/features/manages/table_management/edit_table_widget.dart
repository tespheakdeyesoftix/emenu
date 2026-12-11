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

class EditTableWidget extends StatefulWidget {
  const EditTableWidget({
    super.key,
    required this.groups,
    required this.table,
    required this.appearance,
    required this.onSave,
    required this.onDelete,
  });

  final List<TablePlanGroup> groups;
  final Json table;
  final TableAppearance appearance;
  final Future<Json> Function(
    String group,
    String code,
    TableAppearance appearance,
    String commandId,
  )
  onSave;
  final Future<bool> Function() onDelete;

  @override
  State<EditTableWidget> createState() => _EditTableWidgetState();
}

class _EditTableWidgetState extends State<EditTableWidget> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(
    text: widget.table['code'] as String,
  );
  late var _group = widget.table['group_id'] as String;
  late var _appearance = widget.appearance;
  (String, String, TableAppearance)? _submitted;
  String? _commandId;
  String? _error;
  bool _saving = false;
  bool _deleting = false;
  bool get _busy => _saving || _deleting;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final code = _code.text.trim();
    final input = (_group, code, _appearance);
    if (input != _submitted) {
      _submitted = input;
      _commandId = const Uuid().v4();
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final table = await widget.onSave(_group, code, _appearance, _commandId!);
      if (mounted) Navigator.pop(context, table);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = switch (error) {
          PosApiError(code: 'TABLE_NUMBER_EXISTS') => 'TABLE_NUMBER_EXISTS',
          PosApiError(code: 'TABLE_LAYOUT_CONFLICT') => 'table_plan_conflict',
          PosApiError(status: 401) ||
          FormatException(
            message: 'WRONG_REGISTER_SESSION',
          ) => 'SIGN_IN_REQUIRED',
          PosApiError(status: 402) => 'READ_ONLY',
          PosApiError(status: 403) => 'table_plan_access_denied',
          PosApiError(status: 404) => 'table_plan_group_missing',
          _ => 'table_edit_failed',
        };
      });
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      if (await widget.onDelete() && mounted) Navigator.pop(context);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(context.seatingText('table_edit')),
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
                initialValue: _group,
                isExpanded: true,
                items: [
                  for (final group in widget.groups)
                    DropdownMenuItem(value: group.id, child: Text(group.name)),
                ],
                onChanged: _busy
                    ? null
                    : (group) => setState(() => _group = group!),
              ),
              AppTextFormField(
                controller: _code,
                label: context.seatingKey('table_number'),
                enabled: !_busy,
                validator: (value) {
                  final length = value?.trim().length ?? 0;
                  return length == 0 || length > 30
                      ? context.seatingText('table_number_required')
                      : null;
                },
              ),
              TableAppearanceFields(
                appearance: _appearance,
                onChanged: _busy
                    ? null
                    : (appearance) => setState(() => _appearance = appearance),
              ),
            ],
          ),
        ),
      ),
      actions: dialogActions([
        TextButton.icon(
          key: const ValueKey('edit-table-delete'),
          onPressed: _busy ? null : _delete,
          icon: const Icon(Icons.delete_outline),
          label: Text('cart_delete'.tr),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        RegisterButton(
          _saving ? 'table_plan_saving' : 'save',
          onPressed: _busy ? null : _save,
        ),
      ]),
    ),
  );
}
