import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import '../../core/pos_api.dart';
import '../../core/register_database.dart';

class SummaryReportSettings {
  const SummaryReportSettings({
    this.hidden = const {},
    this.autoPrint = false,
    this.printerId,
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
  final bool autoPrint;
  final String? printerId;
  bool shows(String section) => !hidden.contains(section);

  factory SummaryReportSettings.fromJson(Json row) => SummaryReportSettings(
    hidden: (row['hidden'] as List? ?? []).whereType<String>().toSet(),
    autoPrint: row['auto_print'] == true,
    printerId: row['printer'] as String?,
  );
  Json toJson() => {
    'hidden': hidden.toList(),
    'auto_print': autoPrint,
    'printer': printerId,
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
