import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/api_endpoint.dart';
import '../register/register_controller.dart';
import 'customer_display_media.dart';
import 'customer_display_models.dart';
import 'customer_display_platform.dart';

class CustomerDisplayService extends GetxService {
  CustomerDisplayService(
    this.register, {
    CustomerDisplayPlatform? platform,
    CustomerDisplayMedia? media,
  }) : platform = platform ?? NativeCustomerDisplay(),
       media = media ?? CustomerDisplayMedia();
  final RegisterController register;
  final CustomerDisplayPlatform platform;
  final CustomerDisplayMedia media;
  final files = <String, String>{}.obs;
  String? pathFor(Object? reference, {bool bankQr = false}) =>
      reference is String ? files[bankQr ? 'qr:$reference' : reference] : null;
  String? _mediaKey;
  int _generation = 0;
  Json? _latest;
  bool _sending = false, _disposed = false;
  String get scope {
    final setup = register.installation.value;
    return '${setup?.apiOrigin}|${setup?.businessId}|${setup?.profileId}';
  }

  CustomerDisplaySettings get settings => CustomerDisplaySettings.fromJson(
    register.snapshot.value == null
        ? null
        : register.config['customer_display'],
  );

  Future<Json> request({Json? body}) async {
    if (!register.posFeatureEnabled('customer_display')) {
      throw const FormatException('POS_FEATURE_DISABLED');
    }
    final expected = scope;
    final actor = register.operator.value?.id;
    final setup = register.installation.value;
    if (!register.canAccessSettings || actor == null || setup == null) {
      throw const FormatException('PERMISSION_DENIED');
    }
    if (!register.online.value) {
      throw const FormatException('online_internet_required');
    }
    if ((register.context['capabilities'] as Map?)?['customer_display'] !=
        true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    final result = await register.access.withSession(
      register.api,
      actor,
      (token) => register.api.request(
        ApiEndpoint.customerDisplaySettings,
        token: token,
        method: body == null ? 'GET' : 'PUT',
        body: body,
      ),
      profileId: setup.profileId,
    );
    if (expected != scope ||
        actor != register.operator.value?.id ||
        !register.posFeatureEnabled('customer_display') ||
        !register.canAccessSettings) {
      throw const FormatException('SELECTION_CHANGED');
    }
    return result;
  }

  Future<void> save(CustomerDisplaySettings value, int version) async {
    final expected = scope;
    final response = await request(
      body: {
        'settings': {
          ...value.toJson(),
          'appearance': CustomerDisplayAppearance.fromJson(
            value.appearance.values,
          ).toJson(),
        },
        'version': version,
      },
    );
    if (response['settings'] is! Map ||
        !(response['settings'] as Map).containsKey('appearance')) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    final saved = CustomerDisplaySettings.fromJson(response['settings']);
    if (expected != scope) throw const FormatException('SELECTION_CHANGED');
    await register.database.customStatement(
      "UPDATE profile_snapshots SET payload=json_set(payload, '\$.context.profile.config.customer_display', json(?)) WHERE profile_id=?",
      [jsonEncode(saved.toJson()), register.installation.value!.profileId],
    );
    if (expected != scope) return;
    final current = register.snapshot.value;
    if (current != null) {
      register.applyProfileSnapshot({
        ...current,
        'context': {
          ...register.context,
          'profile': {
            ...jsonObject(register.context['profile']),
            'config': {...register.config, 'customer_display': saved.toJson()},
          },
        },
      });
    }
  }

  Future<String> upload(String filename, String mime, List<int> bytes) async {
    if (!register.posFeatureEnabled('customer_display')) {
      throw const FormatException('POS_FEATURE_DISABLED');
    }
    final expected = scope;
    final setup = register.installation.value;
    final actor = register.operator.value?.id;
    if (!register.canAccessSettings || setup == null || actor == null) {
      throw const FormatException('PERMISSION_DENIED');
    }
    if (!register.online.value) {
      throw const FormatException('online_internet_required');
    }
    final result = await register.access.withSession(
      register.api,
      actor,
      (token) =>
          register.api.uploadCustomerDisplayMedia(token, filename, mime, bytes),
      profileId: setup.profileId,
    );
    if (scope != expected || actor != register.operator.value?.id) {
      throw const FormatException('SELECTION_CHANGED');
    }
    return result['url'] as String;
  }

  Future<void> prepareMedia() async {
    final setup = register.installation.value;
    if (setup == null ||
        _disposed ||
        !register.posFeatureEnabled('customer_display')) {
      return;
    }
    final config = settings;
    final logo = register.config['receipt_logo_url'] as String?;
    final entries = [
      ...config.media,
      for (final url in config.bankQr.values)
        {'url': url, 'type': 'image', 'qr': true},
      if (logo != null && logo.isNotEmpty) {'url': logo, 'type': 'image'},
      for (final key in ['logo_url', 'background_image_url'])
        if (config.appearance.text(key).isNotEmpty)
          {'url': config.appearance.text(key), 'type': 'image'},
    ];
    final key = '$scope|${jsonEncode(entries)}';
    if (key == _mediaKey) return;
    _mediaKey = key;
    final generation = ++_generation;
    files.clear();
    // Bound simultaneous downloads on small SUNMI devices.
    for (var offset = 0; offset < entries.length; offset += 3) {
      if (_disposed || generation != _generation) break;
      await Future.wait(
        entries.skip(offset).take(3).map((entry) async {
          try {
            final path = await media.resolve(
              scope,
              register.api.origin,
              entry['url'] as String,
              video: entry['type'] == 'video',
              maxBytes: entry['qr'] == true ? 2 * 1024 * 1024 : null,
            );
            if (!_disposed && generation == _generation) {
              final url = entry['url'] as String;
              files[entry['qr'] == true ? 'qr:$url' : url] = path;
            }
          } catch (_) {
            /* Fall back to the branded welcome screen. */
          }
        }),
      );
    }
    if (!_disposed && generation == _generation && files.isNotEmpty) {
      try {
        await media.prune(files.values.toSet());
      } catch (_) {
        /* Cache maintenance must not interrupt a sale. */
      }
    }
  }

  void retryMedia() {
    _mediaKey = null;
    unawaited(prepareMedia());
  }

  void publish(Json snapshot) {
    _latest = snapshot;
    if (!_sending && !_disposed) unawaited(_drain());
  }

  Future<void> _drain() async {
    _sending = true;
    try {
      while (_latest != null && !_disposed) {
        final next = _latest!;
        _latest = null;
        try {
          await platform.publish(next);
        } catch (_) {
          /* No attached screen. */
        }
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> shutdown() async {
    if (_disposed) return;
    _disposed = true;
    ++_generation;
    try {
      await platform.close();
    } catch (_) {
      /* Already closed. */
    }
    platform.dispose();
    media.dispose();
  }

  @override
  void onClose() {
    unawaited(shutdown());
    super.onClose();
  }
}
