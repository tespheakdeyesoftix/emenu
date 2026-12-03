import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/app_language.dart';
import 'customer_display_models.dart';
import 'customer_display_service.dart';

class CustomerDisplaySettingsController extends GetxController {
  CustomerDisplaySettingsController(this.service);
  final CustomerDisplayService service;
  late final String scope = service.scope;
  late final String? actor = service.register.operator.value?.id;
  final draft = const CustomerDisplaySettings().obs;
  final loading = true.obs, saving = false.obs, uploading = false.obs;
  final error = RxnString();
  final previewFiles = <String, String>{}.obs;
  final previewMode = 'order'.obs;
  final textGeneration = 0.obs;
  int? version;
  bool get current =>
      scope == service.scope &&
      actor == service.register.operator.value?.id &&
      service.register.canAccessSettings;
  List<Json> get banks => service.register.sales.quotePaymentTypes
      .where((row) => row['kind'] == 'qr')
      .toList();
  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    version = null;
    loading.value = true;
    error.value = null;
    draft.value = service.settings;
    try {
      final result = await service.request();
      if (!current || isClosed) return;
      final settings = CustomerDisplaySettings.fromJson(result['settings']);
      final bankIds = banks.map((bank) => bank['id']).toSet();
      draft.value = CustomerDisplaySettings.fromJson({
        ...settings.toJson(),
        'bank_qr': {
          for (final entry in settings.bankQr.entries)
            if (bankIds.contains(entry.key)) entry.key: entry.value,
        },
      });
      version = result['version'] as int;
      textGeneration.value++;
      for (final key in ['logo_url', 'background_image_url']) {
        final url = draft.value.appearance.text(key);
        if (url.isNotEmpty) unawaited(warmPreview(url));
      }
    } catch (failure) {
      if (!isClosed) error.value = message(failure);
    } finally {
      if (!isClosed) loading.value = false;
    }
  }

  void change(String key, Object value) {
    if (!current || saving.value || uploading.value) return;
    draft.value = CustomerDisplaySettings.fromJson({
      ...draft.value.toJson(),
      key: value,
    });
  }

  void changeAppearance(String key, Object value) {
    change('appearance', draft.value.appearance.change(key, value).toJson());
    if (customerDisplayAppearanceFields[key]?['kind'] == 'url' &&
        value is String &&
        value.isNotEmpty &&
        customerDisplayMediaUrl(value)) {
      unawaited(warmPreview(value));
    }
  }

  void applyPreset(String key) =>
      change('appearance', draft.value.appearance.preset(key).toJson());
  void resetAppearance() {
    change('appearance', const CustomerDisplayAppearance().toJson());
    textGeneration.value++;
  }

  Future<void> warmPreview(String url, {bool qr = false}) async {
    try {
      final path = await service.media.resolve(
        scope,
        service.register.api.origin,
        url,
        maxBytes: qr ? 2 * 1024 * 1024 : null,
      );
      if (current && !isClosed) previewFiles[qr ? 'qr:$url' : url] = path;
    } catch (_) {
      /* The preview uses its branded fallback if an asset is offline. */
    }
  }

  Json previewData(Json base) {
    final settings = draft.value;
    String? lookup(String? url, {bool qr = false}) => url == null
        ? null
        : previewFiles[qr ? 'qr:$url' : url] ??
              service.pathFor(url, bankQr: qr);
    final lines = jsonRows(base['lines']);
    final currency = base['currency'] as String? ?? 'USD';
    final total = lines.isEmpty ? 800 : base['total'] as int? ?? 800;
    return {
      ...base,
      'mode': previewMode.value,
      'settings': settings.toJson(),
      'currency': currency,
      'business':
          base['business'] ??
          service.register.context['business']?['name'] ??
          'Your business',
      'language': settings.language == 'follow_pos'
          ? (AppLanguage.current.value?.languageCode ??
                Get.locale?.languageCode ??
                'km')
          : settings.language,
      'logo':
          lookup(settings.appearance.text('logo_url')) ??
          lookup(service.register.config['receipt_logo_url'] as String?),
      'background': lookup(settings.appearance.text('background_image_url')),
      'media': [
        for (final item in settings.media)
          {
            ...item,
            'path':
                lookup(item['url'] as String) ??
                (item['type'] == 'video' ? '' : null),
          },
      ],
      'lines': lines.isEmpty
          ? [
              {
                'name': 'Signature coffee',
                'quantity': 2,
                'details': 'Large · Oat milk',
                'total': 800,
              },
            ]
          : lines,
      if (lines.isEmpty) 'subtotal': 800,
      'total': total,
      'payment': {
        'name': banks.firstOrNull?['name'] ?? 'Bank QR',
        'amount': total,
        'currency': currency,
        'qr': lookup(settings.bankQr.values.firstOrNull, qr: true),
      },
      'success': {
        'total': total,
        'currency': currency,
        'received': {currency: total + 200},
        'change': {currency: 200},
      },
    };
  }

  void move(int index, int direction) {
    final items = [...draft.value.media];
    final next = index + direction;
    if (next < 0 || next >= items.length) return;
    final item = items.removeAt(index);
    items.insert(next, item);
    change('media', items);
  }

  void remove(int index) =>
      change('media', [...draft.value.media]..removeAt(index));
  void addUrl(
    String url,
    String type, {
    String? bank,
    String? appearanceImage,
  }) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !{'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        url.length > 2048) {
      error.value = 'cd_url_invalid';
      return;
    }
    if (appearanceImage != null) {
      changeAppearance(appearanceImage, url.trim());
    } else if (bank != null) {
      change('bank_qr', {...draft.value.bankQr, bank: url.trim()});
      unawaited(warmPreview(url.trim(), qr: true));
    } else if (draft.value.media.length < 10) {
      change('media', [
        ...draft.value.media,
        {'url': url.trim(), 'type': type},
      ]);
      if (type == 'image') unawaited(warmPreview(url.trim()));
    }
  }

  Future<void> pick({String? bank, String? appearanceImage}) async {
    if (uploading.value || saving.value || !current) return;
    error.value = null;
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(
            label: 'Media',
            extensions: [
              'png',
              'jpg',
              'jpeg',
              'webp',
              if (bank == null && appearanceImage == null) 'mp4',
            ],
            mimeTypes: [
              'image/png',
              'image/jpeg',
              'image/webp',
              if (bank == null && appearanceImage == null) 'video/mp4',
            ],
          ),
        ],
      );
      if (file == null || !current || isClosed) return;
      const mime = {
        'png': 'image/png',
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'webp': 'image/webp',
        'mp4': 'video/mp4',
      };
      final type = mime[file.name.split('.').last.toLowerCase()];
      final video = type == 'video/mp4';
      final limit =
          (bank != null
              ? 2
              : video
              ? 50
              : 8) *
          1024 *
          1024;
      if (type == null ||
          ((bank != null || appearanceImage != null) && video) ||
          await file.length() > limit) {
        throw const FormatException('cd_upload_limit');
      }
      uploading.value = true;
      final url = await service.upload(
        file.name,
        type,
        await file.readAsBytes(),
      );
      if (!current || isClosed) return;
      // change() intentionally blocks controls while an upload is in flight.
      uploading.value = false;
      addUrl(
        service.register.api.origin.resolve(url).toString(),
        video ? 'video' : 'image',
        bank: bank,
        appearanceImage: appearanceImage,
      );
    } catch (failure) {
      if (!isClosed) error.value = message(failure);
    } finally {
      if (!isClosed) uploading.value = false;
    }
  }

  Future<bool> save() async {
    if (!current || saving.value || uploading.value || version == null) {
      return false;
    }
    saving.value = true;
    error.value = null;
    try {
      await service.save(draft.value, version!);
      return current;
    } catch (failure) {
      if (!isClosed) error.value = message(failure);
      return false;
    } finally {
      if (!isClosed) saving.value = false;
    }
  }

  static String message(Object error) => error is PosApiError
      ? error.message
      : error is FormatException
      ? error.message
      : 'cd_save_failed';
}
