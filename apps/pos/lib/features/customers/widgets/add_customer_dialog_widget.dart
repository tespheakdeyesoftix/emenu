import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../shared/detail_dialog.dart';

import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/dialog_action_bar.dart';
import '../../../core/pos_api.dart';
import '../../../core/image_resize.dart';
import '../../../shared/customer_avatar.dart';
import '../../../shared/forms/app_selection_field.dart';
import '../../../shared/forms/app_text_form_field.dart';
import '../../../shared/forms/form_photo_picker.dart';
import '../../../shared/surface_card.dart';
import '../customer_service.dart';

class AddCustomerDialogWidget extends StatefulWidget {
  const AddCustomerDialogWidget({
    super.key,
    required this.service,
    this.customer,
    this.initial,
  });

  final CustomerService service;
  final Json? customer;
  final Json? initial;

  @override
  State<AddCustomerDialogWidget> createState() => _AddCustomerDialogState();
}

class _AddCustomerDialogState extends State<AddCustomerDialogWidget> {
  static const _genderLabels = {
    'Male': 'customer_male',
    'Female': 'customer_female',
  };

  final _form = GlobalKey<FormState>();
  final _submitError = GlobalKey();
  late final _inputs = {
    for (final key in [
      'name',
      'customer_code',
      'address',
      'phone_number',
      'email',
      'external_reference',
    ])
      key: TextEditingController(text: _initialValue(key)),
  };
  late String _group = _initialValue('customer_group_id');
  late String _gender = _initialValue('gender');
  late String _birthDate = _initialValue('dob');
  late bool _membership = _initialMembership;
  late bool _allowCredit = _initialAllowCredit;
  Uint8List? _pickedPhoto;
  bool _removePhoto = false;
  bool _pickingPhoto = false;
  String? _photoError;
  List<Json> _groups = [];
  bool _loadingGroups = false;
  bool _saving = false;
  String? _groupError;
  String? _error;
  String? _savePayload;
  String? _saveKey;
  late final String _deleteKey = const Uuid().v4();
  late final bool _editable;

  String? get _id => widget.customer?['id'] as String?;
  String _initialValue(String key) =>
      (widget.customer ?? widget.initial)?[key] as String? ?? '';
  bool get _initialMembership =>
      widget.customer?['is_membership'] == 1 ||
      widget.customer?['is_membership'] == true;
  bool get _initialAllowCredit =>
      widget.customer?['allow_credit'] == 1 ||
      widget.customer?['allow_credit'] == true;
  bool get _hasPhoto =>
      !_removePhoto &&
      (_pickedPhoto != null ||
          _initialValue('photo').isNotEmpty ||
          widget.customer?['has_uploaded_photo'] == 1 ||
          widget.customer?['has_uploaded_photo'] == true);

  @override
  void initState() {
    super.initState();
    _editable = widget.service.canWrite;
    if (_editable) _loadGroups();
  }

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  String _errorMessage(Object error) => switch (error) {
    PosApiError() => error.message,
    FormatException() => error.message.tr,
    _ => 'LOCAL_ERROR'.tr,
  };

  Future<void> _loadGroups() async {
    setState(() {
      _loadingGroups = true;
      _groupError = null;
    });
    try {
      final groups = await widget.service.groups();
      if (mounted) setState(() => _groups = groups);
    } catch (error) {
      if (mounted) setState(() => _groupError = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _loadingGroups = false);
    }
  }

  Future<void> _save() async {
    if (_saving || _pickingPhoto) return;
    final invalidFields = _form.currentState!.validateGranularly();
    if (invalidFields.isNotEmpty) {
      final first = invalidFields.first;
      ExpansibleController.maybeOf(first.context)?.expand();
      _reveal(() => first.mounted ? first.context : null);
      return;
    }
    final values = {
      for (final entry in _inputs.entries) entry.key: entry.value.text.trim(),
      'customer_group_id': _group,
      'gender': _gender,
      'dob': _birthDate,
    };
    final fields = <String, dynamic>{
      for (final entry in values.entries)
        if (_id == null || entry.value != _initialValue(entry.key))
          entry.key: entry.value.isEmpty ? null : entry.value,
      if (_membership != _initialMembership) 'is_membership': _membership,
      if (_allowCredit != _initialAllowCredit) 'allow_credit': _allowCredit,
      if (_pickedPhoto case final bytes?)
        'photo_upload': {
          'content_type': 'image/png',
          'image': base64Encode(bytes),
        }
      else if (_removePhoto)
        'photo': null,
    };
    if (fields.isEmpty) {
      Navigator.pop(context, widget.customer);
      return;
    }
    final payload = jsonEncode(fields);
    if (payload != _savePayload) {
      _savePayload = payload;
      _saveKey = const Uuid().v4();
    }
    await _submit(() => widget.service.save(_id, fields, _saveKey!));
  }

  Future<void> _pickPhoto() async {
    if (_saving || _pickingPhoto) return;
    setState(() {
      _pickingPhoto = true;
      _photoError = null;
    });
    try {
      final file = await pickFormPhoto(context);
      if (file == null || !mounted) return;
      final photo = await resizeToPng(file.path, maxEdge: 240);
      if (mounted) {
        setState(() {
          _pickedPhoto = photo;
          _removePhoto = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _photoError = 'customer_photo_unreadable');
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  Future<void> _pickBirthDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final first = DateTime(1);
    final current = DateTime.tryParse(_birthDate);
    final picked = await showDatePicker(
      context: context,
      helpText: 'customer_birth_date'.tr,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      calendarDelegate: const _CustomerDateDelegate(),
      firstDate: first,
      lastDate: today,
      initialDate:
          current != null && !current.isBefore(first) && !current.isAfter(today)
          ? current
          : today,
    );
    if (mounted && picked != null) {
      setState(() => _birthDate = picked.toIso8601String().substring(0, 10));
    }
  }

  Future<void> _delete() async {
    final id = _id;
    if (id == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('customer_delete'.tr),
        content: Text(
          'customer_delete_confirm'.trParams({'name': _initialValue('name')}),
        ),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('cart_delete'.tr),
          ),
        ]),
      ),
    );
    if (!mounted || confirmed != true) return;
    await _submit(() async {
      await widget.service.delete(id, _deleteKey);
      return null;
    });
  }

  Future<void> _submit(Future<Json?> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await action();
      if (mounted) Navigator.pop(context, result);
    } catch (error) {
      if (mounted) {
        setState(() => _error = _errorMessage(error));
        _reveal(() => _submitError.currentContext);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _reveal(BuildContext? Function() target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = target();
      if (context == null || !context.mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.1,
        duration: const Duration(milliseconds: 180),
      );
    });
  }

  Widget _textField(
    String key,
    String label,
    int limit,
    TextInputType type,
    bool enabled, {
    String? requiredError,
    int lines = 1,
  }) => AppTextFormField(
    controller: _inputs[key],
    enabled: enabled,
    maxLines: lines,
    maxLength: limit,
    keyboardType: type,
    decoration: InputDecoration(
      labelText: '${label.tr}${requiredError == null ? '' : ' *'}',
      counterText: '',
    ),
    validator: requiredError == null
        ? null
        : (value) => (value ?? '').trim().isEmpty ? requiredError.tr : null,
  );

  Widget _photoField(bool enabled) => Row(
    spacing: 12,
    children: [
      CustomerAvatar(
        customer: _removePhoto ? null : widget.customer,
        preview: _pickedPhoto,
        size: 64,
      ),
      if (_editable)
        Expanded(
          child: Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.file_upload_outlined),
                label: Text('customer_upload_photo'.tr),
                onPressed: enabled ? _pickPhoto : null,
              ),
              if (_hasPhoto)
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'customer_remove_photo'.tr,
                  onPressed: enabled
                      ? () => setState(() {
                          _pickedPhoto = null;
                          _removePhoto = _id != null;
                          _photoError = null;
                        })
                      : null,
                ),
            ],
          ),
        ),
    ],
  );

  Widget _genderField(bool enabled) => AppSelectionField<String>(
    key: ValueKey(_gender),
    initialValue: _genderLabels.containsKey(_gender) ? _gender : null,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: 'customer_gender'.tr,
      suffixIcon: enabled && _gender.isNotEmpty
          ? IconButton(
              icon: const Icon(Icons.clear),
              tooltip: 'customer_clear_gender'.tr,
              onPressed: () => setState(() => _gender = ''),
            )
          : null,
    ),
    items: [
      for (final item in _genderLabels.entries)
        DropdownMenuItem(value: item.key, child: Text(item.value.tr)),
    ],
    onChanged: enabled
        ? (value) => setState(() => _gender = value ?? '')
        : null,
  );

  Widget _dateField(bool enabled) {
    final date = DateTime.tryParse(_birthDate);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: enabled ? _pickBirthDate : null,
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'customer_birth_date'.tr,
                prefixIcon: const Icon(Icons.calendar_today_outlined),
                enabled: enabled,
              ),
              isEmpty: _birthDate.isEmpty,
              child: Text(
                date == null ? _birthDate : _CustomerDateDelegate.label(date),
              ),
            ),
          ),
        ),
        if (enabled && _birthDate.isNotEmpty)
          IconButton(
            tooltip: 'shift_clear_date'.tr,
            onPressed: () => setState(() => _birthDate = ''),
            icon: const Icon(Icons.clear),
          ),
      ],
    );
  }

  Widget _fieldPair(Widget first, Widget second) => LayoutBuilder(
    builder: (_, constraints) {
      if (constraints.maxWidth < 460) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [first, second],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Expanded(child: first),
          Expanded(child: second),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = _editable && !_saving && !_pickingPhoto;
    final groupOptions = {
      '': 'customer_no_group'.tr,
      if (_group.isNotEmpty)
        _group: widget.customer?['customer_group_name'] as String? ?? _group,
      for (final row in _groups) row['id'] as String: row['name'] as String,
    };
    return PopScope(
      canPop: !_saving,
      child: ResponsiveFormDialog(
        canPop: !_saving,
        title: Text(
          (_id == null
                  ? 'add_customer'
                  : _editable
                  ? 'customer_edit'
                  : 'customer_details')
              .tr,
        ),
        content: SizedBox(
          width: 580,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  if (_saving || _pickingPhoto) const LinearProgressIndicator(),
                  if (_error case final String error)
                    Semantics(
                      key: _submitError,
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  _CustomerFormSection(
                    title: 'customer_personal_details',
                    icon: Icons.person_outline,
                    children: [
                      _photoField(enabled),
                      if (_photoError case final error?)
                        Text(
                          error.tr,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      _textField(
                        'name',
                        'customer_name',
                        120,
                        TextInputType.name,
                        enabled,
                        requiredError: 'customer_name_required',
                      ),
                      _fieldPair(_genderField(enabled), _dateField(enabled)),
                    ],
                  ),
                  _CustomerFormSection(
                    title: 'customer_contact_details',
                    icon: Icons.contact_phone_outlined,
                    initiallyExpanded:
                        _id != null ||
                        const [
                          'phone_number',
                          'email',
                          'address',
                        ].any((key) => _initialValue(key).isNotEmpty),
                    children: [
                      _fieldPair(
                        _textField(
                          'phone_number',
                          'customer_phone',
                          50,
                          TextInputType.phone,
                          enabled,
                        ),
                        _textField(
                          'email',
                          'customer_email',
                          254,
                          TextInputType.emailAddress,
                          enabled,
                        ),
                      ),
                      _textField(
                        'address',
                        'customer_address',
                        1000,
                        TextInputType.streetAddress,
                        enabled,
                        lines: 2,
                      ),
                    ],
                  ),
                  _CustomerFormSection(
                    title: 'customer_account_details',
                    icon: Icons.badge_outlined,
                    initiallyExpanded: _id != null,
                    children: [
                      AppSelectionField<String>(
                        label: 'customer_group',
                        initialValue: _group,
                        isExpanded: true,
                        items: [
                          for (final entry in groupOptions.entries)
                            DropdownMenuItem(
                              value: entry.key,
                              child: Text(
                                entry.value,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged:
                            enabled && !_loadingGroups && _groupError == null
                            ? (value) => setState(() => _group = value ?? '')
                            : null,
                      ),
                      if (_loadingGroups) const LinearProgressIndicator(),
                      if (_groupError case final String error)
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                error,
                                style: TextStyle(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: enabled ? _loadGroups : null,
                              tooltip: 'refresh'.tr,
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                      _fieldPair(
                        CheckboxListTile(
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          title: Text('customer_membership'.tr),
                          value: _membership,
                          onChanged: enabled
                              ? (value) =>
                                    setState(() => _membership = value ?? false)
                              : null,
                        ),
                        CheckboxListTile(
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          title: Text('customer_allow_credit'.tr),
                          value: _allowCredit,
                          onChanged: enabled
                              ? (value) => setState(
                                  () => _allowCredit = value ?? false,
                                )
                              : null,
                        ),
                      ),
                      _fieldPair(
                        _textField(
                          'customer_code',
                          'customer_code',
                          120,
                          TextInputType.text,
                          enabled,
                          requiredError: _membership
                              ? 'customer_member_code_required'
                              : null,
                        ),
                        _textField(
                          'external_reference',
                          'customer_reference',
                          120,
                          TextInputType.text,
                          enabled,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          if (_editable &&
              widget.customer != null &&
              widget.service.canDelete(widget.customer!))
            IconButton(
              tooltip: 'customer_delete'.tr,
              onPressed: enabled ? _delete : null,
              color: theme.colorScheme.error,
              icon: const Icon(Icons.delete_outline),
            ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text((_editable ? 'cancel' : 'close').tr),
          ),
          if (_editable)
            FilledButton(
              onPressed: enabled ? _save : null,
              child: Text('save'.tr),
            ),
        ],
      ),
    );
  }
}

class _CustomerFormSection extends StatelessWidget {
  const _CustomerFormSection({
    required this.title,
    required this.icon,
    required this.children,
    this.initiallyExpanded,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final bool? initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = Text(title.tr, style: theme.textTheme.titleSmall);
    final leading = Icon(
      icon,
      size: 19,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: children,
    );
    if (initiallyExpanded case final expanded?) {
      return SurfaceCard(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          initiallyExpanded: expanded,
          maintainState: true,
          expansionAnimationStyle: AnimationStyle.noAnimation,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          collapsedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          leading: leading,
          title: label,
          children: [
            Builder(
              builder: (context) {
                final section = ExpansibleController.of(context);
                return ListenableBuilder(
                  listenable: section,
                  builder: (_, child) => ExcludeFocus(
                    excluding: !section.isExpanded,
                    child: child!,
                  ),
                  child: fields,
                );
              },
            ),
          ],
        ),
      );
    }
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              spacing: 8,
              children: [
                leading,
                Expanded(child: label),
              ],
            ),
            fields,
          ],
        ),
      ),
    );
  }
}

class _CustomerDateDelegate extends GregorianCalendarDelegate {
  const _CustomerDateDelegate();

  static String label(DateTime date) => [
    date.day.toString().padLeft(2, '0'),
    date.month.toString().padLeft(2, '0'),
    date.year.toString().padLeft(4, '0'),
  ].join('/');

  @override
  String formatMediumDate(DateTime date, MaterialLocalizations localizations) =>
      label(date);

  @override
  String formatFullDate(DateTime date, MaterialLocalizations localizations) =>
      label(date);
}
