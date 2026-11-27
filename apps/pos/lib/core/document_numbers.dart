import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'api_endpoint.dart';
import 'pos_api.dart';
import 'register_database.dart';

String _period(Map series, String date) {
  final compact = date.replaceAll('-', '');
  return switch (series['reset']) {
    'continues' => '',
    'daily' => compact,
    'monthly' => compact.substring(0, 6),
    'yearly' => compact.substring(0, 4),
    null =>
      (series['pattern'] as String).contains('{YYYYMM}')
          ? compact.substring(0, 6)
          : (series['pattern'] as String).contains('{YYYY}')
          ? compact.substring(0, 4)
          : '',
    _ => throw const FormatException('INVALID_DOCUMENT_RANGE'),
  };
}

String _prefix(Map series, String date) => (series['pattern'] as String)
    .replaceAll('{YYYYMMDD}', date.replaceAll('-', ''))
    .replaceAll('{YYYYMM}', date.substring(0, 7).replaceAll('-', ''))
    .replaceAll('{YYYY}', date.substring(0, 4))
    .replaceAll('{MM}', date.substring(5, 7))
    .replaceAll('{DD}', date.substring(8, 10));

// A continuous counter can still have a date in its printed prefix.
String _scope(Map series, String date) => series['id'] == null
    ? ''
    : jsonEncode([series['id'], series['revision'], _prefix(series, date)]);

Future<void> refreshDocumentRanges(
  RegisterDatabase db,
  PosApi api,
  String token,
  Json context, {
  required bool storeOperations,
}) async {
  final numbering = context['document_numbering'] as Map?;
  final series = numbering?['series'] as Map?;
  if (series == null || context['read_only'] == true) return;
  final profile = jsonObject(context['profile']);
  final config = jsonObject(profile['config']);
  final today = DateTime.parse("${context['local_date']}T00:00:00Z");
  final activeDate =
      (context['working_day'] as Map?)?['business_date'] as String?;
  final jobs = <Future<void>>[];
  for (final entry in series.entries) {
    if (entry.key != 'sale' &&
        (!storeOperations || config['${entry.key}_enabled'] != true)) {
      continue;
    }
    final pattern = entry.value['pattern'] as String;
    final definition = entry.value as Map;
    final dates = <String, String>{};
    void add(String date) =>
        dates[jsonEncode([
              _period(definition, date),
              _prefix(definition, date),
            ])] =
            date;
    add(context['local_date'] as String);
    if (activeDate != null) add(activeDate);
    if (definition['reset'] == 'daily' ||
        pattern.contains('{DD}') ||
        pattern.contains('{YYYYMMDD}')) {
      add(
        today.add(const Duration(days: 1)).toIso8601String().substring(0, 10),
      );
    } else if (definition['reset'] == 'monthly' ||
        pattern.contains('{MM}') ||
        pattern.contains('{YYYYMM}')) {
      add(
        DateTime.utc(
          today.year,
          today.month + 1,
        ).toIso8601String().substring(0, 10),
      );
    } else if (pattern.contains('{YYYY}')) {
      add('${today.year + 1}-01-01');
    }
    for (final date in dates.values) {
      jobs.add(
        _replenish(
          db,
          api,
          token,
          profile['branch_id'] as String,
          profile['id'] as String,
          entry.key as String,
          numbering!['revision'] as int,
          definition,
          date,
        ),
      );
    }
  }
  await Future.wait(jobs);
}

Future<void> _replenish(
  RegisterDatabase db,
  PosApi api,
  String token,
  String branch,
  String profile,
  String kind,
  int revision,
  Map definition,
  String date,
) async {
  final period = _period(definition, date);
  final seriesScope = _scope(definition, date);
  final cacheRevision = definition['revision'] as int? ?? revision;
  final keys = [
    Variable(branch),
    Variable(profile),
    Variable(kind),
    Variable(cacheRevision),
    Variable(period),
    Variable(seriesScope),
  ];
  const scope =
      'branch_id=? AND profile_id=? AND kind=? AND revision=? AND period=? AND series_scope=?';
  final request = await db.transaction(() async {
    final rows = await db
        .customSelect(
          'SELECT id,next_value,last_value FROM document_ranges WHERE $scope AND (next_value IS NULL OR next_value<=last_value)',
          variables: keys,
        )
        .get();
    var available = 0;
    String? pending;
    for (final row in rows) {
      final next = row.readNullable<int>('next_value');
      if (next == null) {
        pending = row.read<String>('id');
      } else {
        available += row.read<int>('last_value') - next + 1;
      }
    }
    if (available > (kind == 'sale' ? 64 : 2)) return null;
    if (pending != null) return pending;
    final id = const Uuid().v4();
    await db.customStatement(
      'INSERT INTO document_ranges(id,branch_id,profile_id,kind,revision,period,series_scope) VALUES(?,?,?,?,?,?,?)',
      [id, branch, profile, kind, cacheRevision, period, seriesScope],
    );
    return id;
  });
  if (request == null) return;
  final reply = await api.request(
    ApiEndpoint.documentNumberRanges,
    method: 'POST',
    token: token,
    body: {
      'kind': kind,
      'business_date': date,
      'revision': revision,
      'series_id': ?definition['id'],
      'request_id': request,
    },
  );
  final range = jsonObject(reply['range']);
  if (range['id'] != request ||
      range['kind'] != kind ||
      range['period'] != period ||
      (definition['id'] != null &&
          (range['series_id'] != definition['id'] ||
              range['prefix'] != _prefix(definition, date) ||
              range['digits'] != definition['digits']))) {
    throw const FormatException('INVALID_DOCUMENT_RANGE');
  }
  // Concurrent refreshes or a retry after a lost reply must never rewind a used range.
  await db.customStatement(
    'UPDATE document_ranges SET prefix=?,digits=?,next_value=?,last_value=? WHERE id=? AND next_value IS NULL',
    [
      range['prefix'],
      range['digits'],
      range['first_value'],
      range['last_value'],
      request,
    ],
  );
}

Future<Json> issueDocumentNumber(
  RegisterDatabase db,
  Json context,
  String kind,
  String date,
) async {
  final numbering = context['document_numbering'] as Map?;
  final series = (numbering?['series'] as Map?)?[kind] as Map?;
  final binding = (context['profile']?['config'] as Map?)?['${kind}_series_id'];
  if (binding != null && binding != series?['id']) {
    throw const PosApiError(
      409,
      'DOCUMENT_SERIES_CHANGED',
      'Refresh the register to load the assigned document series.',
    );
  }
  if (series == null) return {};
  final period = _period(series, date);
  // The caller's register command transaction includes the document and its outbox record.
  final row = await db
      .customSelect(
        'UPDATE document_ranges SET next_value=next_value+1 WHERE id=('
        'SELECT id FROM document_ranges WHERE branch_id=? AND profile_id=? AND kind=? AND revision=? AND period=? '
        'AND series_scope=? AND next_value<=last_value ORDER BY next_value LIMIT 1) '
        'RETURNING id,prefix,digits,next_value-1 AS ordinal',
        variables: [
          Variable(context['profile']['branch_id'] as String),
          Variable(context['profile']['id'] as String),
          Variable(kind),
          Variable(series['revision'] as int? ?? numbering!['revision'] as int),
          Variable(period),
          Variable(_scope(series, date)),
        ],
      )
      .getSingleOrNull();
  if (row == null) {
    throw const PosApiError(
      409,
      'DOCUMENT_RANGE_EMPTY',
      'Reconnect and refresh this register to get more document numbers.',
    );
  }
  final ordinal = row.read<int>('ordinal');
  return {
    'document_number':
        row.read<String>('prefix') +
        ordinal.toString().padLeft(row.read<int>('digits'), '0'),
    'document_claim': {'range_id': row.read<String>('id'), 'ordinal': ordinal},
  };
}
