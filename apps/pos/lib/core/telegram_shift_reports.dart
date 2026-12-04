import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../features/shifts/shift_report_ticket.dart';
import '../features/shifts/summary_report_settings.dart';
import '../features/shifts/thermal_report_paper.dart';
import '../ui/translations.dart';
import 'pos_api.dart';

enum TelegramReportFormat { text, pdf }

enum TelegramReportLanguage {
  pos,
  km,
  en;

  Locale get locale =>
      this == pos ? Get.locale ?? const Locale('en') : Locale(name);

  TelegramReportLanguage get resolved => this != pos
      ? this
      : locale.languageCode == 'km'
      ? km
      : en;

  String translate(String key) => PosTranslations.labelFor(key, resolved.name);
}

class TelegramReportDelivery {
  const TelegramReportDelivery({
    this.format = TelegramReportFormat.text,
    this.hidden = const {},
    this.language = TelegramReportLanguage.pos,
  });

  factory TelegramReportDelivery.fromJson(Json value) => TelegramReportDelivery(
    format: value['format'] == 'pdf'
        ? TelegramReportFormat.pdf
        : TelegramReportFormat.text,
    hidden: {
      if (value['hidden'] case final List hidden)
        ...SummaryReportSettings.sections.where(hidden.contains),
    },
    language: switch (value['language']) {
      'km' => TelegramReportLanguage.km,
      'en' => TelegramReportLanguage.en,
      _ => TelegramReportLanguage.pos,
    },
  );

  final TelegramReportFormat format;
  final Set<String> hidden;
  final TelegramReportLanguage language;

  bool get includeBills => const {
    'report_revenue_group_breakdown',
    'report_sale_transactions',
    'report_void_bills',
  }.any((section) => !hidden.contains(section));

  Json toJson() => {
    'format': format.name,
    'hidden': hidden.toList(),
    'language': language.name,
  };

  TelegramReportDelivery copyWith({
    TelegramReportFormat? format,
    Set<String>? hidden,
    TelegramReportLanguage? language,
  }) => TelegramReportDelivery(
    format: format ?? this.format,
    hidden: hidden ?? this.hidden,
    language: language ?? this.language,
  );
}

String telegramReportDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/'
    '${date.year.toString().padLeft(4, '0')}';

String telegramReportFilename(
  Json closing, {
  required bool day,
  required TelegramReportLanguage language,
}) {
  final reference = shiftReportReference(
    closing['id'] as String,
    closing['document_number'],
  ).replaceFirst(RegExp(r'^#'), '');
  final businessDate = DateTime.tryParse(
    closing['business_date']?.toString() ?? '',
  );
  final timestamp = DateTime.tryParse(closing['closed_at']?.toString() ?? '');
  final timezone = closing['timezone'];
  final date =
      businessDate ??
      (timestamp != null && timezone is String
          ? tz.TZDateTime.from(timestamp, tz.getLocation(timezone))
          : timestamp);
  return [
    language.translate(day ? 'telegram_working' : 'telegram_cashier'),
    if (reference.isNotEmpty) reference,
    if (date != null) telegramReportDate(date).replaceAll('/', '-'),
  ].join(' - ');
}

String telegramReportCaption(Json closing, TelegramReportLanguage language) =>
    '${language.translate('report_closed_by')}: '
    '${shiftPerson(closing, 'closed_by', translate: language.translate)}';

Future<List<TicketLine>> telegramReportLines(
  Json report,
  Json business,
  TelegramReportDelivery delivery, {
  required bool day,
  required bool manager,
  bool test = false,
}) async {
  final language = delivery.language.resolved;
  final locale = language.locale;
  final delegate = GlobalMaterialLocalizations.delegate;
  final material = await delegate.load(
    delegate.isSupported(locale) ? locale : const Locale('en'),
  );
  return [
    if (test) TicketLine.title(language.translate('telegram_test_report')),
    ...shiftReportLines(
      material,
      report,
      business,
      ShiftReportType.sales,
      day: day,
      manager: manager,
      use24: true,
      settings: SummaryReportSettings(hidden: delivery.hidden),
      generatedAt: DateTime.now().toUtc(),
      dateFormat: telegramReportDate,
      translate: language.translate,
    ),
  ];
}

const _telegramReportWidth = 36;

String telegramReportText(List<TicketLine> lines) =>
    lines.expand(_telegramReportRows).join('\n');

Iterable<String> _telegramReportRows(TicketLine line) sync* {
  if (line.style == TicketStyle.divider) {
    yield '-' * _telegramReportWidth;
    return;
  }
  if (line.style == TicketStyle.section) yield '';
  final value = line.amount?.trim();
  if (value == null || value.isEmpty) {
    yield* _wrapReportText(line.semanticsLabel, _telegramReportWidth);
    return;
  }

  const gap = 2;
  const minimumLabelWidth = 12;
  final valueWidth = math.min(
    value.characters.length,
    _telegramReportWidth - minimumLabelWidth - gap,
  );
  final labels = _wrapReportText(
    line.label,
    _telegramReportWidth - valueWidth - gap,
  ).toList();
  final values = _wrapReportText(value, valueWidth).toList();
  for (var index = 0; index < math.max(labels.length, values.length); index++) {
    final label = index < labels.length ? labels[index] : '';
    final amount = index < values.length ? values[index] : '';
    if (amount.isEmpty) {
      yield label;
    } else {
      final padding =
          _telegramReportWidth -
          label.characters.length -
          amount.characters.length;
      yield '$label${' ' * padding}$amount';
    }
  }
}

Iterable<String> _wrapReportText(String text, int width) sync* {
  for (final paragraph in text.replaceAll('\t', ' ').split('\n')) {
    var remaining = paragraph.trim().characters;
    while (remaining.length > width) {
      final prefix = remaining.take(width).toString();
      final space = prefix.lastIndexOf(' ');
      final count = space > 0 && remaining.elementAt(width) != ' '
          ? prefix.substring(0, space).characters.length
          : width;
      yield remaining.take(count).toString().trimRight();
      remaining = remaining.skip(count).toString().trimLeft().characters;
    }
    yield remaining.toString();
  }
}

Json sampleTelegramReport({required bool day, required String currency}) {
  final amount = currency == 'KHR' ? 40000 : 1000;
  final cash = {
    'payment_type_id': 'cash',
    'payment_type_name': 'Cash',
    'payment_kind': 'cash',
    'currency': currency,
  };
  return {
    'id': day ? 'sample-day' : 'sample-shift',
    'document_number': day ? 'SAMPLE-WD-001' : 'SAMPLE-SH-001',
    'base_currency': currency,
    'business_date': '2026-12-04',
    'timezone': 'Asia/Phnom_Penh',
    'branch_name': 'Sample Branch',
    'profile_name': 'Sample Register',
    'profile_names': ['Sample Register'],
    'opened_at': '2026-12-04T02:00:00Z',
    'opened_by_name': 'Sample Cashier',
    'closed_at': '2026-12-04T10:00:00Z',
    'closed_by_name': 'Sample Manager',
    'sales': [
      {
        'currency': currency,
        'paid_bills': 1,
        'guests': 2,
        'billed_minor': amount,
        'subtotal_minor': amount,
        'amount_minor': amount,
        'discount_minor': 0,
        'tax_minor': 0,
        'refunds_minor': 0,
        'tip_minor': 0,
      },
    ],
    'payments': [
      {...cash, 'amount_minor': amount},
    ],
    'revenue_rows': [
      {
        'currency': currency,
        'revenue_group': 'food',
        'name': 'Food',
        'amount_minor': amount,
      },
    ],
    'cash': [
      {'currency': currency, 'kind': 'opening', 'amount_minor': amount},
    ],
    'closing_counts': [
      {
        ...cash,
        'expected_minor': 2 * amount,
        'declared_minor': 2 * amount,
        'variance_minor': 0,
      },
    ],
    'bill_rows': [
      {
        'id': 'sample-sale',
        'document_number': 'SAMPLE-001',
        'currency': currency,
        'at': '2026-12-04T09:00:00Z',
        'status': 'paid',
        'discount_minor': 0,
        'total_minor': amount,
      },
    ],
    'note': 'Sample closing note',
  };
}
