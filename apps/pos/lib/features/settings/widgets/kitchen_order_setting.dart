import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../../shared/detail_dialog.dart';
import 'package:get/get.dart' show Trans;

import '../../../core/pos_api.dart';
import '../../../core/register_database.dart';
import '../../printing/kitchen_order_store.dart';
import '../../printing/receipt_printer.dart';
import '../../printing/receipt_renderer.dart';
import '../../printing/templates/kitchen_order.dart';
import '../setting_controller.dart';
import '../setting_services.dart';
import 'ticket_sample_button.dart';
import 'template_profile_button.dart';

class KitchenOrderSetting extends StatefulWidget {
  const KitchenOrderSetting({super.key, required this.controller});
  final SettingController controller;
  @override
  State<KitchenOrderSetting> createState() => _KitchenOrderSettingState();
}

class _KitchenOrderSettingState extends State<KitchenOrderSetting> {
  late final service = widget.controller.service;
  late final scope = service.scope;
  late final store = KitchenOrderStore(service.register.database);
  late final loaded = store.template(scope);
  @override
  Widget build(BuildContext context) => FutureBuilder<KitchenOrderTemplate>(
    future: loaded,
    builder: (context, snapshot) {
      if (service.register.paired.value || snapshot.hasError) {
        return ResponsiveFormDialog(
          title: Text('kot_settings'.tr),
          content: Text(
            snapshot.hasError
                ? snapshot.error.toString()
                : 'kot_host_settings'.tr,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('close'.tr),
            ),
          ],
        );
      }
      if (!snapshot.hasData) {
        return DetailDialog(title: 'kot_settings'.tr,
          child: const SizedBox(width: 900, height: 680,
            child: Center(child: CircularProgressIndicator())));
      }
      return _KitchenEditor(
        initial: snapshot.requireData,
        service: service,
        store: store,
        scope: scope,
        profile:
            service.register.context['profile']['name'] as String? ?? 'POS',
        cashier: service.register.operator.value?.displayName ?? 'Dara',
        timezone:
            service.register.context['business']?['timezone'] as String? ??
            'UTC',
        save: (settings, targets) => service.saveHostTemplates(
          scope,
          targets,
          (destination) => store.save(destination, settings),
        ),
      );
    },
  );
}

class _KitchenEditor extends StatefulWidget {
  const _KitchenEditor({
    required this.initial,
    required this.service,
    required this.store,
    required this.scope,
    required this.profile,
    required this.cashier,
    required this.timezone,
    required this.save,
  });
  final SettingService service;
  final KitchenOrderTemplate initial;
  final KitchenOrderStore store;
  final String scope;
  final String profile, cashier, timezone;
  final Future<void> Function(KitchenOrderTemplate, TemplateProfileTargets)
  save;
  @override
  State<_KitchenEditor> createState() => _KitchenEditorState();
}

class _KitchenEditorState extends State<_KitchenEditor> {
  late String title = widget.initial.title, language = widget.initial.language;
  late bool showTitle = widget.initial.showTitle;
  late int size = widget.initial.rowSize;
  late bool actual = widget.initial.actualPrinter;
  late String voidLabel = widget.initial.voidLabel;
  late String dateFormat = widget.initial.dateFormat;
  late bool strikeDeletedItems = widget.initial.strikeDeletedItems;
  late final fields = {...widget.initial.fields};
  late final failures = widget.store.failedJobs(widget.scope);
  bool saving = false;
  TemplateProfileTargets targets = const TemplateProfileTargets();
  String? error;
  final submittedAt = DateTime.now();
  late final stationName = widget.store.db.stationName();
  Timer? debounce;
  late Future<Uint8List> preview = renderPreview();
  bool get canSave => !saving && (!showTitle || title.trim().isNotEmpty);

  KitchenOrderTemplate get draft => KitchenOrderTemplate(
    title: title.trim(),
    showTitle: showTitle,
    language: language,
    rowSize: size,
    actualPrinter: actual,
    voidLabel: voidLabel,
    dateFormat: dateFormat,
    strikeDeletedItems: strikeDeletedItems,
    fields: fields,
  );

  Future<RenderedReceipt> render(
    KitchenOrderTemplate settings,
    PrinterGeometry geometry, [
    String? printerName,
  ]) async => ReceiptRenderer().render(
    data: settings.sample(
      printerName: printerName,
      submittedAt: submittedAt,
      stationName: await stationName,
      profile: widget.profile,
      cashier: widget.cashier,
      timezone: widget.timezone,
    ),
    layout: settings.layout,
    printer: geometry,
  );

  Future<Uint8List> renderPreview() async {
    final image = await render(
      draft,
      const PrinterGeometry(dpi: 203, widthDots: 576),
    );
    try {
      return await image.png();
    } finally {
      image.dispose();
    }
  }

  void edit(VoidCallback change) {
    setState(change);
    debounce?.cancel();
    debounce = Timer(
      const Duration(milliseconds: 180),
      () => setState(() {
        preview = renderPreview();
      }),
    );
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  Future<void> save() async {
    if (!canSave) return;
    setState(() => saving = true);
    try {
      await widget.save(draft, targets);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e.toString();
        });
      }
    }
  }

  Widget controls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      TextFormField(
        initialValue: title,
        maxLength: 80,
        enabled: showTitle && !saving,
        decoration: InputDecoration(labelText: 'kot_title'.tr),
        onChanged: (v) => edit(() => title = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('kot_show_title'.tr),
        value: showTitle,
        onChanged: saving ? null : (value) => edit(() => showTitle = value),
      ),
      DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: language,
        decoration: InputDecoration(labelText: 'receipt_product_language'.tr),
        items: const [
          DropdownMenuItem(value: 'km', child: Text('ខ្មែរ')),
          DropdownMenuItem(value: 'en', child: Text('English')),
        ],
        onChanged: (v) => edit(() => language = v!),
      ),
      DropdownButtonFormField<int>(
        isExpanded: true,
        initialValue: size,
        decoration: InputDecoration(labelText: 'kot_row_size'.tr),
        items: [
          for (var i = 8; i <= 24; i++)
            DropdownMenuItem(value: i, child: Text('$i pt')),
        ],
        onChanged: (v) => edit(() => size = v!),
      ),
      TextFormField(
        initialValue: voidLabel,
        maxLength: 80,
        decoration: InputDecoration(
          labelText: 'kot_void_label'.tr,
          hintText: 'VOID',
        ),
        onChanged: (v) => edit(() => voidLabel = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('kot_strike_deleted'.tr),
        value: strikeDeletedItems,
        onChanged: (v) => edit(() => strikeDeletedItems = v),
      ),
      for (final field in KitchenField.values) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('kot_${field.name}'.tr),
          value: fields.contains(field),
          onChanged: (value) => edit(() {
            if (value) {
              fields.add(field);
            } else {
              fields.remove(field);
            }
          }),
        ),
        if (field == KitchenField.date && fields.contains(field))
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: dateFormat,
            decoration: InputDecoration(labelText: 'kot_date_format'.tr),
            items: [
              for (final format in KitchenOrderTemplate.dateFormats.entries)
                DropdownMenuItem(value: format.key, child: Text(format.value)),
            ],
            onChanged: (value) => edit(() => dateFormat = value!),
          ),
      ],
      if (fields.contains(KitchenField.printer))
        DropdownButtonFormField<bool>(
          isExpanded: true,
          initialValue: actual,
          decoration: InputDecoration(labelText: 'kot_printer_source'.tr),
          items: [
            DropdownMenuItem(value: false, child: Text('kot_logical_name'.tr)),
            DropdownMenuItem(value: true, child: Text('kot_actual_name'.tr)),
          ],
          onChanged: (v) => edit(() => actual = v!),
        ),
      if (error != null) Text(error!),
      StreamBuilder<List<KitchenPrintJob>>(
        stream: failures,
        builder: (ctx, snapshot) => Column(
          children: [
            for (final job in snapshot.data ?? <KitchenPrintJob>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  jsonObjectFromString(job.payload)['printer_name'] as String,
                ),
                subtitle: Text(
                  [
                    if (job.device != null)
                      ReceiptPrinterSettings.fromJson(
                        jsonObjectFromString(job.device!),
                      ).displayName,
                    '${jsonObjectFromString(job.payload)['bill_id']}',
                    job.error?.tr ?? '',
                    'kot_check_before_retry'.tr,
                  ].join('\n'),
                ),
                trailing: IconButton(
                  tooltip: 'retry'.tr,
                  icon: const Icon(Icons.refresh),
                  onPressed: () => widget.store.retry(widget.scope, job.id),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget paper() => Column(
    children: [
      Text('kot_preview'.tr, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 8),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        alignment: Alignment.topCenter,
        child: FutureBuilder<Uint8List>(
          future: preview,
          builder: (_, result) {
            if (result.hasError) return Text('receipt_preview_failed'.tr);
            if (!result.hasData) return const CircularProgressIndicator();
            return Material(
              elevation: 2,
              color: Colors.white,
              child: Image.memory(
                result.requireData,
                width: 80 * 3.78,
                gaplessPlayback: true,
                semanticLabel: 'kot_preview'.tr,
              ),
            );
          },
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => DetailDialog(
    title: 'kot_settings'.tr,
    canPop: !saving,
    child: SizedBox(
      width: 900,
      height: 680,
      child: Column(
        children: [
          if (!usesFullScreenDetail(context)) ListTile(
            title: Text(
              'kot_settings'.tr,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            subtitle: Text(widget.profile),
          ),
          const Divider(height: 1),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) {
                if (box.maxWidth < 660) {
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [controls(), const SizedBox(height: 20), paper()],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: controls(),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: paper(),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: TemplateActionBar(
              selector: TemplateProfileButton(
                hostLocal: true,
                service: widget.service,
                scope: widget.scope,
                targets: targets,
                onChanged: saving ? null : (v) => setState(() => targets = v),
              ),
              children: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(context),
                  child: Text('cancel'.tr),
                ),
                TicketSampleButton(
                  onPrint: !canSave
                      ? null
                      : () async {
                          final settings = draft;
                          await widget.service.printTicketSample(
                            expectedScope: widget.scope,
                            printerType: 'KOT Printer',
                            widthMm: 80,
                            render: (geometry, logical, device) => render(
                              settings,
                              geometry,
                              settings.actualPrinter ? device : logical,
                            ),
                          );
                          return true;
                        },
                ),
                FilledButton(
                  onPressed: canSave ? save : null,
                  child: Text('save'.tr),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
