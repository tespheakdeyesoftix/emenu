import '../../core/pos_api.dart';
import 'customer_display_appearance.dart';
export 'customer_display_appearance.dart';

enum CustomerDisplayMode { idle, order, payment, success }

class CustomerDisplaySettings {
  const CustomerDisplaySettings({
    this.enabled = false,
    this.autoLaunch = false,
    this.promotionMode = 'image',
    this.media = const [],
    this.imageFit = 'cover',
    this.slideSeconds = 8,
    this.successSeconds = 6,
    this.layout = 'automatic',
    this.language = 'follow_pos',
    this.bankQr = const {},
    this.appearance = const CustomerDisplayAppearance(),
  });

  final bool enabled, autoLaunch;
  final String promotionMode, imageFit, layout, language;
  final int slideSeconds, successSeconds;
  final List<Json> media;
  final Map<String, String> bankQr;
  final CustomerDisplayAppearance appearance;

  factory CustomerDisplaySettings.fromJson(Object? value) {
    final row = value is Map ? jsonObject(value) : <String, dynamic>{};
    String option(String key, Set<String> values, String fallback) =>
        values.contains(row[key]) ? row[key] as String : fallback;
    int seconds(String key, int fallback, int min, int max) =>
        row[key] is int ? (row[key] as int).clamp(min, max) : fallback;
    return CustomerDisplaySettings(
      enabled: row['enabled'] == true,
      appearance: CustomerDisplayAppearance.fromJson(row['appearance']),
      autoLaunch: row['auto_launch'] == true,
      promotionMode: option('promotion_mode', {
        'image',
        'slideshow',
        'video',
      }, 'image'),
      imageFit: option('image_fit', {'cover', 'contain'}, 'cover'),
      layout: option('layout', {'automatic', 'orders_only'}, 'automatic'),
      language: option('language', {'follow_pos', 'en', 'km'}, 'follow_pos'),
      slideSeconds: seconds('slide_seconds', 8, 3, 60),
      successSeconds: seconds('success_seconds', 6, 5, 7),
      media: [
        for (final item
            in (row['media'] is List ? row['media'] as List : const []))
          if (item is Map &&
              item['url'] is String &&
              customerDisplayMediaUrl(item['url'] as String) &&
              {'image', 'video'}.contains(item['type']))
            {'url': item['url'], 'type': item['type']},
      ].take(10).toList(growable: false),
      bankQr: {
        if (row['bank_qr'] is Map)
          for (final entry in (row['bank_qr'] as Map).entries)
            if (entry.key is String &&
                entry.value is String &&
                customerDisplayMediaUrl(entry.value as String))
              entry.key as String: entry.value as String,
      },
    );
  }

  Json toJson() => {
    'schema_version': 1,
    'enabled': enabled,
    'auto_launch': autoLaunch,
    'promotion_mode': promotionMode,
    'media': [
      for (final item in media)
        if (item['url'] is String &&
            customerDisplayMediaUrl(item['url'] as String))
          {'url': item['url'], 'type': item['type']},
    ],
    'image_fit': imageFit,
    'slide_seconds': slideSeconds,
    'success_seconds': successSeconds,
    'layout': layout,
    'language': language,
    'bank_qr': {
      for (final entry in bankQr.entries)
        if (customerDisplayMediaUrl(entry.value)) entry.key: entry.value,
    },
    if (!appearance.isDefault)
      'appearance': CustomerDisplayAppearance.fromJson(appearance.values)
          .toJson(),
  };
}

class CustomerScreen {
  const CustomerScreen(this.id, this.name, {this.width = 0, this.height = 0});
  final String id, name;
  final int width, height;
  factory CustomerScreen.fromJson(Json row) => CustomerScreen(
    row['id'].toString(),
    row['name'] as String? ?? 'Display',
    width: (row['width'] as num?)?.toInt() ?? 0,
    height: (row['height'] as num?)?.toInt() ?? 0,
  );
}

/// Payment UI information only. Selecting or recording a tender is not settlement.
typedef CustomerPaymentPreview = ({
  String id,
  String name,
  String kind,
  String currency,
  int amount,
});

class CustomerCheckoutCompleted {
  const CustomerCheckoutCompleted(this.sale);
  final Json sale;
}
