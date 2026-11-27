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
  late final drafts = PosReceiptSettings.templates(widget.controller.service.register.config);
  late final scope = widget.controller.service.scope;
  late final variantsVersion = (widget.controller.service.register.config['pos_receipt'] as Map?)?['variants_version'] as int? ?? 0;
  int index = 0;
  int generation = 0;

  @override
  Widget build(BuildContext context) => _ReceiptEditor(
    key: ValueKey(generation),
    scope: scope,
    variantsVersion: variantsVersion,
    controller: widget.controller,
    drafts: drafts,
    index: index,
    select: (next) => setState(() { index = next; generation++; }),
  );
}

class _ReceiptEditor extends StatefulWidget {
  const _ReceiptEditor({super.key, required this.controller, required this.drafts, required this.scope, required this.variantsVersion,
    required this.index, required this.select});
  final SettingController controller;
  final String scope;
  final int variantsVersion;
  final List<PosReceiptSettings> drafts;
  final int index;
  final ValueChanged<int> select;
  @override
  State<_ReceiptEditor> createState() => _ReceiptEditorState();
}

class _ReceiptEditorState extends State<_ReceiptEditor> {
  late final service = widget.controller.service;
  String get scope => widget.scope;
  late final config = service.register.config;
  late final profileContext = service.register.context;
  late final initial = widget.drafts[widget.index];
  late String templateName = initial.templateName, productLanguage = initial.productLanguage;
  late var billInfo = initial.billInfo;
  late final nameKm = TextEditingController(text: initial.nameKm);
  late final nameEn = TextEditingController(text: initial.nameEn);
  late final address = TextEditingController(text: initial.address);
  late final phone = TextEditingController(text: initial.phone);
  late final vatin = TextEditingController(text: initial.vatin);
  late final draftTitle = TextEditingController(text: initial.draftTitle);
  late final paidTitle = TextEditingController(text: initial.paidTitle);
  late var titleFont = initial.titleFont;
  late int? titleSize = initial.titleSizePt;
  late bool showLogo = initial.showLogo;
  late String? logoPng = initial.logoPng;
  late String logoPosition = initial.logoPosition;
  late int? logoWidthMm = initial.logoWidthMm;
  late int? logoHeightMm = initial.logoHeightMm;
  late int summaryMargin = initial.summaryMarginPercent;
  late final summaryLabels = {
    for (final field in ReceiptSummaryLabel.values)
      field: TextEditingController(text: initial.summaryLabels[field]),
  };
  late bool showSecondaryTotal = initial.showSecondaryTotal;
  late bool totalDividerTop = initial.totalDividerTop;
  late bool totalDividerBottom = initial.totalDividerBottom;
  late bool showExchangeRate = initial.showExchangeRate;
  late bool rateInSecondaryCurrency = initial.rateInSecondaryCurrency;
  late bool showBillNote = initial.showBillNote;
  late ReceiptNumberCode receiptNumberCode = initial.receiptNumberCode;
  late String? bankQrPng = initial.bankQrPng;
  late int? bankQrWidthMm = initial.bankQrWidthMm,
      bankQrHeightMm = initial.bankQrHeightMm;
  late int? khmerSizePt = initial.khmerSizePt;
  late final columnWidths = Map.of(initial.items.widths);
  late final columnTitles = {
    for (final column in ReceiptItemColumn.values)
      column: TextEditingController(text: initial.items.titles[column]),
  };
  late final hiddenColumns = Set.of(initial.items.hiddenColumns);
  late final hiddenDetails = Set.of(initial.items.hiddenDetails);
  late bool headerBackground = initial.items.headerBackground;
  late bool headerBorderTop = initial.items.headerBorderTop;
  late bool headerBorderBottom = initial.items.headerBorderBottom;
  late bool itemDivider = initial.items.itemDivider;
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
    templateName: templateName,
    productLanguage: productLanguage,
    billInfo: billInfo,
    paperMm: paper,
    headerFont: font,
    nameKm: nameKm.text,
    nameEn: nameEn.text,
    address: address.text,
    phone: phone.text,
    vatin: vatin.text,
    draftTitle: draftTitle.text,
    paidTitle: paidTitle.text,
    titleFont: titleFont,
    titleSizePt: titleSize,
    showLogo: showLogo,
    logoPng: logoPng,
    logoPosition: logoPosition,
    logoWidthMm: logoWidthMm,
    logoHeightMm: logoHeightMm,
    summaryMarginPercent: summaryMargin,
    summaryLabels: {
      for (final entry in summaryLabels.entries) entry.key: entry.value.text,
    },
    showSecondaryTotal: showSecondaryTotal,
    totalDividerTop: totalDividerTop,
    totalDividerBottom: totalDividerBottom,
    showExchangeRate: showExchangeRate,
    rateInSecondaryCurrency: rateInSecondaryCurrency,
    showBillNote: showBillNote,
    receiptNumberCode: receiptNumberCode,
    bankQrPng: bankQrPng,
    bankQrWidthMm: bankQrWidthMm,
    bankQrHeightMm: bankQrHeightMm,
    khmerSizePt: khmerSizePt,
    items: ReceiptItemSettings(
      titles: {
        for (final entry in columnTitles.entries)
          if (entry.value.text.trim().isNotEmpty)
            entry.key: entry.value.text.trim(),
      },
      headerBackground: headerBackground,
      headerBorderTop: headerBorderTop,
      headerBorderBottom: headerBorderBottom,
      itemDivider: itemDivider,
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

  Future<void> pickImage({bool bankQr = false}) async {
    if (working) return;
    setState(() {
      working = true;
      feedback = null;
    });
    try {
      final selected = bankQr
          ? await service.pickBankQr()
          : await service.pickReceiptLogo();
      if (selected != null && mounted) {
        if (bankQr) {
          bankQrPng = selected;
        } else {
          logoPng = selected;
          showLogo = true;
        }
        updatePreview();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          failed = true;
          feedback =
              (bankQr ? 'receipt_qr_invalid' : 'receipt_logo_invalid').tr;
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
        widget.drafts[widget.index] = settings;
        if (widget.drafts.length == 1) {
          await service.saveReceipt(scope, settings);
        } else {
          await service.saveReceiptVariants(scope, widget.drafts.first, widget.drafts.skip(1).toList(), expectedVersion: widget.variantsVersion);
        }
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
    for (final controller in [
      ...columnTitles.values,
      ...summaryLabels.values,
    ]) {
      controller.dispose();
    }
    nameEn.dispose();
    address.dispose();
    phone.dispose();
    vatin.dispose();
    draftTitle.dispose();
    paidTitle.dispose();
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

  Widget typography({
    required String fontLabel,
    required String sizeLabel,
    required ReceiptTableFont font,
    required int? size,
    required ValueChanged<ReceiptTableFont> onFont,
    required ValueChanged<int?> onSize,
    int maxSize = ReceiptItemSettings.maxSizePt,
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
            for (var n = ReceiptItemSettings.minSizePt; n <= maxSize; n++)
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
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('receipt_column_titles'.tr),
          children: [
            for (final column in ReceiptItemColumn.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  key: ValueKey('receipt_title_${column.name}'),
                  controller: columnTitles[column],
                  maxLength: ReceiptItemSettings.maxTitleLength,
                  decoration: InputDecoration(
                    labelText: 'receipt_col_${column.name}'.tr,
                    hintText: column.defaultHeading(paper),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    counterText: '',
                  ),
                  onChanged: textChanged,
                ),
              ),
          ],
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
        typography(
          fontLabel: 'receipt_table_header_font',
          sizeLabel: 'receipt_table_header_size',
          font: tableHeaderFont,
          size: tableHeaderSize,
          onFont: (value) => tableHeaderFont = value,
          onSize: (value) => tableHeaderSize = value,
        ),
        const SizedBox(height: 12),
        typography(
          fontLabel: 'receipt_table_item_font',
          sizeLabel: 'receipt_table_item_size',
          font: tableItemFont,
          size: tableItemSize,
          onFont: (value) => tableItemFont = value,
          onSize: (value) => tableItemSize = value,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('receipt_item_divider'.tr),
          value: itemDivider,
          onChanged: (value) {
            itemDivider = value;
            updatePreview();
          },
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
        DropdownButtonFormField<String>(
          initialValue: productLanguage,
          decoration: InputDecoration(labelText: 'receipt_product_language'.tr),
          items: [
            for (final lang in ['default', 'en', 'km'])
              DropdownMenuItem(value: lang, child: Text('receipt_lang_$lang'.tr)),
          ],
          onChanged: (value) {
            if (value == null) return;
            productLanguage = value;
            updatePreview();
          },
        ),
        const SizedBox(height: 12),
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

  Widget imageDimension(
    String label,
    int? value,
    ValueChanged<int?> change, {
    int? autoMm,
  }) => Expanded(
    child: DropdownButtonFormField<int>(
      initialValue: value ?? 0,
      isExpanded: true,
      menuMaxHeight: 320,
      decoration: InputDecoration(labelText: label.tr),
      items: [
        DropdownMenuItem(
          value: 0,
          child: Text(
            '${'receipt_logo_auto'.tr} (${autoMm ?? PosReceiptSettings.autoLogoMm(paper)} mm)',
          ),
        ),
        for (var mm = 1; mm <= PosReceiptSettings.maxLogoMm; mm++)
          DropdownMenuItem(value: mm, child: Text('$mm mm')),
      ],
      onChanged: (mm) {
        change(mm == 0 ? null : mm);
        updatePreview();
      },
    ),
  );

  Widget summaryLabelField(ReceiptSummaryLabel field) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: summaryLabels[field],
      maxLength: 60,
      onChanged: textChanged,
      decoration: InputDecoration(
        labelText: field.settingLabel.tr,
        hintText: field.defaultText,
        counterText: '',
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
    ),
  );

  String displayName(PosReceiptSettings draft) =>
      draft.templateName.isEmpty ? draft.design.label.tr : draft.templateName;

  Future<void> nameTemplate({required bool clone}) async {
    String name = clone ? '' : displayName(settings);
    final chosen = await showDialog<String>(context: context, builder: (ctx) =>
      StatefulBuilder(builder: (ctx, refresh) {
        final valid = name.trim().isNotEmpty && !widget.drafts.indexed.any((entry) =>
          (clone || entry.$1 != widget.index) &&
          displayName(entry.$2).toLowerCase() == name.trim().toLowerCase());
        return AlertDialog(
          title: Text((clone ? 'receipt_clone' : 'receipt_rename').tr),
          content: TextFormField(initialValue: clone ? '' : displayName(settings),
            autofocus: true, maxLength: 80, decoration: InputDecoration(labelText: 'receipt_template_name'.tr),
            onChanged: (v) => refresh(() => name = v)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text('cancel'.tr)),
            FilledButton(onPressed: valid ? () => Navigator.pop(ctx, name.trim()) : null,
              child: Text('confirm'.tr)),
          ],
        );
      }));
    if (!mounted || chosen == null) return;
    if (clone) {
      widget.drafts[widget.index] = settings;
      widget.drafts.add(PosReceiptSettings.fromConfig({'pos_receipt': {
        ...settings.toJson(), 'template_name': chosen,
      }}));
      widget.select(widget.drafts.length - 1);
    } else {
      setState(() {
        templateName = chosen;
        widget.drafts[widget.index] = settings;
      });
    }
  }

  Widget controls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(children: [
        Expanded(child: DropdownButtonFormField<int>(
          initialValue: widget.index, isExpanded: true,
          decoration: InputDecoration(labelText: 'receipt_template_name'.tr),
          items: [for (final (i, draft) in widget.drafts.indexed)
            DropdownMenuItem(value: i, child: Text(displayName(draft)))],
          onChanged: (i) {
            if (i == null || i == widget.index) return;
            widget.drafts[widget.index] = settings;
            widget.select(i);
          },
        )),
        if (service.canSaveReceipt) ...[
          IconButton(tooltip: 'receipt_rename'.tr, icon: const Icon(Icons.edit_outlined),
            onPressed: () => nameTemplate(clone: false)),
          IconButton(tooltip: 'receipt_clone'.tr, icon: const Icon(Icons.copy),
            onPressed: () => nameTemplate(clone: true)),
        ],
      ]),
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
            onPressed: working ? null : () => pickImage(),
          ),
          if (logoPng != null)
            TextButton(
              onPressed: working
                  ? null
                  : () {
                      logoPng = null;
                      updatePreview();
                    },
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
        const SizedBox(height: 12),
        Row(
          children: [
            imageDimension(
              'receipt_logo_width',
              logoWidthMm,
              (mm) => logoWidthMm = mm,
            ),
            const SizedBox(width: 8),
            imageDimension(
              'receipt_logo_height',
              logoHeightMm,
              (mm) => logoHeightMm = mm,
            ),
          ],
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
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('receipt_titles'.tr),
        childrenPadding: const EdgeInsets.only(bottom: 12),
        children: [
          headerField('receipt_draft_title', draftTitle, 100),
          headerField('receipt_paid_title', paidTitle, 100),
          typography(
            fontLabel: 'receipt_title_font',
            sizeLabel: 'receipt_title_size',
            font: titleFont,
            size: titleSize,
            maxSize: 30,
            onFont: (value) => titleFont = value,
            onSize: (value) => titleSize = value,
          ),
        ],
      ),
      ReceiptBillInfoEditor(
        value: billInfo,
        onChanged: (value) {
          setState(() => billInfo = value);
          textChanged('');
        },
      ),
      ChipTheme(
        data: ChipTheme.of(context).copyWith(
          color: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected)
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.surface),
          labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: WidgetStateColor.resolveWith((states) => states.contains(WidgetState.selected)
                ? Theme.of(context).colorScheme.onPrimary
                : Theme.of(context).colorScheme.onSurface),
          ),
          showCheckmark: true,
          checkmarkColor: Theme.of(context).colorScheme.onPrimary,
          side: BorderSide(color: Theme.of(context).colorScheme.outline),
        ),
        child: productListControls(),
      ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('receipt_summary'.tr),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('receipt_summary_margin'.tr),
          Row(
            children: [
              Expanded(
                child: Slider(
                  min: 0,
                  max: PosReceiptSettings.maxSummaryMargin.toDouble(),
                  divisions: PosReceiptSettings.maxSummaryMargin,
                  value: summaryMargin.toDouble(),
                  label: '$summaryMargin%',
                  onChanged: (v) {
                    setState(() => summaryMargin = v.round());
                    textChanged('');
                  },
                ),
              ),
              Text('$summaryMargin%'),
            ],
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('receipt_summary_labels'.tr),
            children: [
              for (final field in ReceiptSummaryLabel.values)
                if (field != ReceiptSummaryLabel.secondaryTotal)
                  summaryLabelField(field),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('receipt_show_secondary_total'.tr),
            value: showSecondaryTotal,
            onChanged: (value) {
              showSecondaryTotal = value;
              updatePreview();
            },
          ),
          summaryLabelField(ReceiptSummaryLabel.secondaryTotal),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('receipt_total_divider_top'.tr),
            value: totalDividerTop,
            onChanged: (value) {
              totalDividerTop = value;
              updatePreview();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('receipt_total_divider_bottom'.tr),
            value: totalDividerBottom,
            onChanged: (value) {
              totalDividerBottom = value;
              updatePreview();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('receipt_show_exchange_rate'.tr),
            value: showExchangeRate,
            onChanged: (value) {
              showExchangeRate = value;
              updatePreview();
            },
          ),
          if (showExchangeRate)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('receipt_rate_in_secondary'.tr),
              value: rateInSecondaryCurrency,
              onChanged: (value) {
                rateInSecondaryCurrency = value;
                updatePreview();
              },
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('receipt_show_bill_note'.tr),
            value: showBillNote,
            onChanged: (v) {
              showBillNote = v;
              updatePreview();
            },
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.qr_code),
                label: Text(
                  (bankQrPng == null
                          ? 'receipt_upload_qr'
                          : 'receipt_replace_qr')
                      .tr,
                ),
                onPressed: working ? null : () => pickImage(bankQr: true),
              ),
              if (bankQrPng != null)
                TextButton(
                  onPressed: working
                      ? null
                      : () {
                          bankQrPng = null;
                          updatePreview();
                        },
                  child: Text('receipt_remove_qr'.tr),
                ),
            ],
          ),
          if (bankQrPng != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                imageDimension(
                  'receipt_qr_width',
                  bankQrWidthMm,
                  (v) => bankQrWidthMm = v,
                  autoMm: PosReceiptSettings.defaultQrMm,
                ),
                const SizedBox(width: 8),
                imageDimension(
                  'receipt_qr_height',
                  bankQrHeightMm,
                  (v) => bankQrHeightMm = v,
                  autoMm: PosReceiptSettings.defaultQrMm,
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
        ],
      ),
      const SizedBox(height: 16),
      TextField(
        controller: footer,
        maxLength: 160,
        maxLines: 2,
        onChanged: textChanged,
        decoration: InputDecoration(labelText: 'receipt_footer'.tr),
      ),
      const SizedBox(height: 8),
      DropdownButtonFormField<ReceiptNumberCode>(
        initialValue: receiptNumberCode,
        isExpanded: true,
        decoration: InputDecoration(labelText: 'paid_receipt_number_code'.tr),
        items: [
          for (final code in ReceiptNumberCode.values)
            DropdownMenuItem(
              value: code,
              child: Text('receipt_number_code_${code.name}'.tr),
            ),
        ],
        onChanged: (value) {
          if (value == null) return;
          receiptNumberCode = value;
          event = ReceiptPrintEvent.closeSale;
          updatePreview();
        },
      ),
      const SizedBox(height: 12),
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
