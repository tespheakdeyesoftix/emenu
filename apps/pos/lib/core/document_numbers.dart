import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'api_endpoint.dart';
import 'pos_api.dart';
import 'register_database.dart';

String _period(String pattern, String date) {
  if (pattern.contains('{YYYYMM}'))
    return date.substring(0, 7).replaceAll('-', '');
  return pattern.contains('{YYYY}') ? date.substring(0, 4) : '';
}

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
  final today = DateTime.parse(context['local_date'] as String);
  final activeDate =
      (context['working_day'] as Map?)?['business_date'] as String?;
  final jobs = <Future<void>>[];
  for (final entry in series.entries) {
    if (entry.key != 'sale' &&
        (!storeOperations || config['${entry.key}_enabled'] != true))
      continue;
    final pattern = entry.value['pattern'] as String;
    final dates = <String, String>{};
    void add(String date) => dates[_period(pattern, date)] = date;
    add(context['local_date'] as String);
    if (activeDate != null) add(activeDate);
    if (pattern.contains('{YYYYMM}')) {
      add(
        DateTime.utc(
          today.year,
          today.month + 1,
        ).toIso8601String().substring(0, 10),
      );
    } else if (pattern.contains('{YYYY}')) {
      add('${today.year + 1}-01-01');
    }
    for (final period in dates.entries) {
      jobs.add(
        _replenish(
          db,
          api,
          token,
          profile['branch_id'] as String,
          profile['id'] as String,
          entry.key as String,
          numbering!['revision'] as int,
          period.key,
          period.value,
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
  String period,
  String date,
) async {
  final keys = [
    Variable(branch),
    Variable(profile),
    Variable(kind),
    Variable(revision),
    Variable(period),
  ];
  const scope =
      'branch_id=? AND profile_id=? AND kind=? AND revision=? AND period=?';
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
      'INSERT INTO document_ranges(id,branch_id,profile_id,kind,revision,period) VALUES(?,?,?,?,?,?)',
      [id, branch, profile, kind, revision, period],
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
      'request_id': request,
    },
  );
  final range = jsonObject(reply['range']);
  if (range['id'] != request ||
      range['kind'] != kind ||
      range['period'] != period) {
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
  if (series == null) return {};
  final period = _period(series['pattern'] as String, date);
  // The caller's register command transaction includes the document and its outbox record.
  final row = await db
      .customSelect(
        'UPDATE document_ranges SET next_value=next_value+1 WHERE id=('
        'SELECT id FROM document_ranges WHERE branch_id=? AND profile_id=? AND kind=? AND revision=? AND period=? '
        'AND next_value<=last_value ORDER BY next_value LIMIT 1) '
        'RETURNING id,prefix,digits,next_value-1 AS ordinal',
        variables: [
          Variable(context['profile']['branch_id'] as String),
          Variable(context['profile']['id'] as String),
          Variable(kind),
          Variable(numbering!['revision'] as int),
          Variable(period),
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
