import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../../../shared/detail_dialog.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Trans;

import '../../printing/kitchen_order_store.dart';

import '../../printing/receipt_printer.dart';
import '../../printing/receipt_renderer.dart';
import '../../printing/templates/label_sticker.dart';
import '../../sales/sale/cart_line.dart';
import '../setting_controller.dart';
import 'ticket_sample_button.dart';
import '../setting_services.dart';
import 'template_profile_button.dart';

class LabelStickerSetting extends StatefulWidget {
  const LabelStickerSetting({super.key, required this.controller});
  final SettingController controller;
  @override
  State<LabelStickerSetting> createState() => _LabelStickerSettingState();
}

class _LabelStickerSettingState extends State<LabelStickerSetting> {
  late final service = widget.controller.service;
  late final scope = service.scope;
  late final store = KitchenOrderStore(service.register.database);
  LabelSticker? settings;
  (int, int)? savedSize;
  bool custom = false;
  final form = GlobalKey<FormState>();
  Future<Uint8List>? preview;
  late final previewPrinter = firstLabelPrinter();
  final geometries = <(int, int), Future<PrinterGeometry>>{};
  String? error;
  bool saving = false;
  TemplateProfileTargets targets = const TemplateProfileTargets();

  @override
  void initState() {
    super.initState();
    if (!service.register.paired.value) load();
  }

  Future<void> load() async {
    try {
      final saved = await store.sticker(scope);

      if (!mounted) return;
      setState(() {
        custom = !LabelSticker.sizes.contains(saved.size);
        settings = saved;
        savedSize = saved.size;
        preview = render(saved);
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<RenderedReceipt> renderSample(
    LabelSticker label,
    PrinterGeometry geometry,
  ) {
    final line = label.item(
      const CartLine(
        {'code': 'C01', 'name': 'Iced coffee', 'name_km': 'កាហ្វេទឹកកក'},
        quantity: 2,
        isFree: true,
        portion: {'label': 'Large', 'label_km': 'ធំ'},
        modifiers: [
          {'label': 'Oat milk', 'label_km': 'ទឹកដោះអូត', 'prefix': 'Add'},
        ],
        note: 'Less ice',
      ),
    );
    return label.render(
      label.pages([line]).first,
      '00000000-0000-0000-0000-000000000001',
      geometry,
      saleNumber: 'INV-0001',
      tableNumber: 'A01',
    );
  }

  Future<ReceiptPrinterSettings?> firstLabelPrinter() async {
    final directory = service.printers;
    final mappings = await service.assignments();
    for (final printer in directory) {
      if (printer['printer_type'] == 'Label Printer') {
        final device = mappings[printer['id']]?.firstOrNull;
        if (device != null) return device;
      }
    }
    return null;
  }

  Future<PrinterGeometry> previewGeometry((int, int) size) async {
    final device = await previewPrinter;
    if (device != null) {
      try {
        return await WindowsReceiptPrinter()
            .geometry(device.withPaperHeight(size.$2), size.$1)
            .timeout(const Duration(seconds: 3));
      } on PlatformException catch (e) {
        // Size and media errors should also be visible in the preview.
        if (e.message != 'Cannot open selected printer' &&
            e.message != 'Printer settings unavailable' &&
            e.message != 'Cannot read printer settings' &&
            e.message != 'Cannot create printer graphics context') {
          rethrow;
        }
      } on MissingPluginException {
        // This device can still edit a template while offline.
      } on TimeoutException {
        // A disconnected Windows queue can take time to respond.
      }
    }
    return PrinterGeometry(dpi: 203, widthDots: (size.$1 * 203 / 25.4).round());
  }

  Future<Uint8List> render(LabelSticker label) async {
    final geometry = await geometries.putIfAbsent(
      label.size,
      () => previewGeometry(label.size),
    );
    final raster = await renderSample(label, geometry);
    try {
      final width = geometry.mm(label.size.$1).round();
      final height = geometry.mm(label.size.$2).round();
      final scale = math.min(1.0, 1000 / math.max(width, height));
      // Show the full sticker including the unprintable edges around the raster.
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)
        ..drawColor(Colors.white, ui.BlendMode.src)
        ..scale(scale)
        ..translate(
          geometry.hardwareLeftDots.toDouble(),
          geometry.hardwareTopDots.toDouble(),
        );
      canvas.drawPicture(raster.picture);
      final paper = RenderedReceipt(
        recorder.endRecording(),
        (width * scale).ceil(),
        (height * scale).ceil(),
        const [],
      );
      try {
        return await paper.png();
      } finally {
        paper.dispose();
      }
    } finally {
      raster.dispose();
    }
  }

  void update(Map<String, dynamic> changes) => setState(() {
    settings = LabelSticker({...settings!.toJson(), ...changes});
    preview = render(settings!);
  });

  Future<void> save() async {
    if (form.currentState?.validate() != true) return;
    setState(() => saving = true);
    try {
      if (service.scope != scope) {
        throw const FormatException('SELECTION_CHANGED');
      }
      final draft = settings!;
      await service.saveHostTemplates(
        scope,
        targets,
        (destination) => store.saveSticker(destination, draft),
      );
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

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final wide = !usesFullScreenDetail(context) && MediaQuery.sizeOf(context).width >= 760 && s != null;
    final controls = Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (service.register.paired.value)
            Text('kot_host_settings'.tr)
          else if (s != null) ...[
            DropdownButtonFormField<(int, int)>(
              initialValue: custom ? (0, 0) : s.size,
              decoration: InputDecoration(labelText: 'label_size'.tr),
              items: [
                DropdownMenuItem(
                  value: (0, 0),
                  child: Text('label_custom_size'.tr),
                ),
                for (final size in LabelSticker.sizes)
                  DropdownMenuItem(
                    value: size,
                    child: Text('${size.$1} × ${size.$2} mm'),
                  ),
              ],
              onChanged: saving
                  ? null
                  : (v) {
                      setState(() => custom = v == (0, 0));
                      if (!custom) update({'width': v!.$1, 'height': v.$2});
                    },
            ),
            if (custom)
              Row(
                spacing: 12,
                children: [
                  for (final (key, min, max, value) in [
                    ('width', 20, 200, s.size.$1),
                    ('height', 10, 300, s.size.$2),
                  ])
                    Expanded(
                      child: TextFormField(
                        initialValue: value.toString(),
                        enabled: !saving,
                        decoration: InputDecoration(
                          labelText: 'label_$key'.tr,
                          suffixText: 'mm',
                          helperText: '$min–$max mm',
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        validator: (v) =>
                            LabelSticker.dimension(v, min, max) == null
                            ? '$min–$max mm'
                            : null,
                        onChanged: (v) {
                          final n = LabelSticker.dimension(v, min, max);
                          if (n != null) update({key: n});
                        },
                      ),
                    ),
                ],
              ),
            if (savedSize != null && savedSize != s.size)
              Text(
                'label_unsaved_size'.trParams({
                  'width': '${savedSize!.$1}',
                  'height': '${savedSize!.$2}',
                }),
              ),
            for (final pair in const [
              ['top', 'bottom'],
              ['left', 'right'],
            ])
              Row(
                spacing: 12,
                children: [
                  for (final side in pair)
                    Expanded(
                      child: DropdownButtonFormField<double>(
                        key: ValueKey((side, s.size, s.margin(side))),
                        initialValue: s.margin(side),
                        decoration: InputDecoration(
                          labelText: 'label_margin_$side'.tr,
                        ),
                        items: [
                          for (
                            var half = 0;
                            half <= s.maxMargin(side) * 2;
                            half++
                          )
                            DropdownMenuItem(
                              value: half / 2,
                              child: Text('${half / 2} mm'),
                            ),
                        ],
                        onChanged: saving
                            ? null
                            : (v) => update({'margin_${side}_mm': v}),
                      ),
                    ),
                ],
              ),
            DropdownButtonFormField<String>(
              initialValue: s.language,
              decoration: InputDecoration(
                labelText: 'receipt_product_language'.tr,
              ),
              items: [
                for (final lang in ['km', 'en'])
                  DropdownMenuItem(
                    value: lang,
                    child: Text('receipt_lang_$lang'.tr),
                  ),
              ],
              onChanged: saving ? null : (v) => update({'language': v}),
            ),
            DropdownButtonFormField<int>(
              initialValue: s.fontSize,
              decoration: InputDecoration(labelText: 'label_font_size'.tr),
              items: [
                for (
                  var pt = LabelSticker.minFontSize;
                  pt <= LabelSticker.maxFontSize;
                  pt++
                )
                  DropdownMenuItem(value: pt, child: Text('$pt pt')),
              ],
              onChanged: saving ? null : (pt) => update({'font_size_pt': pt}),
            ),
            for (final (key, enabled) in [
              ('show_sale_reference', s.showSaleReference),
              ('show_table_number', s.showTableNumber),
            ])
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('label_$key'.tr),
                value: enabled,
                onChanged: saving ? null : (v) => update({key: v}),
              ),
            for (final f in LabelSticker.options)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('kot_${f.name}'.tr),
                value: s.fields.contains(f),
                onChanged: saving ? null : (v) => update({f.name: v}),
              ),
          ] else if (error == null)
            const LinearProgressIndicator(),
          if (error != null) Text(error!),
          if (error != null && s == null)
            IconButton(onPressed: load, icon: const Icon(Icons.refresh)),
        ],
      ),
    );
    final sample = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text('label_preview'.tr),
        FutureBuilder<Uint8List>(
          future: preview,
          builder: (_, snap) => snap.hasError
              ? Text(snap.error.toString())
              : snap.hasData
              ? Container(
                  color: Colors.grey.shade200,
                  padding: const EdgeInsets.all(10),
                  child: Image.memory(
                    snap.requireData,
                    height: wide ? 280 : 160,
                    fit: BoxFit.contain,
                  ),
                )
              : const LinearProgressIndicator(),
        ),
      ],
    );
    return ResponsiveFormDialog(
      canPop: !saving,
      constraints: BoxConstraints(maxWidth: wide ? 960 : 560),
      scrollable: !wide,
      title: Text('label_settings'.tr),
      content: wide
          ? SizedBox(
              width: 880,
              height: 580,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 20,
                children: [
                  Expanded(child: SingleChildScrollView(child: controls)),
                  const VerticalDivider(width: 1),
                  Expanded(child: SingleChildScrollView(child: sample)),
                ],
              ),
            )
          : SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [controls, if (s != null) sample],
              ),
            ),
      actions: [
        if (s != null)
          TemplateProfileButton(
            hostLocal: true,
            service: service,
            scope: scope,
            targets: targets,
            onChanged: saving ? null : (v) => setState(() => targets = v),
          ),
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text('close'.tr),
        ),
        if (s != null)
          TicketSampleButton(
            onPrint: saving
                ? null
                : () async {
                    if (form.currentState?.validate() != true) return false;
                    await service.printTicketSample(
                      expectedScope: scope,
                      printerType: 'Label Printer',
                      widthMm: s.size.$1,
                      heightMm: s.size.$2,
                      render: (geometry, _, _) => renderSample(s, geometry),
                    );
                    return true;
                  },
          ),
        if (s != null)
          FilledButton(onPressed: saving ? null : save, child: Text('save'.tr)),
      ],
    );
  }
}
