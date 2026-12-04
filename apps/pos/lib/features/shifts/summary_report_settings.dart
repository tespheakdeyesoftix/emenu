import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import 'shift_report_language.dart';

enum ShiftReportType {
  sales('report_sales_summary', 'report_sales_summary'),
  transactions('report_sale_transactions', 'report_sale_transactions'),
  products('report_sale_products', 'report_tab_products'),
  drawer('report_drawer_reconciliation', 'report_tab_drawer');

  const ShiftReportType(this.label, this.tabLabel);
  final String label, tabLabel;

  bool get needsBills => this == sales || this == transactions;

  bool hasPrintData(Json data) => switch (this) {
    transactions => data['bill_rows'] is List,
    products => data['product_rows'] is List,
    _ => true,
  };
}

class SummaryReportSettings {
  const SummaryReportSettings({
    this.hidden = const {},
    this.autoPrintReports = const {},
    this.printerId,
    this.printLanguage = ShiftReportLanguage.pos,
  });

  static const sections = [
    'report_sale_breakdown',
    'report_revenue_group_breakdown',
    'report_payment_breakdown',
    'report_cash_drawer_breakdown',
    'shift_closing_counts',
    'report_sale_transactions',
    'report_void_bills',
    'cart_note',
  ];
  final Set<String> hidden;
  final Set<ShiftReportType> autoPrintReports;
  final String? printerId;
  final ShiftReportLanguage printLanguage;
  bool shows(String section) => !hidden.contains(section);

  SummaryReportSettings copyWith({
    Set<String>? hidden,
    Set<ShiftReportType>? autoPrintReports,
    String? printerId,
    bool clearPrinter = false,
    ShiftReportLanguage? printLanguage,
  }) => SummaryReportSettings(
    hidden: hidden ?? this.hidden,
    autoPrintReports: autoPrintReports ?? this.autoPrintReports,
    printerId: clearPrinter ? null : printerId ?? this.printerId,
    printLanguage: printLanguage ?? this.printLanguage,
  );

  factory SummaryReportSettings.fromJson(Json row) => SummaryReportSettings(
    hidden: (row['hidden'] as List? ?? []).whereType<String>().toSet(),
    autoPrintReports: {
      if (row['auto_print_reports'] case final List names)
        ...ShiftReportType.values.where((type) => names.contains(type.name))
      else if (row['auto_print'] == true)
        ShiftReportType.sales,
    },
    printerId: row['printer'] as String?,
    printLanguage: ShiftReportLanguage.fromJson(row['print_language']),
  );
  Json toJson() => {
    'hidden': hidden.toList(),
    'auto_print': autoPrintReports.contains(ShiftReportType.sales),
    'auto_print_reports': [
      for (final type in ShiftReportType.values)
        if (autoPrintReports.contains(type)) type.name,
    ],
    'printer': printerId,
    'print_language': printLanguage.name,
  };
}

extension LocalReportSettings on RegisterDatabase {
  Future<void> _ensureReportSettings() => customStatement(
    'CREATE TABLE IF NOT EXISTS summary_report_settings '
    '(profile_id TEXT PRIMARY KEY, settings TEXT NOT NULL)',
  );

  Future<({SummaryReportSettings shift, SummaryReportSettings day})>
  reportSettings(String profileId) async {
    await _ensureReportSettings();
    final row = await customSelect(
      'SELECT settings FROM summary_report_settings WHERE profile_id = ?',
      variables: [Variable.withString(profileId)],
    ).getSingleOrNull();
    final settings = row == null
        ? <String, dynamic>{}
        : jsonObjectFromString(row.read<String>('settings'));
    return (
      shift: SummaryReportSettings.fromJson(
        jsonObject(settings['shift'] ?? {}),
      ),
      day: SummaryReportSettings.fromJson(jsonObject(settings['day'] ?? {})),
    );
  }

  Future<void> saveReportSettings(
    String profileId,
    SummaryReportSettings shift,
    SummaryReportSettings day,
  ) async {
    await _ensureReportSettings();
    await customStatement(
      'INSERT OR REPLACE INTO summary_report_settings(profile_id,settings) VALUES(?,?)',
      [
        profileId,
        jsonEncode({'shift': shift.toJson(), 'day': day.toJson()}),
      ],
    );
  }
}
