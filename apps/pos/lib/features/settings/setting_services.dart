import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;

import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_endpoint.dart';
import '../../core/image_resize.dart';
import '../../core/pos_api.dart';
import '../printing/receipt_printing.dart';
import '../printing/receipt_bill_info.dart';
import '../printing/receipt_template.dart';
import '../printing/templates/pos_receipt.dart';
import '../printing/printer_mapping_store.dart';
import '../printing/receipt_printer.dart';
import '../register/register_controller.dart';

class SettingService extends GetxService {
  SettingService(this.register, {PrinterMappingStore? mappings})
    : mappings = mappings ?? PrinterMappingStore.instance;
  final RegisterController register;
  final PrinterMappingStore mappings;
  String get scope {
    final setup = register.installation.value;
    if (setup == null) throw const FormatException('SIGN_IN_REQUIRED');
    return PrinterMappingStore.scope(
      setup.apiOrigin,
      setup.businessId,
      setup.profileId,
    );
  }

  List<Json> get printers => jsonRows(register.context['printers']);

  bool get canSaveReceipt =>
      const {'owner', 'manager'}.contains(register.operator.value?.role);

  Future<String?> pickReceiptLogo() => _pickReceiptImage([192]);

  Future<String?> pickBankQr() => _pickReceiptImage([512, 384, 256, 192]);

  Future<String?> _pickReceiptImage(List<int> sizes) async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    for (final size in sizes) {
      final png = await resizeToPng(file.path, maxEdge: size);
      if (png.length <= 160 * 1024) return base64Encode(png);
    }
    throw const FormatException('receipt_image_too_large');
  }

  Future<void> saveReceipt(
    String expectedScope,
    PosReceiptSettings settings,
  ) => saveReceiptVariants(expectedScope, settings, const []);

  Future<void> saveReceiptVariants(
    String expectedScope, PosReceiptSettings settings, List<PosReceiptSettings> variants, {
    int? expectedVersion,
  }) async {
    if (scope != expectedScope) {
      throw const FormatException('SELECTION_CHANGED');
    }
    final profile = register.installation.value!.profileId;
    final operator = register.operator.value!;
    final body = settings.toJson();
    if (variants.isNotEmpty) body['variants'] = variants.map((v) => v.toJson()).toList();
    if (expectedVersion != null) body['expected_variants_version'] = expectedVersion;
    final current = register.config['pos_receipt'] as Map?;
    for (final key in ['logo_png', 'bank_qr_png']) {
      if (current?[key] == body[key]) body.remove(key);
    }
    final result = await register.access.withSession(
      register.api,
      operator.id,
      (token) => register.api.request(
        ApiEndpoint.posReceiptSettings,
        method: 'PUT',
        token: token,
        body: body,
      ),
      profileId: profile,
    );
    final saved = jsonObject(result['pos_receipt']);
    final savedItems = saved['items'];
    final savedSettings = PosReceiptSettings.fromConfig({'pos_receipt': saved});
    if (savedSettings.templateName != settings.templateName ||
        savedSettings.productLanguage != settings.productLanguage ||
        (variants.isNotEmpty && !listEquals(
          jsonRows(saved['variants']).map((v) => jsonEncode(PosReceiptSettings.fromConfig({'pos_receipt': v}).toJson())).toList(),
          variants.map((v) => jsonEncode(v.toJson())).toList(),
        )) ||
        !saved.containsKey('business_name_km') ||
        saved['logo_width_mm'] != settings.logoWidthMm ||
        saved['logo_height_mm'] != settings.logoHeightMm ||
        savedSettings.summaryMarginPercent != settings.summaryMarginPercent ||
        savedSettings.showSecondaryTotal != settings.showSecondaryTotal ||
        savedSettings.totalDividerTop != settings.totalDividerTop ||
        savedSettings.totalDividerBottom != settings.totalDividerBottom ||
        savedSettings.showExchangeRate != settings.showExchangeRate ||
        savedSettings.rateInSecondaryCurrency != settings.rateInSecondaryCurrency ||
        ReceiptSummaryLabel.values.any(
          (field) => savedSettings.summaryLabel(field) != settings.summaryLabel(field),
        ) ||
        savedSettings.showBillNote != settings.showBillNote ||
        savedSettings.receiptNumberCode != settings.receiptNumberCode ||
        savedSettings.bankQrWidthMm != settings.bankQrWidthMm ||
        savedSettings.bankQrHeightMm != settings.bankQrHeightMm ||
        (body.containsKey('bank_qr_png') &&
            saved['bank_qr_png'] != settings.bankQrPng) ||
        savedSettings.draftHeading != settings.draftHeading ||
        savedSettings.paidHeading != settings.paidHeading ||
        savedSettings.titleFont != settings.titleFont ||
        savedSettings.titleSizePt != settings.titleSizePt ||
        savedSettings.billInfo.equalLabelWidths !=
            settings.billInfo.equalLabelWidths ||
        savedItems is! Map ||
        !savedItems.containsKey('header_background') ||
        !mapEquals(savedSettings.items.titles, settings.items.titles) ||
        savedSettings.items.itemDivider != settings.items.itemDivider ||
        saved['bill_info'] is! Map ||
        !listEquals(
          ReceiptBillInfo.fromJson(saved['bill_info']).columnWidths,
          settings.billInfo.columnWidths,
        ) ||
        (body.containsKey('logo_png') &&
            saved['logo_png'] != settings.logoPng)) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    await register.database.cacheReceiptSettings(profile, saved);
    final snapshot = register.snapshot.value;
    if (snapshot == null ||
        register.installation.value?.profileId != profile ||
        scope != expectedScope) {
      return;
    }
    final context = jsonObject(snapshot['context']);
    final active = jsonObject(context['profile']);
    register.snapshot.value = {
      ...snapshot,
      'context': {
        ...context,
        'profile': {
          ...active,
          'config': {...jsonObject(active['config']), 'pos_receipt': saved},
        },
      },
    };
  }

  Future<void> printSample(
    String expectedScope,
    PosReceiptSettings settings,
    ReceiptPrintEvent event,
  ) {
    if (scope != expectedScope) {
      throw const FormatException('SELECTION_CHANGED');
    }
    return ReceiptPrinting.instance.printBatch(
      [PosReceiptSettings.sample(register.context, event)],
      {
        ...register.config,
        'pos_receipt': {
          ...settings.toJson(),
          'request_bill_copies': 1,
          'close_sale_copies': 1,
        },
        '_printer_scope': scope,
        '_printer_directory': printers,
      },
      event,
      automatic: false,
    );
  }

  Future<void> refresh() => register.refreshRegister();
  Future<Map<String, List<ReceiptPrinterSettings>>> assignments() =>
      mappings.read(scope);
  Future<void> assign(
    String expectedScope,
    String printerId,
    List<ReceiptPrinterSettings> devices,
  ) {
    if (scope != expectedScope ||
        !printers.any((printer) => printer['id'] == printerId)) {
      throw const FormatException('SELECTION_CHANGED');
    }
    return mappings.save(expectedScope, printerId, devices);
  }
}
