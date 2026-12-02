import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device-wide UI language, available before a business or operator is selected.
class AppLanguage {
  const AppLanguage({this.storage = const FlutterSecureStorage()});

  final FlutterSecureStorage storage;
  static const storageKey = 'emenu.pos.language.v1';
  static const defaultLocale = Locale('km');

  Future<Locale> restore() async {
    final code = await storage.read(key: storageKey);
    return code == 'en' ? const Locale('en') : defaultLocale;
  }

  Future<void> save(Locale locale) {
    if (!{'km', 'en'}.contains(locale.languageCode)) {
      throw ArgumentError.value(locale, 'locale', 'Unsupported app language');
    }
    return storage.write(key: storageKey, value: locale.languageCode);
  }
}
