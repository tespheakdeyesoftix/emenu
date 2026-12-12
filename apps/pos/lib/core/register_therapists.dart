import 'dart:convert';

import 'package:drift/drift.dart';

import '../features/sales/sale/cart_line.dart';
import '../features/sales/sale/employee_commission.dart';
import 'pos_api.dart';
import 'register_database.dart';
import 'register_operating.dart';

bool registerSupportsTherapists(Json context) {
  final business = context['business'];
  return business is Map &&
      business['business_type'] == 'Spa & Massage' &&
      business['business_type_group'] == 'health_beauty';
}

String? _branch(Json context) =>
    (context['branch']?['id'] ?? context['profile']?['branch_id']) as String?;

String? _billBranch(Json bill) =>
    (bill['branch_id'] ?? bill['receipt']?['branch_id']) as String?;

Json? cachedEmployeeAssignment(
  Json context,
  DateTime time, {
  String? workDate,
}) {
  final directory = context['employee_assignment'];
  if (directory is! Json) return null;
  final branch = _branch(context);
  if (directory['branch_id'] != null && directory['branch_id'] != branch) {
    return null;
  }
  final date = workDate ?? registerLocalDate(context, time);
  final currentDate = directory['work_date'] == date;
  final offlineRoster = directory['offline_employees'];
  final employees = jsonRows(
    offlineRoster ?? (currentDate ? directory['employees'] : null),
  );
  return {
    ...directory,
    'work_date': date,
    'employees': [
      for (final row in employees)
        if (row['allow_pos_assignment'] == 1)
          if (!currentDate)
            {...row, 'attendance_status': 'unrecorded'}
          else if (const [
            'present',
            'unrecorded',
          ].contains(row['attendance_status']))
            row,
    ],
  };
}

int? registerServiceDuration(CartLine line, String employeeId) {
  final override = line.serviceDurationMinutes;
  if (override != null) return override;
  final rates = (line.commissions ?? const <EmployeeCommission>[]).where(
    (row) => row.employeeId == employeeId,
  );
  return rates
          .where((row) => row.type == CommissionRateType.standard)
          .map((row) => row.durationMinutes)
          .whereType<int>()
          .firstOrNull ??
      rates.map((row) => row.durationMinutes).whereType<int>().firstOrNull;
}

CartLine startRegisterServices(CartLine line, DateTime time) {
  final timings = jsonRows(line.order['service_timings']).toList();
  final existing = timings.map((row) => row['employee_id']).toSet();
  for (final commission in line.commissions ?? const <EmployeeCommission>[]) {
    final employeeId = commission.employeeId;
    if (!existing.add(employeeId)) continue;
    if (registerServiceDuration(line, employeeId) case final int minutes
        when minutes > 0) {
      timings.add({
        'employee_id': employeeId,
        'service_started_at': time.toUtc().toIso8601String(),
        'planned_duration_min': minutes,
      });
    }
  }
  return timings.isEmpty
      ? line
      : line.withQuantity(
          line.quantity,
          order: {...line.order, 'service_timings': timings},
        );
}

List<Json> restoreRegisterServiceTimings(Json original, Iterable<Json> parts) {
  final timings = <Object?, Map<Object?, Json>>{};
  for (final part in parts) {
    for (final line in jsonRows(part['lines'])) {
      for (final timing in jsonRows(line['service_timings'])) {
        final employees = timings.putIfAbsent(line['line_key'], () => {});
        final employee = timing['employee_id'];
        if (employees.containsKey(employee)) {
          throw const FormatException('SPLIT_RESTORE_CHANGED');
        }
        employees[employee] = timing;
      }
    }
  }
  return [
    for (final line in jsonRows(original['lines']))
      {...line, 'service_timings': ?timings[line['line_key']]?.values.toList()},
  ];
}

Future<Json> changeRegisterServiceTiming(
  RegisterDatabase database,
  String profileId,
  String commandId,
  RegisterOperating operating,
  Json input,
  DateTime time,
) async {
  if (!registerSupportsTherapists(operating.context)) {
    throw const PosApiError(
      403,
      'FORBIDDEN',
      'Therapists are unavailable for this profile.',
    );
  }
  final billId = input['bill_id'] as String;
  final lineKey = input['line_key'] as String;
  final employeeId = input['employee_id'] as String;
  final start = input['start'] as bool;
  const changed = PosApiError(
    409,
    'SERVICE_ASSIGNMENT_CHANGED',
    'This service assignment changed.',
  );
  final bill = await database.heldBill(profileId, billId);
  if (bill == null) throw changed;
  final payload = jsonObjectFromString(bill.payload);
  if (_billBranch(payload) case final String branch
      when branch != _branch(operating.context)) {
    throw changed;
  }
  final lines = jsonRows(payload['lines']);
  final row = lines
      .where((line) => line['line_key'] == lineKey && line['status'] != 'void')
      .firstOrNull;
  if (row == null) throw changed;
  final line = CartLine.fromHeldSnapshot(row);
  if (!line.submitted) throw changed;
  if (line.commissions?.any((row) => row.employeeId == employeeId) != true) {
    throw changed;
  }
  final timings = jsonRows(row['service_timings']).toList();
  final index = timings.indexWhere(
    (timing) => timing['employee_id'] == employeeId,
  );
  final previous = index < 0 ? null : timings[index];
  if (start && previous != null) return previous;
  if (!start && previous?['service_completed_at'] != null) return previous!;
  if (!start && previous == null) {
    throw const PosApiError(
      409,
      'SERVICE_NOT_STARTED',
      'Start this service before finishing it.',
    );
  }
  final minutes = registerServiceDuration(line, employeeId);
  if (start && (minutes == null || minutes <= 0)) {
    throw const PosApiError(
      409,
      'SERVICE_DURATION_REQUIRED',
      'Set the service duration first.',
    );
  }
  final started = previous == null
      ? null
      : DateTime.parse(previous['service_started_at'] as String);
  final occurred = started != null && started.isAfter(time) ? started : time;
  final timing = start
      ? {
          'employee_id': employeeId,
          'service_started_at': occurred.toUtc().toIso8601String(),
          'planned_duration_min': minutes,
        }
      : {
          ...previous!,
          'service_completed_at': occurred.toUtc().toIso8601String(),
        };
  if (index < 0) {
    timings.add(timing);
  } else {
    timings[index] = timing;
  }
  await (database.update(database.heldBills)..where(
        (row) => row.id.equals(bill.id) & row.profileId.equals(profileId),
      ))
      .write(
        HeldBillsCompanion(
          payload: Value(
            jsonEncode({
              ...payload,
              'lines': [
                for (final item in lines)
                  identical(item, row)
                      ? {...item, 'service_timings': timings}
                      : item,
              ],
            }),
          ),
        ),
      );
  await operating.serviceTiming(commandId, bill.id, {
    'line_key': lineKey,
    'employee_id': employeeId,
    'start': start,
  });
  return timing;
}

Future<Set<String>> _therapistProfileIds(
  RegisterDatabase database,
  String profileId,
  Json context,
) async {
  final profiles = {profileId};
  final business = context['business']?['id'];
  final branch = _branch(context);
  if (business == null || branch == null) return profiles;
  for (final cached in await database.select(database.profileSnapshots).get()) {
    final profileContext = jsonObject(
      jsonObjectFromString(cached.payload)['context'],
    );
    if (profileContext['business']?['id'] == business &&
        _branch(profileContext) == branch) {
      profiles.add(cached.profileId);
    }
  }
  return profiles;
}

Future<void> cacheCloudTherapistTimings(
  RegisterDatabase database,
  String profileId,
  StoreOperatingState observedStore,
  Json board,
) => database.transaction(() async {
  final store = await database.storeOperatingState();
  // The server snapshot cannot replace an operation still in the local queue.
  if (store == null ||
      store.phase != 'active' ||
      store.epoch != observedStore.epoch ||
      store.sequence != observedStore.sequence ||
      await database.nextStoreEvent() != null) {
    return;
  }
  final snapshot = await database.readSnapshot(profileId);
  if (snapshot == null) return;
  final context = jsonObject(snapshot['context']);
  final branch = _branch(context);
  if (branch == null ||
      board['branch_id'] != branch ||
      !registerSupportsTherapists(context)) {
    return;
  }

  final byLine = <(String, String), Map<String, Json>>{};
  for (final therapist in jsonRows(board['therapists'])) {
    final employee = therapist['id'];
    if (employee is! String) continue;
    for (final assignment in jsonRows(therapist['assignments'])) {
      final sale = assignment['sale_id'];
      final key = assignment['line_key'];
      final started = assignment['service_started_at'];
      final duration = assignment['planned_duration_min'];
      if (sale is! String ||
          key is! String ||
          started is! String ||
          DateTime.tryParse(started) == null ||
          duration is! int ||
          duration <= 0) {
        continue;
      }
      byLine.putIfAbsent((sale, key), () => {})[employee] = {
        'employee_id': employee,
        'service_started_at': started,
        'planned_duration_min': duration,
        'service_completed_at': ?assignment['service_completed_at'],
      };
    }
  }
  if (byLine.isEmpty) return;
  final profiles = await _therapistProfileIds(database, profileId, context);
  final bills =
      await (database.select(database.heldBills)..where(
            (row) =>
                row.id.isIn(byLine.keys.map((key) => key.$1).toSet()) &
                row.profileId.isIn(profiles),
          ))
          .get();
  for (final bill in bills) {
    final payload = jsonObjectFromString(bill.payload);
    if (_billBranch(payload) case final String id when id != branch) continue;
    final lines = jsonRows(payload['lines']);
    var changed = false;
    for (final line in lines) {
      final lineKey = line['line_key'];
      if (line['status'] != 'submitted' || lineKey is! String) continue;
      final known = byLine[(bill.id, lineKey)];
      if (known == null) continue;
      final assigned = jsonRows(line['commissions'])
          .map((row) => row['employee_id'])
          .toSet();
      final timings = {
        for (final row in jsonRows(line['service_timings']))
          row['employee_id']: row,
      };
      for (final entry in known.entries) {
        final saved = timings[entry.key];
        final server = entry.value;
        if (!assigned.contains(entry.key) ||
            (saved?['service_started_at'] == server['service_started_at'] &&
                saved?['planned_duration_min'] ==
                    server['planned_duration_min'] &&
                saved?['service_completed_at'] ==
                    server['service_completed_at'])) {
          continue;
        }
        timings[entry.key] = server;
        line['service_timings'] = timings.values.toList();
        changed = true;
      }
    }
    if (changed) {
      await (database.update(
        database.heldBills,
      )..where((row) => row.id.equals(bill.id))).write(
        HeldBillsCompanion(
          payload: Value(jsonEncode({...payload, 'lines': lines})),
        ),
      );
    }
  }
});

Future<Json> readRegisterTherapistBoard(
  RegisterDatabase database,
  String profileId,
  DateTime now, {
  bool branchWide = true,
}) => database.transaction(() async {
  final snapshot = await database.readSnapshot(profileId);
  if (snapshot == null) throw const FormatException('SYNC_REQUIRED');
  final context = jsonObject(snapshot['context']);
  final branch = _branch(context);
  final currency = context['business']?['currency'] as String?;
  if (!registerSupportsTherapists(context) || branch == null) {
    throw const PosApiError(
      403,
      'FORBIDDEN',
      'Therapists are unavailable for this profile.',
    );
  }
  final profileIds = branchWide
      ? await _therapistProfileIds(database, profileId, context)
      : {profileId};
  final held = await (database.select(
    database.heldBills,
  )..where((row) => row.profileId.isIn(profileIds))).get();
  final operating = registerOperatingContext(context, now);
  final date = operating['business_date'] as String;
  final workingDayId = operating['working_day_id'];
  final sales = await database
      .customSelect(
        '''SELECT s.currency,s.request FROM local_sales s
      WHERE s.profile_id IN (SELECT value FROM json_each(?1)) AND s.reverses_sale_id IS NULL
        AND NOT EXISTS(SELECT 1 FROM local_sales r WHERE r.reverses_sale_id=s.id)
        AND (CASE WHEN ?2 IS NULL THEN json_extract(s.request,'\$.receipt.business_date')=?3
          ELSE json_extract(s.request,'\$.receipt.working_day_id')=?2 END)
        AND COALESCE(json_extract(s.request,'\$.receipt.branch_id'),?4)=?4''',
        variables: [
          Variable.withString(jsonEncode(profileIds.toList())),
          Variable(workingDayId as String?),
          Variable.withString(date),
          Variable.withString(branch),
        ],
      )
      .get();
  final roster = <String, Json>{};
  Json therapist(String id, String name, [Json? employee]) =>
      roster.putIfAbsent(
        id,
        () => {
          'id': id,
          'name': name,
          'code': ?employee?['code'],
          'gender': ?employee?['gender'],
          'has_photo': employee?['has_photo'] == true,
          'completed_today': 0,
          'served_minutes_today': 0,
          'earned_today': <String, int>{?currency: 0},
          'assignments': <Json>[],
        },
      );
  final directory = cachedEmployeeAssignment(context, now, workDate: date);
  for (final employee in jsonRows(directory?['employees'])) {
    therapist(employee['id'] as String, employee['name'] as String, employee);
  }
  for (final bill in held) {
    final payload = jsonObjectFromString(bill.payload);
    if (_billBranch(payload) case final String id when id != branch) {
      continue;
    }
    for (final line in CartLine.billLines(payload)) {
      if (line.voided) continue;
      final timings = {
        for (final row in jsonRows(line.order['service_timings']))
          row['employee_id']: row,
      };
      final lineKey = line.order['line_key'] as String;
      final seen = <String>{};
      for (final commission
          in line.commissions ?? const <EmployeeCommission>[]) {
        final id = commission.employeeId;
        if (!seen.add(id)) continue;
        final row = therapist(id, commission.employeeName);
        (row['assignments'] as List<Json>).add({
          'sale_id': bill.id,
          'line_key': lineKey,
          'product_name': line.saleProductName,
          'document_number': ?payload['document_number'],
          'room': ?(payload['table_label'] ?? payload['table_code']),
          'duration_min': registerServiceDuration(line, id),
          'can_manage_timing':
              line.submitted &&
              bill.profileId == profileId &&
              branchWide &&
              context['read_only'] != true,
          ...?timings[id],
        });
      }
    }
  }
  for (final sale in sales) {
    final currency = sale.read<String>('currency');
    final request = jsonObjectFromString(sale.read<String>('request'));
    for (final line in jsonRows(request['quote'])) {
      final commissions = EmployeeCommission.read(line['commissions']);
      final seen = <String>{};
      for (final commission in commissions) {
        final employee = roster[commission.employeeId];
        if (employee == null) continue;
        if (seen.add(commission.employeeId)) {
          employee['completed_today'] =
              (employee['completed_today'] as int) + 1;
          final standard = commissions
              .where(
                (row) =>
                    row.employeeId == commission.employeeId &&
                    row.type == CommissionRateType.standard,
              )
              .map((row) => row.durationMinutes)
              .whereType<int>()
              .firstOrNull;
          employee['served_minutes_today'] =
              (employee['served_minutes_today'] as int) +
              (line['service_duration_min'] as int? ??
                  standard ??
                  commission.durationMinutes ??
                  0);
        }
        final earnings = employee['earned_today'] as Map<String, int>;
        earnings[currency] = (earnings[currency] ?? 0) + commission.rate;
      }
    }
  }
  return {
    'branch_id': branch,
    'work_date': date,
    'working_day_id': workingDayId,
    'therapists': roster.values.toList(),
  };
});
