import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';

import '../../ui/translations.dart';

enum ShiftReportLanguage {
  pos,
  km,
  en;

  static ShiftReportLanguage fromJson(Object? value) => switch (value) {
    'km' => km,
    'en' => en,
    _ => pos,
  };

  ShiftReportLanguage get resolved => this != pos
      ? this
      : Get.locale?.languageCode == 'km'
      ? km
      : en;

  String translate(String key) => PosTranslations.labelFor(key, resolved.name);

  Locale get locale => Locale(resolved.name);

  Future<MaterialLocalizations> loadMaterialLocalizations() =>
      GlobalMaterialLocalizations.delegate.load(locale);
}

class ShiftReportLanguageField extends StatelessWidget {
  const ShiftReportLanguageField({
    super.key,
    required this.initialValue,
    required this.onChanged,
  });

  final ShiftReportLanguage initialValue;
  final ValueChanged<ShiftReportLanguage>? onChanged;

  @override
  Widget build(BuildContext context) =>
      DropdownButtonFormField<ShiftReportLanguage>(
        initialValue: initialValue,
        isExpanded: true,
        decoration: InputDecoration(labelText: 'report_print_language'.tr),
        items: [
          for (final language in ShiftReportLanguage.values)
            DropdownMenuItem(
              value: language,
              child: Text('report_language_${language.name}'.tr),
            ),
        ],
        onChanged: onChanged == null
            ? null
            : (language) {
                if (language != null) onChanged!(language);
              },
      );
}
