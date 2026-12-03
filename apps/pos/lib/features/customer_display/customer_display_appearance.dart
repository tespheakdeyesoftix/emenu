import '../../core/pos_api.dart';
import 'customer_display_appearance_fields.dart';

export 'customer_display_appearance_fields.dart';

bool customerDisplayMediaUrl(String value) {
  if (RegExp(r'^/media/[a-zA-Z0-9_-]{1,80}$').hasMatch(value)) return true;
  final uri = Uri.tryParse(value);
  return value.length <= 2048 &&
      uri != null &&
      {'http', 'https'}.contains(uri.scheme) &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

class CustomerDisplayAppearance {
  const CustomerDisplayAppearance([this.values = const {}]);
  final Json values;
  Object value(String key) =>
      values[key] ?? customerDisplayAppearanceFields[key]!['value'] as Object;
  double number(String key) => (value(key) as num).toDouble();
  String text(String key) => value(key) as String;
  bool flag(String key) => value(key) as bool;
  bool get isDefault => customerDisplayAppearanceFields.keys.every(
    (key) => value(key) == customerDisplayAppearanceFields[key]!['value'],
  );

  factory CustomerDisplayAppearance.fromJson(Object? raw) {
    final input = raw is Map ? raw : const {};
    final result = <String, dynamic>{};
    for (final entry in customerDisplayAppearanceFields.entries) {
      final field = entry.value;
      final candidate = input[entry.key];
      var value = field['value'];
      switch (field['kind']) {
        case 'color':
          if (candidate is String &&
              RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(candidate)) {
            value = candidate.toUpperCase();
          }
        case 'number':
          if (candidate is num && candidate.isFinite) {
            value = candidate.clamp(field['min'] as num, field['max'] as num);
          }
        case 'choice':
          if ((field['choices'] as Map).containsKey(candidate)) {
            value = candidate;
          }
        case 'boolean':
          if (candidate is bool) value = candidate;
        case 'url':
          if (candidate is String &&
              (candidate.isEmpty || customerDisplayMediaUrl(candidate))) {
            value = candidate;
          }
        case 'text':
          if (candidate is String) {
            value = candidate.trim().substring(
              0,
              candidate.trim().length.clamp(0, field['maxLength'] as int),
            );
          }
      }
      result[entry.key] = value;
    }
    return CustomerDisplayAppearance(Map.unmodifiable(result));
  }
  CustomerDisplayAppearance change(String key, Object value) =>
      CustomerDisplayAppearance.fromJson({...toJson(), key: value});
  CustomerDisplayAppearance preset(String key) =>
      CustomerDisplayAppearance.fromJson({
        ...toJson(),
        for (final entry in customerDisplayAppearanceFields.entries)
          if (entry.value['group'] == 'colors') entry.key: entry.value['value'],
        ...Map<String, dynamic>.from(
          customerDisplayAppearancePresets[key]?['colors'] as Map? ?? {},
        ),
      });
  bool matchesPreset(String key) {
    final colors =
        customerDisplayAppearancePresets[key]?['colors'] as Map? ?? {};
    return customerDisplayAppearanceFields.entries
        .where((entry) => entry.value['group'] == 'colors')
        .every(
          (entry) =>
              value(entry.key) == (colors[entry.key] ?? entry.value['value']),
        );
  }

  Json toJson() => {
    for (final key in customerDisplayAppearanceFields.keys) key: value(key),
  };
}
