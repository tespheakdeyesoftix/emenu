import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../product_detail_controller.dart';

typedef ProductFields = List<Widget> Function(
  BuildContext context,
  Json draft,
  VoidCallback rebuild,
);
Future<void> editProductSection(
  BuildContext context,
  ProductDetailController c, {
  required String title,
  required String section,
  required Json initial,
  required ProductFields fields,
  Json Function(Json)? submit,
  String saveLabel = 'save',
  bool Function(Json)? canSubmit,
}) async {
  if (!c.editable) return;
  c.editError.value = null;
  final editor = _Editor(
    c,
    title,
    section,
    jsonObject(jsonDecode(jsonEncode(initial))),
    c.data.value!['revision'] as String,
    fields,
    submit,
    saveLabel,
    canSubmit,
  );
  if (MediaQuery.sizeOf(context).width < 600) {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .85,
          ),
          child: editor,
        ),
      ),
    );
  } else {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 510,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * .85,
            ),
            child: editor,
          ),
        ),
      ),
    );
  }
}

class _Editor extends StatefulWidget {
  const _Editor(
    this.c,
    this.title,
    this.section,
    this.draft,
    this.revision,
    this.fields,
    this.submit,
    this.saveLabel,
    this.canSubmit,
  );
  final ProductDetailController c;
  final String title, section, revision;
  final Json draft;
  final ProductFields fields;
  final Json Function(Json)? submit;
  final String saveLabel;
  final bool Function(Json)? canSubmit;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final form = GlobalKey<FormState>();
  Future<void> save() async {
    if (form.currentState?.validate() != true) return;
    final ok = await widget.c.save(
      widget.section,
      widget.submit?.call(widget.draft) ?? widget.draft,
      widget.revision,
    );
    if (ok && mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = widget.c;
    if (!c.service.allowed) return const SafeArea(child: CloseButton());
    return PopScope(
      canPop: !c.saving.value,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title.tr,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (!c.saving.value) const CloseButton(),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 14,
                    children: widget.fields(context, widget.draft, () {
                      if (mounted) setState(() {});
                    }),
                  ),
                ),
              ),
            ),
            if (c.editError.value case final String error)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: c.stale.value
                    ? () async {
                        Navigator.pop(context);
                        await c.reload();
                      }
                    : c.editable &&
                          (widget.canSubmit?.call(widget.draft) ?? true)
                    ? save
                    : null,
                child: Text(
                  (c.stale.value
                          ? 'refresh'
                          : c.saving.value
                          ? 'pd_saving'
                          : widget.saveLabel)
                      .tr,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  });
}

Widget editText(
  Json row,
  String key,
  String label, {
  bool required = false,
  bool numeric = false,
  bool signed = false,
  int lines = 1,
  int? maxLength,
  String? currency,
  bool optional = false,
  Widget? suffixIcon,
}) {
  return TextFormField(
    key: ValueKey('${row['id'] ?? ''}-$key'),
    initialValue: row[key]?.toString() ?? '',
    decoration: InputDecoration(
      labelText: label.tr,
      suffixText: currency,
      suffixIcon: suffixIcon,
    ),
    maxLines: lines,
    maxLength: maxLength,
    keyboardType: numeric
        ? TextInputType.numberWithOptions(
            decimal: currency != 'KHR',
            signed: signed,
          )
        : null,
    validator: (raw) {
      final s = raw?.trim() ?? '';
      if (required && s.isEmpty) return 'pd_required'.tr;
      if (numeric && (!optional || s.isNotEmpty)) {
        final pattern = currency == 'KHR' ? r'^\d+$' : r'^\d+(\.\d{1,2})?$';
        final digits = signed && s.startsWith('-') ? s.substring(1) : s;
        if (!RegExp(pattern).hasMatch(digits) ||
            double.tryParse(s)?.isFinite != true) {
          return 'pd_valid_amount'.tr;
        }
      }
      return null;
    },
    onChanged: (v) => row[key] = numeric
        ? (num.tryParse(v.trim()) ?? (v.isEmpty ? null : v))
        : v,
  );
}

Widget editSwitch(Json row, String key, String label, VoidCallback rebuild) =>
    SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: Text(label.tr),
      value: row[key] == true || row[key] == 1,
      onChanged: (v) {
        row[key] = v;
        rebuild();
      },
    );
String optionName(Json row) {
  final local = Get.locale?.languageCode == 'en'
      ? row['labelEn']
      : row['labelKm'];
  return [local, row['labelKm'], row['labelEn'], row['id']]
      .whereType<String>()
      .firstWhere((s) => s.trim().isNotEmpty, orElse: () => '—');
}
