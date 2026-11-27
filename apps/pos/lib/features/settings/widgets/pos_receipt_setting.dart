import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../printing/receipt_assets.dart';
import '../../printing/receipt_renderer.dart';
import '../../printing/receipt_template.dart';
import '../../printing/templates/pos_receipt.dart';
import '../setting_controller.dart';
import 'receipt_bill_info_editor.dart';

class PosReceiptSetting extends StatefulWidget {
  const PosReceiptSetting({super.key, required this.controller});
  final SettingController controller;
  @override
  State<PosReceiptSetting> createState() => _PosReceiptSettingState();
}

class _PosReceiptSettingState extends State<PosReceiptSetting> {
  late final service = widget.controller.service;
  late final String scope;
  late final config = service.register.config;
  late final profileContext = service.register.context;
  late final initial = PosReceiptSettings.fromConfig(config);
  late var billInfo = initial.billInfo;
  late final nameKm = TextEditingController(text: initial.nameKm);
  late final nameEn = TextEditingController(text: initial.nameEn);
  late final address = TextEditingController(text: initial.address);
  late final phone = TextEditingController(text: initial.phone);
  late final vatin = TextEditingController(text: initial.vatin);
  late bool showLogo = initial.showLogo;
  late String? logoPng = initial.logoPng;
  late String logoPosition = initial.logoPosition;
  late int? khmerSizePt = initial.khmerSizePt;
  late final columnWidths = Map.of(initial.items.widths);
  late final hiddenColumns = Set.of(initial.items.hiddenColumns);
  late final hiddenDetails = Set.of(initial.items.hiddenDetails);
  late bool headerBackground = initial.items.headerBackground;
  late bool headerBorderTop = initial.items.headerBorderTop;
  late bool headerBorderBottom = initial.items.headerBorderBottom;
  late ReceiptTableFont tableHeaderFont = initial.items.headerFont;
  late ReceiptTableFont tableItemFont = initial.items.itemFont;
  late int? tableHeaderSize = initial.items.headerSizePt;
  late int? tableItemSize = initial.items.itemSizePt;
  late final footer = TextEditingController(text: initial.footer);
  late int paper = initial.paperMm,
      requested = initial.requestCopies,
      paid = initial.paidCopies;
  late String font = initial.headerFont;
  late PosReceiptDesign design = initial.design;
  ReceiptPrintEvent event = ReceiptPrintEvent.requestBill;
  late Future<({Uint8List image, bool logoUnavailable})> preview;
  bool working = false;
  String? feedback;
  bool failed = false;
  Timer? debounce;

  PosReceiptSettings get settings => PosReceiptSettings(
    design: design,
    billInfo: billInfo,
    paperMm: paper,
    headerFont: font,
    nameKm: nameKm.text,
    nameEn: nameEn.text,
    address: address.text,
    phone: phone.text,
    vatin: vatin.text,
    showLogo: showLogo,
    logoPng: logoPng,
    logoPosition: logoPosition,
    khmerSizePt: khmerSizePt,
    items: ReceiptItemSettings(
      headerBackground: headerBackground,
      headerBorderTop: headerBorderTop,
      headerBorderBottom: headerBorderBottom,
      headerFont: tableHeaderFont,
      itemFont: tableItemFont,
      headerSizePt: tableHeaderSize,
      itemSizePt: tableItemSize,
      widths: Map.unmodifiable(columnWidths),
      hiddenColumns: Set.unmodifiable(hiddenColumns),
      hiddenDetails: Set.unmodifiable(hiddenDetails),
    ),
    footer: footer.text,
    requestCopies: requested,
    paidCopies: paid,
  );

  @override
  void initState() {
    super.initState();
    // Capture the intended profile before the first user action.
    scope = service.scope;
    preview = renderPreview(settings, event);
  }

  Future<({Uint8List image, bool logoUnavailable})> renderPreview(
    PosReceiptSettings draft,
    ReceiptPrintEvent kind,
  ) async {
    final sample = PosReceiptSettings.sample(profileContext, kind);
    final logo = draft.showLogo
        ? await receiptLogo({
            ...config,
            'pos_receipt': {'logo_png': draft.logoPng},
          })
        : null;
    try {
      final image = await ReceiptRenderer().render(
        data: sample,
        layout: draft.template.layout,
        logo: logo,
        printer: PrinterGeometry(
          dpi: 203,
          widthDots: draft.paperMm == 58 ? 384 : 576,
        ),
      );
      try {
        return (
          image: await image.png(),
          logoUnavailable:
              draft.showLogo &&
              (draft.logoPng != null || receiptLogoUrl(config) != null) &&
              logo == null,
        );
      } finally {
        image.dispose();
      }
    } finally {
      logo?.dispose();
    }
  }

  void updatePreview() {
    debounce?.cancel();
    setState(() {
      feedback = null;
      preview = renderPreview(settings, event);
    });
  }

  void textChanged(String _) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 220), updatePreview);
  }

  Future<void> pickLogo() async {
    if (working) return;
    setState(() {
      working = true;
      feedback = null;
    });
    try {
      final selected = await service.pickReceiptLogo();
      if (selected != null && mounted) {
        logoPng = selected;
        showLogo = true;
        updatePreview();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = true;
          feedback = 'receipt_logo_invalid'.tr;
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> submit({required bool print}) async {
    if (working) return;
    setState(() {
      working = true;
      feedback = null;
    });
    try {
      if (print) {
        await service.printSample(scope, settings, event);
        if (mounted) {
          setState(() {
            failed = false;
            feedback = 'receipt_sample_sent'.tr;
          });
        }
      } else {
        await service.saveReceipt(scope, settings);
        if (mounted) Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          failed = true;
          feedback = switch (error) {
            FormatException(:final message) => message.tr,
            PosApiError(:final message) => message,
            _ => 'receipt_settings_failed'.tr,
          };
        });
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    nameKm.dispose();
    nameEn.dispose();
    address.dispose();
    phone.dispose();
    vatin.dispose();
    footer.dispose();
    super.dispose();
  }

  Widget copies(String label, int value, ValueChanged<int> change) =>
      DropdownButtonFormField<int>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label.tr),
        items: [
          for (var n = 1; n <= 10; n++)
            DropdownMenuItem(value: n, child: Text('$n')),
        ],
        onChanged: (n) {
          if (n != null) setState(() => change(n));
        },
      );

  Widget headerField(
    String label,
    TextEditingController controller,
    int limit, {
    int lines = 1,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      maxLength: limit,
      minLines: 1,
      maxLines: lines,
      keyboardType: keyboard,
      onChanged: textChanged,
      decoration: InputDecoration(labelText: label.tr, counterText: ''),
    ),
  );

  Widget tableTypography({
    required String fontLabel,
    required String sizeLabel,
    required ReceiptTableFont font,
    required int? size,
    required ValueChanged<ReceiptTableFont> onFont,
    required ValueChanged<int?> onSize,
  }) => Row(
    children: [
      Expanded(
        flex: 3,
        child: DropdownButtonFormField<ReceiptTableFont>(
          initialValue: font,
          isExpanded: true,
          decoration: InputDecoration(labelText: fontLabel.tr),
          items: [
            for (final face in ReceiptTableFont.values)
              DropdownMenuItem(value: face, child: Text(face.label)),
          ],
          onChanged: (value) {
            if (value == null) return;
            onFont(value);
            updatePreview();
          },
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        flex: 2,
        child: DropdownButtonFormField<int>(
          initialValue: size ?? 0,
          isExpanded: true,
          decoration: InputDecoration(labelText: sizeLabel.tr),
          items: [
            DropdownMenuItem(value: 0, child: Text('receipt_table_auto'.tr)),
            for (
              var n = ReceiptItemSettings.minSizePt;
              n <= ReceiptItemSettings.maxSizePt;
              n++
            )
              DropdownMenuItem(value: n, child: Text('$n pt')),
          ],
          onChanged: (value) {
            if (value == null) return;
            onSize(value == 0 ? null : value);
            updatePreview();
          },
        ),
      ),
    ],
  );

  Widget productListControls() {
    final items = settings.items;
    final totalWidth = items.columns.fold(
      0,
      (sum, col) => sum + items.width(col),
    );
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('receipt_product_list'.tr),
      childrenPadding: const EdgeInsets.only(bottom: 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'receipt_table_header'.tr,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              label: Text('receipt_header_background'.tr),
              selected: headerBackground,
              onSelected: (value) {
                headerBackground = value;
                updatePreview();
              },
            ),
            FilterChip(
              label: Text('receipt_header_border_top'.tr),
              selected: headerBorderTop,
              onSelected: (value) {
                headerBorderTop = value;
                updatePreview();
              },
            ),
            FilterChip(
              label: Text('receipt_header_border_bottom'.tr),
              selected: headerBorderBottom,
              onSelected: (value) {
                headerBorderBottom = value;
                updatePreview();
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        tableTypography(
          fontLabel: 'receipt_table_header_font',
          sizeLabel: 'receipt_table_header_size',
          font: tableHeaderFont,
          size: tableHeaderSize,
          onFont: (value) => tableHeaderFont = value,
          onSize: (value) => tableHeaderSize = value,
        ),
        const SizedBox(height: 12),
        tableTypography(
          fontLabel: 'receipt_table_item_font',
          sizeLabel: 'receipt_table_item_size',
          font: tableItemFont,
          size: tableItemSize,
          onFont: (value) => tableItemFont = value,
          onSize: (value) => tableItemSize = value,
        ),
        const SizedBox(height: 16),
        Text('receipt_optional_columns'.tr),
        Wrap(
          spacing: 8,
          children: [
            for (final c in ReceiptItemColumn.values.where((c) => c.optional))
              FilterChip(
                label: Text('receipt_col_${c.name}'.tr),
                selected: !hiddenColumns.contains(c),
                onSelected: (visible) {
                  if (visible) {
                    hiddenColumns.remove(c);
                  } else {
                    hiddenColumns.add(c);
                  }
                  updatePreview();
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'receipt_column_widths'.tr,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(
          'receipt_width_hint'.tr,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        for (final c in items.columns)
          Row(
            children: [
              SizedBox(width: 90, child: Text('receipt_col_${c.name}'.tr)),
              Expanded(
                child: Slider(
                  key: ValueKey('receipt_width_${c.name}'),
                  min: ReceiptItemSettings.minWidth.toDouble(),
                  max: ReceiptItemSettings.maxWidth.toDouble(),
                  divisions:
                      ReceiptItemSettings.maxWidth -
                      ReceiptItemSettings.minWidth,
                  value: items.width(c).toDouble(),
                  semanticFormatterCallback: (n) =>
                      '${(100 * n / (totalWidth - items.width(c) + n)).round()}%',
                  onChanged: (value) {
                    setState(() => columnWidths[c] = value.round());
                    textChanged('');
                  },
                ),
              ),
              SizedBox(
                width: 42,
                child: Text(
                  '${(100 * items.width(c) / totalWidth).round()}%',
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        const SizedBox(height: 8),
        Text('receipt_detail_options'.tr),
        Wrap(
          spacing: 8,
          children: [
            for (final d in ReceiptItemDetail.values)
              FilterChip(
                label: Text('receipt_detail_${d.name}'.tr),
                selected: !hiddenDetails.contains(d),
                onSelected: (visible) {
                  if (visible) {
                    hiddenDetails.remove(d);
                  } else {
                    hiddenDetails.add(d);
                  }
                  updatePreview();
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget controls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final option in PosReceiptDesign.values)
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text(option.label.tr),
            selected: option == design,
            trailing: Icon(
              option == design
                  ? Icons.check_circle
                  : Icons.radio_button_unchecked,
            ),
            onTap: () {
              if (option == design) return;
              design = option;
              updatePreview();
            },
          ),
        ),
      const SizedBox(height: 16),
      Text('receipt_paper'.tr),
      const SizedBox(height: 6),
      SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 58, label: Text('58 mm')),
          ButtonSegment(value: 80, label: Text('80 mm')),
        ],
        selected: {paper},
        onSelectionChanged: (s) {
          paper = s.single;
          updatePreview();
        },
      ),
      const SizedBox(height: 16),
      headerField('receipt_business_km', nameKm, 100),
      headerField('receipt_business_en', nameEn, 100),
      DropdownButtonFormField<String>(
        initialValue: font,
        decoration: InputDecoration(labelText: 'receipt_khmer_font'.tr),
        items: const [
          DropdownMenuItem(value: 'noto_khmer', child: Text('Noto Sans Khmer')),
          DropdownMenuItem(value: 'kh_muol', child: Text('ខ្មែរមូល · Kh Muol')),
        ],
        onChanged: (v) {
          if (v != null) {
            font = v;
            updatePreview();
          }
        },
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<int>(
        initialValue: khmerSizePt ?? 0,
        isExpanded: true,
        decoration: InputDecoration(labelText: 'receipt_khmer_size'.tr),
        items: [
          DropdownMenuItem(value: 0, child: Text('receipt_auto_size'.tr)),
          for (
            var i = PosReceiptSettings.minSizePt;
            i <= PosReceiptSettings.maxSizePt;
            i++
          )
            DropdownMenuItem(value: i, child: Text('$i pt')),
        ],
        onChanged: (value) {
          khmerSizePt = value == 0 ? null : value;
          updatePreview();
        },
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('receipt_show_logo'.tr),
        value: showLogo,
        onChanged: (value) {
          showLogo = value;
          updatePreview();
        },
      ),
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.file_upload_outlined),
            label: Text(
              (logoPng == null ? 'receipt_upload_logo' : 'receipt_replace_logo')
                  .tr,
            ),
            onPressed: service.canSaveReceipt ? pickLogo : null,
          ),
          if (logoPng != null)
            TextButton(
              onPressed: service.canSaveReceipt
                  ? () {
                      logoPng = null;
                      updatePreview();
                    }
                  : null,
              child: Text('receipt_remove_upload'.tr),
            ),
        ],
      ),
      if (showLogo) ...[
        const SizedBox(height: 8),
        Text('receipt_logo_position'.tr),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'top', label: Text('receipt_logo_top'.tr)),
            ButtonSegment(value: 'left', label: Text('receipt_logo_left'.tr)),
          ],
          selected: {logoPosition},
          onSelectionChanged: (s) {
            logoPosition = s.single;
            updatePreview();
          },
        ),
      ],
      const SizedBox(height: 16),
      headerField(
        'receipt_address',
        address,
        300,
        lines: 3,
        keyboard: TextInputType.multiline,
      ),
      headerField('receipt_phone', phone, 80, keyboard: TextInputType.phone),
      headerField('receipt_vatin', vatin, 64),
      ReceiptBillInfoEditor(
        value: billInfo,
        onChanged: (value) {
          billInfo = value;
          updatePreview();
        },
      ),
      productListControls(),
      const SizedBox(height: 16),
      TextField(
        controller: footer,
        maxLength: 160,
        maxLines: 2,
        onChanged: textChanged,
        decoration: InputDecoration(labelText: 'receipt_footer'.tr),
      ),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: copies(
              'receipt_request_copies',
              requested,
              (n) => requested = n,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: copies('receipt_paid_copies', paid, (n) => paid = n)),
        ],
      ),
    ],
  );

  Widget paperPreview() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SegmentedButton<ReceiptPrintEvent>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: ReceiptPrintEvent.requestBill,
            label: Text('receipt_requested_preview'.tr),
          ),
          ButtonSegment(
            value: ReceiptPrintEvent.closeSale,
            label: Text('receipt_paid_preview'.tr),
          ),
        ],
        selected: {event},
        onSelectionChanged: (s) {
          event = s.single;
          updatePreview();
        },
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Center(
          child: FutureBuilder<({Uint8List image, bool logoUnavailable})>(
            future: preview,
            builder: (_, snap) {
              if (snap.hasError) return Text('receipt_preview_failed'.tr);
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                );
              }
              final result = snap.requireData;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (result.logoUnavailable)
                    Text('receipt_logo_unavailable'.tr),
                  Material(
                    elevation: 2,
                    color: Colors.white,
                    child: Image.memory(
                      result.image,
                      width: paper * 3.78,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      semanticLabel: 'receipt_preview'.tr,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
    child: SizedBox(
      width: 900,
      height: 680,
      child: Column(
        children: [
          ListTile(
            title: Text(
              'pos_receipt_settings'.tr,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            subtitle: Text(
              (profileContext['profile'] as Map?)?['name'] as String? ?? '',
            ),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'close'.tr,
              onPressed: working ? null : () => Navigator.pop(context),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: AbsorbPointer(
              absorbing: working,
              child: LayoutBuilder(
                builder: (_, constraints) {
                  if (constraints.maxWidth < 660) {
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        controls(),
                        const SizedBox(height: 20),
                        paperPreview(),
                      ],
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
                          child: paperPreview(),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (feedback != null)
                  Text(
                    feedback!,
                    style: TextStyle(
                      color: failed
                          ? Theme.of(context).colorScheme.error
                          : null,
                    ),
                  ),
                if (!service.canSaveReceipt) Text('receipt_manager_save'.tr),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 10,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.print_outlined),
                      label: Text('receipt_print_sample'.tr),
                      onPressed: working ? null : () => submit(print: true),
                    ),
                    FilledButton(
                      onPressed: working || !service.canSaveReceipt
                          ? null
                          : () => submit(print: false),
                      child: Text('save'.tr),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
