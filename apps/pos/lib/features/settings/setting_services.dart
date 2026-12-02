import 'package:collection/collection.dart';

import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_endpoint.dart';
import '../../core/image_resize.dart';
import '../../core/pos_api.dart';
import '../printing/receipt_assets.dart';
import '../printing/receipt_renderer.dart';
import '../printing/receipt_printing.dart';
import '../printing/receipt_template.dart';
import '../printing/templates/pos_receipt.dart';
import '../printing/printer_mapping_store.dart';
import '../printing/receipt_printer.dart';
import '../register/register_controller.dart';
import 'receipt_settings_update.dart';

part 'template_profile_targets.dart';

class PendingReceiptUpload implements Exception {
  PendingReceiptUpload(this.ref, this.kind, this.cause);
  final String ref, kind;
  final Object cause;
}

class SettingService extends GetxService {
  SettingService(
    this.register, {
    PrinterMappingStore? mappings,
    ReceiptAssets? assets,
  }) : assets = assets ?? ReceiptAssets.instance,
       mappings = mappings ?? PrinterMappingStore.instance;
  final ReceiptAssets assets;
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
      register.context['read_only'] != true &&
      const {'owner', 'manager'}.contains(register.operator.value?.role);

  Json get assetScope => {
    '_api_origin': register.installation.value?.apiOrigin,
    '_business_id': register.installation.value?.businessId,
  };

  Future<String?> pickReceiptLogo(List<String> draft) =>
      _pickReceiptImage(draft, 'logo', [192]);

  Future<String?> pickBankQr(List<String> draft) =>
      _pickReceiptImage(draft, 'bank_qr', [512, 384, 256, 192]);

  Future<String?> _pickReceiptImage(
    List<String> draft,
    String kind,
    List<int> sizes,
  ) async {
    final selectedScope = scope;
    final imageScope = assetScope;
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    for (final size in sizes) {
      final png = await resizeToPng(file.path, maxEdge: size);
      if (png.length <= 160 * 1024) {
        final ref = await assets.stage(imageScope, png);
        _checkScope(selectedScope);
        if (!canSaveReceipt) return ref;
        await assets.rememberTransfer(draft, kind, ref);
        return retryTransfer(draft, kind, ref);
      }
    }
    throw const FormatException('receipt_image_too_large');
  }

  Future<String> retryTransfer(
    List<String> draft,
    String kind,
    String ref,
  ) async {
    final url = await uploadStaged(draft.first, kind, ref);
    await assets.forgetTransfer(draft, kind);
    return url;
  }

  void _checkScope(String expected) {
    if (register.installation.value == null || scope != expected) {
      throw const FormatException('SELECTION_CHANGED');
    }
  }

  Future<String> uploadStaged(
    String expectedScope,
    String kind,
    String ref,
  ) async {
    _checkScope(expectedScope);
    final imageScope = assetScope;
    final api = register.api;
    final profile = register.installation.value!.profileId;
    final operator = register.operator.value!.id;
    try {
      final bytes = await assets.bytes(imageScope, ref);
      final uploaded = await register.access.withSession(
        api,
        operator,
        (token) => api.uploadReceiptImage(token, kind, bytes),
        profileId: profile,
      );
      final url = uploaded['url'] as String;
      final uri = assets.resolve(imageScope, url);
      if (uploaded['kind'] != kind ||
          uri.origin != api.origin.origin ||
          !RegExp(r'^/media/[a-zA-Z0-9_-]{1,80}$').hasMatch(uri.path)) {
        throw const FormatException('receipt_image_unavailable');
      }
      await assets.store(imageScope, url, bytes);
      _checkScope(expectedScope);
      return url;
    } catch (error) {
      throw PendingReceiptUpload(ref, kind, error);
    }
  }

  Future<void> saveReceipt(String expectedScope, PosReceiptSettings settings) =>
      saveReceiptVariants(
        expectedScope,
        settings,
        PosReceiptSettings.templates(register.config).skip(1).toList(),
      );

  Future<void> saveReceiptVariants(
    String expectedScope,
    PosReceiptSettings settings,
    List<PosReceiptSettings> variants, {
    int? expectedVersion,
    Json? baseline,
    bool preferDraft = false,
  }) async {
    if (scope != expectedScope) {
      throw const FormatException('SELECTION_CHANGED');
    }
    final profile = register.installation.value!.profileId;
    final operator = register.operator.value!;
    final api = register.api;
    final original =
        baseline ??
        (register.config['pos_receipt'] as Map?)?.cast<String, dynamic>() ??
        {};
    final promoted = <String, String>{};
    Future<Json> urls(PosReceiptSettings template) async {
      final metadata = template.toJson();
      for (final kind in ['logo', 'bank_qr']) {
        final key = '${kind}_url';
        final ref = metadata[key] as String?;
        if (ref == null) continue;
        if (ReceiptAssets.local(ref)) {
          metadata[key] = promoted[kind + ref] ??= await uploadStaged(
            expectedScope,
            kind,
            ref,
          );
        } else {
          final uri = ReceiptAssets.instance.resolve(assetScope, ref);
          if (uri.origin != api.origin.origin ||
              !RegExp(r'^/media/[a-zA-Z0-9_-]{1,80}$').hasMatch(uri.path)) {
            throw const FormatException('receipt_image_unavailable');
          }
        }
      }
      return metadata;
    }

    Future<Json> request(String path, String method, [Json? body]) {
      _checkScope(expectedScope);
      return register.access.withSession(
        api,
        operator.id,
        (token) => api.request(path, method: method, token: token, body: body),
        profileId: profile,
      );
    }

    const path = ApiEndpoint.posReceiptSettings;
    final locals = [settings, ...variants];
    final legacy = [original, ...jsonRows(original['variants'])].any(
      (row) => [
        'logo_url',
        'bank_qr_url',
      ].any((k) => row[k] is String && ReceiptAssets.local(row[k] as String)),
    );
    if (legacy) {
      try {
        await request('$path/migrate-images', 'POST');
      } on PosApiError catch (e) {
        if (e.status != 409) rethrow;
        await refresh();
        await request('$path/migrate-images', 'POST');
      }
      await refresh();
    }
    final draft = await urls(locals.first);
    if (variants.isNotEmpty || original.containsKey('variants')) {
      draft['variants'] = [for (final v in variants) await urls(v)];
    }
    Json normalized(Json raw) => {
      ...PosReceiptSettings.fromConfig({'pos_receipt': raw}).toJson(),
      if (raw.containsKey('variants'))
        'variants': [
          for (final row in jsonRows(raw['variants']))
            PosReceiptSettings.fromConfig({'pos_receipt': row}).toJson(),
        ],
    };
    Json payload(Json edited, Json current, int version) {
      final result = {...edited, 'expected_variants_version': version};
      for (final field in ['logo_url', 'bank_qr_url', 'variants']) {
        if (const DeepCollectionEquality().equals(
          edited[field],
          current[field],
        )) {
          result.remove(field);
        }
      }
      return result;
    }

    Json expected = draft;
    Json result;
    try {
      result = await request(
        path,
        'PUT',
        payload(
          draft,
          original,
          expectedVersion ?? original['variants_version'] as int? ?? 0,
        ),
      );
    } on PosApiError catch (e) {
      if (e.status != 409) rethrow;
      final latest = (await request(path, 'GET'))['pos_receipt'] as Map?;
      final raw = latest?.cast<String, dynamic>() ?? {};
      final merged = reconcileReceipt(
        normalized(original),
        draft,
        normalized(raw),
        preferDraft: preferDraft,
      );
      expected = merged;
      result = await request(
        path,
        'PUT',
        payload(merged, raw, raw['variants_version'] as int? ?? 0),
      );
    }
    _checkScope(expectedScope);
    final saved = jsonObject(result['pos_receipt']);
    final rows = [saved, ...jsonRows(saved['variants'])];
    final submitted = [expected, ...jsonRows(expected['variants'])];
    if (rows.length != submitted.length ||
        ReceiptAssets.needsExtraction(saved)) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    for (final (i, row) in rows.indexed) {
      for (final key in ['logo_url', 'bank_qr_url']) {
        Uri? media(Json data) => data[key] == null
            ? null
            : assets.resolve(assetScope, data[key] as String);
        if (media(row) != media(submitted[i])) {
          throw const FormatException('SERVER_UPGRADE_REQUIRED');
        }
      }
    }
    _checkScope(expectedScope);
    final savedConfig = {
      ...register.config,
      ...assetScope,
      'pos_receipt': saved,
    };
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
    await warmReceiptAssets(savedConfig, cache: assets);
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
        ...assetScope,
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

  Future<void> printTicketSample({
    required String expectedScope,
    required String printerType,
    required int widthMm,
    int? heightMm,
    required Future<RenderedReceipt> Function(PrinterGeometry, String, String)
    render,
  }) async {
    _checkScope(expectedScope);
    final directory = printers;
    final assigned = await mappings.read(expectedScope);
    final driver = WindowsReceiptPrinter();
    final seen = <String>{};
    final failures = <String>[];
    for (final logical in directory.where(
      (p) => p['printer_type'] == printerType,
    )) {
      for (final target
          in assigned[logical['id']] ?? <ReceiptPrinterSettings>[]) {
        if (!seen.add(target.identity)) continue;
        _checkScope(expectedScope);
        try {
          final destination = await TicketPrintTarget.open(
            driver,
            target,
            widthMm,
            heightMm: heightMm,
          );
          final output = target.name == 'Microsoft Print to PDF'
              ? '${(await receiptDirectory()).path}/sample-${DateTime.now().microsecondsSinceEpoch}.pdf'
              : null;
          await destination.printPage(
            (geometry) => render(
              geometry,
              logical['printer_name'] as String,
              target.displayName,
            ),
            title: '$printerType POS-PRINT-TEST',
            outputPath: output,
          );
        } catch (e) {
          failures.add('${target.displayName}: $e');
        }
      }
    }
    if (seen.isEmpty) {
      throw FormatException(
        '${'printer_settings'.tr} > $printerType > ${'printer_assign'.tr}',
      );
    }
    if (failures.isNotEmpty) throw FormatException(failures.join('\n'));
  }

  Future<void> refresh() => register.refreshRegister();
  Future<Map<String, List<ReceiptPrinterSettings>>> assignments() =>
      mappings.read(scope);
  Future<void> assign(
    String expectedScope,
    String printerId,
    List<ReceiptPrinterSettings> devices,
  ) async {
    final logical = printers.where((printer) => printer['id'] == printerId).firstOrNull;
    if (scope != expectedScope || logical == null) {
      throw const FormatException('SELECTION_CHANGED');
    }
    if (logical['printer_type'] == 'Receipt Printer') {
      for (final device in devices.where((device) => !device.raw)) {
        await WindowsReceiptPrinter().prepareDriverDrawer(device);
      }
      if (scope != expectedScope) throw const FormatException('SELECTION_CHANGED');
    }
    await mappings.save(expectedScope, printerId, devices);
  }
}
