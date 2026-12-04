import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../core/image_resize.dart';
import '../../../core/pos_api.dart';
import '../../../helpers/helper.dart' show catalogLabel;
import '../../../shared/detail_dialog.dart';
import '../../../shared/forms/app_selection_field.dart';
import '../../../shared/forms/app_text_form_field.dart';
import '../../../shared/network_cached_image_widget.dart';
import '../manage_service.dart';
import 'manage_category_controller.dart';

class ManageCategoryEditor extends StatefulWidget {
  const ManageCategoryEditor({super.key, required this.controller, this.row});

  final ManageCategoryController controller;
  final Json? row;

  @override
  State<ManageCategoryEditor> createState() => _ManageCategoryEditorState();
}

class _ManageCategoryEditorState extends State<ManageCategoryEditor> {
  final _form = GlobalKey<FormState>();
  final _deleteKey = const Uuid().v4();
  late final _name = TextEditingController(
    text: row?['name_km'] as String? ?? row?['name'] as String? ?? '',
  );
  late final _english = TextEditingController(text: row?['name_en'] as String?);
  late final _chinese = TextEditingController(text: row?['name_zh'] as String?);
  late final _order = TextEditingController(text: '${row?['sort_order'] ?? 0}');
  late String? _parent = widget.row == null
      ? c.parent.value
      : row?['parent_id'] as String?;
  late String? _revenue = row?['default_revenue_group'] as String?;
  late String? _series = row?['product_code_series_id'] as String?;
  late bool _active = row?['is_active'] != 0 && row?['is_active'] != false;
  String? _lastBody, _saveKey, _error, _uploadedPhoto;
  bool _busy = false, _removePhoto = false, _stale = false;
  Uint8List? _photo;

  ManageCategoryController get c => widget.controller;
  Json? get row => widget.row;
  String? get _id => row?['id'] as String?;
  bool get _canSave => c.canEdit && !_busy && !_stale;

  @override
  void dispose() {
    for (final input in [_name, _english, _chinese, _order]) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _perform(Future<void> Function() work) async {
    if (!_canSave) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (failure) {
      if (!mounted) return;
      final stale =
          failure is PosApiError &&
          const {'CATEGORY_CHANGED', 'STATE_CONFLICT'}.contains(failure.code);
      setState(() {
        _stale = stale;
        _error = failure is PosApiError && failure.code == 'CATEGORY_IN_USE'
            ? 'manage_category_in_use'.tr
            : manageError(failure);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_form.currentState?.validate() != true) return;
    await _perform(() async {
      if (_photo case final bytes?) {
        _uploadedPhoto ??= await c.service.upload(bytes);
      }
      final body = <String, dynamic>{
        'name_km': _name.text.trim(),
        'name_en': _english.text.trim(),
        'name_zh': _chinese.text.trim(),
        'parent_id': _parent,
        'sort_order': int.parse(_order.text.trim()),
        'is_active': _active,
        'default_revenue_group': _revenue,
        'product_code_series_id': _series,
        if (_uploadedPhoto != null || _removePhoto) 'media_id': _uploadedPhoto,
        if (row != null) 'revision': row!['revision'],
      };
      final signature = jsonEncode(body);
      if (_lastBody != signature) {
        _lastBody = signature;
        _saveKey = const Uuid().v4();
      }
      await c.service.saveCategory(_id, body, _saveKey!);
    });
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('manage_delete_category'.tr),
        content: Text(
          'manage_delete_category_confirm'.trParams({
            'name': catalogLabel(row!),
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text('cart_delete'.tr),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _perform(() async {
      await c.service.deleteCategory(
        _id!,
        row!['revision'] as String,
        _deleteKey,
      );
    });
  }

  Future<void> _pickPhoto() async {
    if (!_canSave) return;
    setState(() => _busy = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      final bytes = await resizeToPng(file.path, maxEdge: 900);
      if (!mounted) return;
      setState(() {
        _photo = bytes;
        _removePhoto = false;
        _uploadedPhoto = null;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'customer_photo_unreadable'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _select(
    String label,
    String? value,
    Map<String, String> options,
    String emptyLabel,
    ValueChanged<String?> change,
  ) => AppSelectionField<String>(
    label: label,
    initialValue: value ?? '',
    isExpanded: true,
    items: [
      DropdownMenuItem(value: '', child: Text(emptyLabel.tr)),
      for (final option in options.entries)
        DropdownMenuItem(
          value: option.key,
          child: Text(option.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: _canSave
        ? (selected) => setState(() => change(selected == '' ? null : selected))
        : null,
  );

  Widget _nameField(
    TextEditingController input,
    String label, {
    bool required = false,
  }) => AppTextFormField(
    controller: input,
    label: label,
    maxLength: 250,
    enabled: _canSave,
    validator: required
        ? (value) => value?.trim().isNotEmpty == true
              ? null
              : 'manage_category_name_required'.tr
        : null,
  );

  @override
  Widget build(BuildContext context) => Obx(() {
    final tree = c.tree.value;
    final excluded = _id == null ? <String>{} : tree.sectionIds(_id!);
    final parents = {
      for (final category in tree.nodes)
        if (!excluded.contains(category['id']))
          category['id'] as String: c.pathLabel(category['id'] as String),
    };
    if (_parent != null) {
      parents.putIfAbsent(_parent!, () => 'manage_current_selection'.tr);
    }
    final revenue = {
      for (final group in c.revenueGroups)
        if (group['enabled'] == true || group['id'] == _revenue)
          group['id'] as String: group['name'] as String,
    };
    if (_revenue != null) {
      revenue.putIfAbsent(_revenue!, () => 'manage_current_selection'.tr);
    }
    final series = {
      for (final option in c.productCodeSeries)
        option['id'] as String: option['name'] as String,
    };
    if (_series != null) {
      series.putIfAbsent(_series!, () => 'manage_current_selection'.tr);
    }
    final url = _removePhoto ? null : row?['image_url'] as String?;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: ResponsiveFormDialog(
        canPop: !_busy,
        title: Text(
          (_id == null ? 'manage_add_category' : 'manage_edit_category').tr,
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Row(
                    spacing: 12,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox.square(
                          dimension: 62,
                          child: switch (_photo) {
                            final bytes? => Image.memory(
                              bytes,
                              fit: BoxFit.cover,
                            ),
                            null => NetworkCachedImageWidget(imageUrl: url),
                          },
                        ),
                      ),
                      Expanded(
                        child: Wrap(
                          spacing: 4,
                          children: [
                            OutlinedButton(
                              onPressed: _canSave ? _pickPhoto : null,
                              child: Text('customer_upload_photo'.tr),
                            ),
                            if (_photo != null || url != null)
                              IconButton(
                                tooltip: 'customer_remove_photo'.tr,
                                onPressed: _canSave
                                    ? () => setState(() {
                                        _photo = null;
                                        _uploadedPhoto = null;
                                        _removePhoto = true;
                                      })
                                    : null,
                                icon: const Icon(Icons.close),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  _nameField(_name, 'pd_name_km', required: true),
                  _nameField(_english, 'pd_name_en'),
                  _nameField(_chinese, 'pd_name_zh'),
                  _select(
                    'manage_category_parent',
                    _parent,
                    parents,
                    'manage_category_root',
                    (value) => _parent = value,
                  ),
                  AppTextFormField(
                    controller: _order,
                    label: 'manage_category_sort_order',
                    enabled: _canSave,
                    keyboardType: TextInputType.number,
                    validator: (input) {
                      final order = int.tryParse(input?.trim() ?? '');
                      return order == null || order < 0 || order > 100000000000
                          ? 'manage_category_order_invalid'.tr
                          : null;
                    },
                  ),
                  Text(
                    'manage_category_defaults'.tr,
                    style: theme.textTheme.titleSmall,
                  ),
                  _select(
                    'manage_category_revenue_group',
                    _revenue,
                    revenue,
                    'manage_category_inherit',
                    (value) => _revenue = value,
                  ),
                  _select(
                    'manage_category_code_series',
                    _series,
                    series,
                    'manage_category_inherit',
                    (value) => _series = value,
                  ),
                  SwitchListTile(
                    title: Text('manage_category_active'.tr),
                    contentPadding: EdgeInsets.zero,
                    value: _active,
                    onChanged: _canSave
                        ? (value) => setState(() => _active = value)
                        : null,
                  ),
                  if (_busy) const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
        ),
        actions: [
          if (_error case final String error)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (_id != null)
            IconButton(
              tooltip: 'manage_delete_category'.tr,
              onPressed: _canSave ? _delete : null,
              icon: const Icon(Icons.delete_outline),
              color: theme.colorScheme.error,
            ),
          TextButton(
            onPressed: _busy
                ? null
                : () => Navigator.pop(context, _stale ? false : null),
            child: Text((_stale ? 'refresh' : 'cancel').tr),
          ),
          FilledButton(
            onPressed: _canSave ? _save : null,
            child: Text('save'.tr),
          ),
        ],
      ),
    );
  });
}
