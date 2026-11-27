import 'dart:convert';

import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_endpoint.dart';
import '../../core/image_resize.dart';
import '../../core/pos_api.dart';
import '../printing/receipt_printing.dart';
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

  Future<String?> pickReceiptLogo() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    return base64Encode(await resizeToPng(file.path, maxEdge: 192));
  }

  Future<void> saveReceipt(
    String expectedScope,
    PosReceiptSettings settings,
  ) async {
    if (scope != expectedScope) {
      throw const FormatException('SELECTION_CHANGED');
    }
    final profile = register.installation.value!.profileId;
    final operator = register.operator.value!;
    final body = settings.toJson();
    if ((register.config['pos_receipt'] as Map?)?['logo_png'] ==
        settings.logoPng) {
      body.remove('logo_png');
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
    if (!saved.containsKey('business_name_km') ||
        savedItems is! Map ||
        !savedItems.containsKey('header_background') ||
        saved['bill_info'] is! Map ||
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
