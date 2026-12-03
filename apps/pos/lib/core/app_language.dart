import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device-wide UI language, available before a business or operator is selected.
class AppLanguage {
  const AppLanguage({this.storage = const FlutterSecureStorage()});

  final FlutterSecureStorage storage;
  static const storageKey = 'emenu.pos.language.v1';
  static const defaultLocale = Locale('km');

  /// The restored or successfully saved device language. Secondary displays
  /// subscribe here because their Flutter engine does not rebuild with Get.
  static final current = ValueNotifier<Locale?>(null);

  Future<Locale> restore() async {
    final code = await storage.read(key: storageKey);
    final locale = code == 'en' ? const Locale('en') : defaultLocale;
    current.value = locale;
    return locale;
  }

  Future<void> save(Locale locale) async {
    if (!{'km', 'en'}.contains(locale.languageCode)) {
      throw ArgumentError.value(locale, 'locale', 'Unsupported app language');
    }
    await storage.write(key: storageKey, value: locale.languageCode);
    current.value = locale;
  }
}
