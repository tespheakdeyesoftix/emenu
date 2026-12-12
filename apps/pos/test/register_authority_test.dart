import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:emenu_pos/auths/login_service.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_access.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_network.dart';
import 'package:emenu_pos/core/register_shift_reports.dart';
import 'package:emenu_pos/core/register_therapists.dart';
import 'package:emenu_pos/features/sales/sale/employee_commission.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart'
    show HeldBillMethods;
import 'package:emenu_pos/features/sales/sale/sale_sync.dart';
import 'package:emenu_pos/features/sales/sale/sale_screen_settings.dart';
import 'package:emenu_pos/core/store_host.dart';
import 'package:emenu_pos/core/store_transport.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/therapist/therapist_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as timezones;
import 'package:uuid/uuid.dart';

const profileId = 'dine_in';
const config = <String, dynamic>{
  'table_mode': 'required',
  'working_day_enabled': true,
  'cashier_shift_enabled': true,
  'tax_mode': 'exclusive',
  'tax_rate_bps': 1000,
  'default_customer_id': 'walk_in',
};
const coffee = <String, dynamic>{
  'id': 'coffee',
  'name': 'Coffee',
  'price_minor': 100,
};
final overnight = DateTime.utc(2026, 11, 11, 18, 30);

Json snapshot(String shift) => {
  'context': {
    'capabilities': {'reversal_context_guard': true, 'cart_line_edits': true},
    'business': {
      'id': 'store',
      'name': 'Store',
      'timezone': 'Asia/Phnom_Penh',
      'currency': 'USD',
      'secondary_exchange_rate': '4000',
    },
    'profile': {'id': profileId, 'config': config},
    'working_day': {'id': 'day', 'business_date': '2026-11-11'},
    'cashier_shift': {'id': shift},
    'payment_types': [
      {
        'id': 'cash',
        'kind': 'cash',
        'currencies': ['USD', 'KHR'],
      },
    ],
  },
  'catalog': {
    'products': [coffee],
  },
  'customers': [
    {'id': 'walk_in', 'name': 'Walk-in'},
  ],
  'tables': [
    {'id': 'table', 'label': 'A1', 'status': 'available'},
  ],
};

Json order({
  String? billId,
  int? revision,
  int quantity = 1,
  String shift = 'morning',
  Json product = coffee,
}) {
  final line = CartLine(product, quantity: quantity);
  return {
    'bill_id': billId,
    'bill_revision': revision,
    'table_id': 'table',
    'total_minor': line.totals(config).total,
    'quote': [line.quote(config)],
    'currency': 'USD',
    'exchange_rate': '4000',
    'expected_context': registerOperatingContext(
      jsonObject(snapshot(shift)['context']),
      overnight,
    ),
  };
}

Future<void> prepare(RegisterDatabase database) async {
  await database
      .into(database.registerInstallations)
      .insert(
        RegisterInstallationsCompanion.insert(
          apiOrigin: 'https://pos.example.test',
          businessSlug: 'store',
          businessId: 'store',
          branchId: 'branch',
          profileId: profileId,
        ),
      );
  for (final id in ['owner', 'cashier']) {
    await database
        .into(database.registerOperators)
        .insert(
          RegisterOperatorsCompanion.insert(
            id: id,
            email: '$id@example.test',
            displayName: id,
            role: id == 'owner' ? 'owner' : 'staff',
          ),
        );
  }
  await database.saveSnapshot(profileId, snapshot('morning'));
}

Matcher errorCode(String code) =>
    isA<PosApiError>().having((error) => error.code, 'code', code);

/// Uses the local register authority in tests that exercise legacy local data.
class LocalAuthorityRegister extends RegisterController {
  LocalAuthorityRegister(super.database, {super.now});

  @override
  bool get directOnlineSales => false;
}

void main() {
  timezones.initializeTimeZones();

  test('store restores missing and restarted timers from saved cloud service times', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepare(database);
    final cached = snapshot('morning');
    final context = jsonObject(cached['context']);
    await database.saveSnapshot(profileId, {
      ...cached,
      'context': {
        ...context,
        'business': {
          ...jsonObject(context['business']),
          'business_type': 'Spa & Massage', 'business_type_group': 'health_beauty',
        },
        'branch': {'id': 'branch'},
      },
    });
    await database.startStoreAuthority('spa_timing_cache', 'Asia/Phnom_Penh');
    final observed = (await database.storeOperatingState())!;
    final originalStart = overnight.subtract(const Duration(minutes: 35));
    final localRestart = overnight.subtract(const Duration(minutes: 5));
    Json line(String key, {bool withTiming = false}) => {
      'product': coffee, 'quantity': 1, 'line_key': key, 'status': 'submitted',
      'commissions': [
        const EmployeeCommission(
          employeeId: 'therapist', employeeName: 'Therapist',
          type: CommissionRateType.standard, rate: 100, durationMinutes: 60,
        ).snapshot,
      ],
      if (withTiming) 'service_timings': [
        {'employee_id': 'therapist', 'service_started_at': localRestart.toIso8601String(), 'planned_duration_min': 60},
      ],
    };
    await database.holdBill(id: 'spa_open', profileId: profileId, payload: {
      'status': 'submitted', 'branch_id': 'branch',
      'lines': [line('legacy'), line('restarted', withTiming: true), line('local', withTiming: true)],
    });
    Json cloudTiming(String key, {bool finished = false}) => {
      'sale_id': 'spa_open', 'line_key': key,
      'service_started_at': originalStart.toIso8601String(), 'planned_duration_min': 60,
      if (finished) 'service_completed_at': overnight.toIso8601String(),
    };
    final cloud = {
      'branch_id': 'branch',
      'therapists': [
        {'id': 'therapist', 'assignments': [cloudTiming('legacy'), cloudTiming('restarted', finished: true)]},
      ],
    };
    Future<Map<String, TherapistAssignment>> readAssignments() async {
      final data = await readRegisterTherapistBoard(database, profileId, overnight);
      final assignments = TherapistBoard.fromJson(data).therapists.single.assignments;
      return {for (final assignment in assignments) assignment.lineKey!: assignment};
    }
    expect((await readAssignments())['legacy']!.timing, isNull);
    await cacheCloudTherapistTimings(database, profileId, observed, cloud);
    final cachedAssignments = await readAssignments();
    expect(cachedAssignments['legacy']!.timing!.remainingSeconds(overnight), 25 * 60);
    expect(cachedAssignments['restarted']!.inService, isFalse);
    expect(cachedAssignments['restarted']!.timing!.startedAt, originalStart);
    expect(cachedAssignments['local']!.timing!.startedAt, localRestart);
    expect((await database.heldBill(profileId, 'spa_open'))!.revision, 1);

    final authority = RegisterAuthority(database, now: () => overnight);
    await authority.execute(
      commandId: 'finish_restored', operatorId: 'owner', action: RegisterAction.serviceTiming,
      body: {'bill_id': 'spa_open', 'line_key': 'legacy', 'employee_id': 'therapist', 'start': false},
    );
    await cacheCloudTherapistTimings(database, profileId, observed, cloud);
    expect((await readAssignments())['legacy']!.timing!.completedAt, overnight);
  });

  test('offline submit persists a therapist countdown and queues a finish', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepare(database);
    final cached = snapshot('morning');
    final context = jsonObject(cached['context']);
    final service = {
      ...coffee, 'id': 'massage', 'name': 'Massage',
      'service_duration_min': 90, 'require_select_employee': true,
    };
    await database.saveSnapshot(profileId, {
      ...cached,
      'catalog': {'products': [service]},
      'context': {
        ...context,
        'capabilities': {...jsonObject(context['capabilities']), 'split_bill': true},
        'business': {
          ...jsonObject(context['business']),
          'business_type': 'Spa & Massage', 'business_type_group': 'health_beauty',
        },
        'profile': {'id': profileId, 'branch_id': 'branch', 'config': config},
        'branch': {'id': 'branch', 'name': 'Main'},
        'employee_assignment': {
          'branch_id': 'branch', 'work_date': '2026-11-11', 'employees': [],
          'offline_employees': [
            {'id': 'chantha', 'name': 'Chantha', 'allow_pos_assignment': 1, 'attendance_status': 'present'},
            {'id': 'chenda', 'name': 'Chenda', 'allow_pos_assignment': 1, 'attendance_status': 'present'},
          ],
        },
      },
    });
    await database.startStoreAuthority('therapist_epoch', 'Asia/Phnom_Penh');
    var now = overnight;
    final authority = RegisterAuthority(database, now: () => now);
    Future<Json> send(String id, RegisterAction action, Json body) => authority.execute(
      commandId: id, operatorId: 'owner', action: action, body: body,
    );
    await send('spa_day', RegisterAction.openDay, {});
    await send('spa_shift', RegisterAction.openShift, {'day_id': 'spa_day'});
    final current = (await database.readSnapshot(profileId))!;
    final quote = CartLine(service).withCommissions(const [
      EmployeeCommission(employeeId: 'chantha', employeeName: 'Chantha', type: CommissionRateType.standard, rate: 300, durationMinutes: 30),
      EmployeeCommission(employeeId: 'chantha', employeeName: 'Chantha', type: CommissionRateType.overtime, rate: 100, durationMinutes: 30),
    ]).quote(config);
    final request = {
      ...order(product: service),
      'quote': [quote],
      'expected_context': registerOperatingContext(jsonObject(current['context']), now),
    };
    Future<TherapistBoard> board() async => TherapistBoard.fromJson(
      await readRegisterTherapistBoard(database, profileId, now),
    );
    var internetAvailable = true;
    final host = StoreHost(
      authority,
      StoreCertificate.generate(),
      verifyPosSession: (_) async {
        if (!internetAvailable) throw const PosApiError(0, 'OFFLINE', 'WAN down');
        return {
          'business': {'id': 'store'},
          'profile': {'id': profileId, 'branch_id': 'branch'},
          'operator': {'id': 'owner', 'name': 'Owner', 'role': 'owner'},
        };
      },
    );
    await host.start(address: InternetAddress.loopbackIPv4, port: 0);
    addTearDown(host.close);
    final invite = host.invitation('127.0.0.1');
    final till = StoreClient(invite.endpoint);
    addTearDown(till.close);
    final paired = await till.pair(
      invitation: invite, attemptId: const Uuid().v4(), label: 'Therapist board', posToken: 'owner',
    );
    final staff = paired['staff_credential'] as String;
    internetAvailable = false;
    Future<Json> sendOffline(String id, RegisterAction action, Json body) => till.command(
      staffCredential: staff, id: id, action: action, body: body,
    );
    await sendOffline('spa_bill', RegisterAction.hold, request);
    expect((await board()).therapists.first.inService, isFalse);
    await sendOffline('spa_submit', RegisterAction.hold, {
      ...request, 'bill_id': 'spa_bill', 'bill_revision': 1,
      'submit_order': true, 'table_status': 'occupied',
    });
    now = now.add(const Duration(minutes: 15));
    final shared = TherapistBoard.fromJson(await till.therapists(staff));
    expect(shared.therapists.last.assigned, isFalse);
    expect(shared.therapists.first.inService, isTrue);
    final assignment = shared.therapists.first.assignments.single;
    expect(assignment.timing!.startedAt, overnight);
    expect(assignment.timing!.remainingSeconds(now), 75 * 60);
    expect(assignment.canFinish, isTrue);

    await sendOffline('spa_split', RegisterAction.hold, {
      'bill_id': 'spa_bill', 'bill_revision': 2,
      'expected_context': request['expected_context'], 'split_parts': [[500], [500]],
    });
    final splitAssignments = (await board()).therapists.first.assignments;
    expect(splitAssignments.length, 2);
    expect(splitAssignments.where((row) => row.inService).single.saleId, 'spa_bill');
    await sendOffline('spa_finish', RegisterAction.serviceTiming, {
      'bill_id': 'spa_bill', 'line_key': assignment.lineKey,
      'employee_id': 'chantha', 'start': false,
    });
    await sendOffline('spa_restore', RegisterAction.hold, {
      'bill_id': 'spa_bill', 'bill_revision': 3,
      'expected_context': request['expected_context'], 'restore_split': true,
    });
    final finished = (await board()).therapists.first;
    expect(finished.inService, isFalse);
    expect(finished.assignments.single.timing!.completedAt, now);
    final events = await database.select(database.storeOperatingEvents).get();
    expect(events.map((event) => event.kind), containsAllInOrder(['submit_sale', 'service_timing']));
    final queued = jsonObjectFromString(events.singleWhere((event) => event.kind == 'service_timing').envelope);
    expect(DateTime.parse(queued['occurred_at'] as String), now);
    expect(queued['payload']['line_key'], assignment.lineKey);
  });

  test('table plan booking hints stay in memory and old snapshots are scrubbed', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final cloud = {
      ...snapshot('morning'),
      'tables': [
        {
          'id': 'reserved',
          'status': 'booked',
          'booking_arrival_at': '2026-11-11T18:30:00Z',
          'booking_pax': 4,
        },
        {
          'id': 'with-bill',
          'status': 'occupied',
          'open_sale_id': 'open-bill',
          'booking': {'id': 'BK-1234567890ABCDEF', 'guestName': 'Booking guest'},
          'booking_arrival_at': null,
          'booking_pax': null,
        },
      ],
    };

    await database.saveSnapshot(profileId, cloud);
    final live = jsonRows((await database.readSnapshot(profileId))!['tables']);
    expect(live.first['booking_pax'], 4);
    expect(live.first['status'], 'booked');
    expect(live.last['booking']['id'], 'BK-1234567890ABCDEF');
    final cached = (await database.profileSnapshot(profileId))!.payload;
    expect(cached, isNot(contains('booking_')));
    expect(cached, isNot(contains('Booking guest')));
    final stored = jsonRows(jsonObjectFromString(cached)['tables']);
    expect(stored.map((table) => table['status']), ['available', 'occupied']);

    const legacyProfile = 'legacy_profile';
    await database.into(database.profileSnapshots).insert(
      ProfileSnapshotsCompanion.insert(
        profileId: legacyProfile,
        payload: jsonEncode(cloud),
        refreshedAt: overnight,
      ),
    );
    final legacy = await database.readSnapshot(legacyProfile);
    expect(jsonRows(legacy!['tables']), stored);
    expect((await database.profileSnapshot(legacyProfile))!.payload, cached);
    await database.saveSnapshot(profileId, {...cloud, 'tables': stored});
    expect(jsonRows((await database.readSnapshot(profileId))!['tables']), stored);
  });

  test('splits a submitted table bill into 45, splits it again and restores it atomically', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepare(database);
    final data = snapshot('morning');
    (data['context']['capabilities'] as Map)['split_bill'] = true;
    (data['context']['capabilities'] as Map)['repeat_bill_split'] = true;
    await database.saveSnapshot(profileId, data);
    final authority = RegisterAuthority(database, now: () => overnight);
    final original = order(quantity: 45);
    Future<Json> send(String commandId, Json body) => authority.execute(
      commandId: commandId, operatorId: 'owner', action: RegisterAction.hold, body: body,
    );
    final plan = List.generate(45, (_) => [1000]);
    await send('create_original_split_bill', original);
    final proposal = {
      'bill_id': 'create_original_split_bill',
      'bill_revision': 1,
      'expected_context': original['expected_context'],
      'split_parts': plan,
    };
    await expectLater(send('invalid_unsubmitted_split', proposal),
      throwsA(isA<FormatException>().having((e) => e.message, 'message', 'SPLIT_SUBMIT_REQUIRED')));
    await send('submit_original_split_bill', {
      ...original, 'bill_id': 'create_original_split_bill', 'bill_revision': 1,
      'table_status': 'occupied', 'submit_order': true,
    });
    proposal['bill_revision'] = 2;
    final receipt = await send('save_split_bill_parts', proposal);
    expect(await send('save_split_bill_parts', proposal), receipt);
    final bills = await database.watchHeldBills(profileId: profileId).first;
    expect(bills, hasLength(45));
    expect(bills.fold<int>(0, (sum, bill) => sum +
      (jsonObjectFromString(bill.payload)['total_minor'] as int)), original['total_minor']);
    final sibling = bills.firstWhere((bill) => bill.id != 'create_original_split_bill');
    expect(sibling.tableId, 'table');
    final originalBill = bills.firstWhere((bill) => bill.id == 'create_original_split_bill');
    for (final source in [originalBill, sibling]) {
      final operation = {
        'bill_id': source.id, 'bill_revision': source.revision,
        'split_parts': [[500], [500]],
        'expected_context': original['expected_context'],
      };
      final result = await send('split_again_${source.id}', operation);
      expect(result['bill_id'], source.id);
      expect(await send('split_again_${source.id}', operation), result);
    }
    final repeated = await database.watchHeldBills(profileId: profileId).first;
    expect(repeated, hasLength(47));
    final payloads = repeated.map((bill) => jsonObjectFromString(bill.payload));
    expect(payloads.map((payload) => payload['split_index']).toSet(), hasLength(47));
    expect(payloads.every((payload) => payload['split_root_id'] == originalBill.id), isTrue);
    expect(payloads.fold<int>(0, (sum, payload) => sum + (payload['total_minor'] as int)),
      original['total_minor']);
    await send('restore_split_bill_parts', {
      'bill_id': sibling.id, 'bill_revision': sibling.revision + 1,
      'restore_split': true, 'expected_context': original['expected_context'],
    });
    final restored = (await database.watchHeldBills(profileId: profileId).first).single;
    expect(restored.id, 'create_original_split_bill');
    expect(CartLine.billLines(jsonObjectFromString(restored.payload)).single.quantity, 45);
    expect(await database.select(database.discardedBills).get(), hasLength(46));

    await send('split_after_restoring', {
      'bill_id': restored.id,
      'bill_revision': restored.revision,
      'split_parts': [[25000], [20000]],
      'expected_context': original['expected_context'],
    });
    final next = await database.watchHeldBills(profileId: profileId).first;
    final nextRoot = next.singleWhere((bill) => bill.id == restored.id);
    final nextChild = next.singleWhere((bill) => bill.id != restored.id);
    await database.discardHeldBill(nextRoot.id, profileId, nextRoot.revision);
    await send('split_without_held_root', {
      'bill_id': nextChild.id,
      'bill_revision': nextChild.revision,
      'split_parts': [[15000], [5000]],
      'expected_context': original['expected_context'],
    });
    final openParts = (await database.watchHeldBills(profileId: profileId).first)
        .map((bill) => jsonObjectFromString(bill.payload));
    expect(openParts.map((part) => part['split_index']), unorderedEquals([1, 2]));
    expect(openParts.map((part) => part['split_root_id']), everyElement(restored.id));
  });

  test('moves and merges submitted items across table bills atomically', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepare(database);
    final data = snapshot('morning');
    (data['context']['capabilities'] as Map<String, bool>).addAll({
      'split_bill': true, 'table_bill_split': true, 'additional_table_bills': true,
    });
    await database.saveSnapshot(profileId, data);
    final authority = RegisterAuthority(database, now: () => overnight);
    Future<Json> send(String commandId, Json body) => authority.execute(
      commandId: commandId, operatorId: 'owner', action: RegisterAction.hold, body: body,
    );
    final source = order(quantity: 4);
    final other = order(quantity: 2);
    await send('table_source_bill', {...source, 'submit_order': true, 'table_status': 'occupied'});
    await send('table_other_bill', {
      ...other, 'submit_order': true, 'table_status': 'occupied', 'additional_table_bill': true,
    });
    final queued = {
      'bill_id': 'table_source_bill', 'bill_revision': 1,
      'expected_context': source['expected_context'],
      'table_split': {
        'bills': [
          {'id': 'table_source_bill', 'revision': 1},
          {'id': 'table_other_bill', 'revision': 1},
        ],
        'parts': [[3000, 2000], [0, 0], [1000, 0]],
      },
    };
    final accepted = await send('rearrange_table_parts', queued);
    expect(await send('rearrange_table_parts', queued), accepted);
    final active = await database.watchHeldBills(profileId: profileId).first;
    expect(active, hasLength(2));
    final kept = active.singleWhere((bill) => bill.id == 'table_source_bill');
    final keptData = jsonObjectFromString(kept.payload);
    expect(CartLine.billLines(keptData).map((line) => line.quantity), [3, 2]);
    expect(active.fold<int>(0, (sum, bill) =>
      sum + (jsonObjectFromString(bill.payload)['total_minor'] as int)),
      (source['total_minor'] as int) + (other['total_minor'] as int));
    expect((await database.select(database.discardedBills).get()).single.billId, 'table_other_bill');
    final added = active.singleWhere((bill) => bill.id != kept.id);
    await expectLater(send('merge_current_bill_into_added_bill', {
      'bill_id': kept.id,
      'bill_revision': kept.revision,
      'expected_context': source['expected_context'],
      'table_split': {
        'bills': [
          {'id': kept.id, 'revision': kept.revision},
          {'id': added.id, 'revision': added.revision},
        ],
        'parts': [[0, 0, 0], [3000, 2000, 1000]],
      },
    }), throwsA(isA<FormatException>().having(
      (error) => error.message, 'message', 'SPLIT_ORIGINAL_EMPTY',
    )));
    final unchanged = await database.watchHeldBills(profileId: profileId).first;
    expect(unchanged, hasLength(2));
    expect(unchanged.singleWhere((bill) => bill.id == kept.id).payload, kept.payload);
    expect(unchanged.singleWhere((bill) => bill.id == added.id).payload, added.payload);
    expect((await database.select(database.discardedBills).get()), hasLength(1));
  });

  test(
    'an approved recovery survives restart and retries a lost acknowledgment',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'emenu-recovery-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File(
        '${directory.path}${Platform.pathSeparator}register.sqlite',
      );
      final first = RegisterDatabase(NativeDatabase(file));
      var dropReply = true;
      final recoveryRequests = <Json>[];
      final imported = <String>[];
      final api = PosApi(
        'https://pos.example.test',
        client: MockClient((request) async {
          final input = jsonObject(jsonDecode(request.body));
          final recovery = request.url.path.endsWith('/recover');
          final operation = recovery ? jsonObject(input['operation']) : input;
          final id = operation['resource_id'] as String;
          if (recovery) {
            expect(request.headers['authorization'], 'Bearer owner');
            expect(request.headers['idempotency-key'], 'saved_sale');
            expect(input['profile_id'], profileId);
            expect(input['operator_id'], 'cashier');
            expect(input['reason'], 'Cashier left');
            recoveryRequests.add(input);
            if (dropReply) {
              dropReply = false;
              throw http.ClientException('Lost reply');
            }
          }
          imported.add(id);
          return http.Response(
            jsonEncode({'id': id, 'settled_by': 'cashier'}),
            201,
          );
        }),
      );
      addTearDown(api.close);
      SaleSync sync(RegisterDatabase db) =>
          SaleSync(db, api, (id, profile, work) {
            if (id == 'cashier') {
              throw const PosApiError(
                401,
                'SIGN_IN_REQUIRED',
                'Cashier access was removed',
              );
            }
            return work(id);
          });
      try {
        await prepare(first);
        await first.startStoreAuthority('store_epoch', 'Asia/Phnom_Penh');
        final authority = RegisterAuthority(
          first,
          now: () => DateTime.utc(2026, 11, 11, 16, 50),
        );
        Future<Json> act(
          String id,
          RegisterAction action,
          Json body, {
          String actor = 'owner',
        }) => authority.execute(
          commandId: id,
          operatorId: actor,
          action: action,
          body: body,
        );
        await act('day', RegisterAction.openDay, {});
        await act('morning', RegisterAction.openShift, {'day_id': 'day'});
        await act('saved_sale', RegisterAction.checkout, {
          ...order(),
          'payments': [
            {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 110},
          ],
        }, actor: 'cashier');
        await act('after_sale', RegisterAction.cashMovement, {
          'shift_id': 'morning',
          'payment_type_id': 'cash',
          'currency': 'USD',
          'kind': 'cash_in',
          'amount_minor': 50,
          'reason': 'Change float',
        });
        await sync(first).wake();
        final head = (await first.nextStoreEvent())!;
        expect(head.commandId, 'saved_sale');
        expect(head.operatorName, 'cashier');
        expect(head.canApproveRecovery, isTrue);
        expect(imported, ['day', 'morning']);
        await expectLater(
          first.approveStoreRecovery('saved_sale', 'cashier', 'Denied'),
          throwsFormatException,
        );
        await expectLater(
          first.approveStoreRecovery('after_sale', 'owner', 'Wrong entry'),
          throwsFormatException,
        );
        await first.approveStoreRecovery(
          'saved_sale',
          'owner',
          '  Cashier left  ',
        );
        expect((await first.nextStoreEvent())?.envelope, head.envelope);
      } finally {
        await first.close();
      }

      final reopened = RegisterDatabase(NativeDatabase(file));
      addTearDown(reopened.close);
      expect((await reopened.nextStoreEvent())?.recoveryOwnerId, 'owner');
      final worker = sync(reopened);
      await worker.wake();
      expect((await reopened.nextStoreEvent())?.commandId, 'saved_sale');
      expect((await reopened.sale('saved_sale')).settlement, isNull);
      await reopened.retryStoreEvent();
      await worker.wake();
      expect(recoveryRequests.length, 2);
      expect(recoveryRequests.first, recoveryRequests.last);
      expect(imported, ['day', 'morning', 'saved_sale', 'after_sale']);
      expect(await reopened.nextStoreEvent(), isNull);
      final sale = (await reopened.watchSales().first).single.$1;
      expect(sale.operatorId, 'cashier');
      expect(jsonObject(jsonDecode(sale.settlement!))['settled_by'], 'cashier');
    },
  );

  test(
    'an active version 9 store upgrades and keeps its day, drawer, and journal',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'emenu-branch-upgrade-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File(
        '${directory.path}${Platform.pathSeparator}register.sqlite',
      );
      final old = RegisterDatabase(NativeDatabase(file));
      try {
        await prepare(old);
        await old.startStoreAuthority('store_epoch', 'Asia/Phnom_Penh');
        final register = RegisterAuthority(old, now: () => overnight);
        await register.execute(
          commandId: 'old_day',
          operatorId: 'owner',
          action: RegisterAction.openDay,
          body: {},
        );
        await register.execute(
          commandId: 'old_shift',
          operatorId: 'owner',
          action: RegisterAction.openShift,
          body: {'day_id': 'old_day'},
        );
        final activity = jsonObject(
          jsonDecode((await old.storeOperatingState())!.activity),
        );
        final primary = jsonObject(jsonObject(activity['profiles'])[profileId]);
        await old.customStatement(
          'UPDATE store_operating_states SET activity=? WHERE id=1',
          [
            jsonEncode({'working_day': activity['working_day'], ...primary}),
          ],
        );
        await old.customStatement(
          r"UPDATE store_operating_events SET envelope=json_remove(envelope,'$.profile_id')",
        );
        for (final table in [
          'register_commands',
          'store_operating_events',
          'store_devices',
        ]) {
          await old.customStatement(
            'ALTER TABLE $table DROP COLUMN profile_id',
          );
        }
        for (final column in [
          'operator_name',
          'recovery_owner_id',
          'recovery_reason',
        ]) {
          await old.customStatement(
            'ALTER TABLE store_operating_events DROP COLUMN $column',
          );
        }
        await old.customStatement('DROP TABLE parked_table_drafts');
        await old.customStatement('DROP TABLE register_ui_preferences');
        await old.customStatement('DROP TABLE IF EXISTS discarded_bills');
        await old.customStatement('PRAGMA user_version = 9');
      } finally {
        await old.close();
      }

      final database = RegisterDatabase(NativeDatabase(file));
      addTearDown(database.close);
      final pending = (await database.nextStoreEvent())!;
      expect(pending.profileId, isNull);
      expect(
        jsonObject(jsonDecode(pending.envelope)).containsKey('profile_id'),
        isFalse,
      );
      final existing = jsonObject(
        (await database.readSnapshot(profileId))!['context'],
      );
      expect(jsonObject(existing['working_day'])['id'], 'old_day');
      final shift = jsonObject(existing['cashier_shift']);
      expect(shift['id'], 'old_shift');

      const second = 'takeaway';
      final catalog = snapshot('unused');
      catalog['context'] = {
        ...jsonObject(catalog['context']),
        'profile': {
          'id': second,
          'config': {...config, 'working_day_enabled': false},
        },
      };
      await database.saveSnapshot(second, catalog);
      await database
          .into(database.storeDevices)
          .insert(
            StoreDevicesCompanion.insert(
              id: 'takeaway_till',
              profileId: const Value(second),
              name: 'Takeaway',
              credentialHash: 'device_hash',
              pairedAt: overnight,
            ),
          );
      await database
          .into(database.storeStaffGrants)
          .insert(
            StoreStaffGrantsCompanion.insert(
              deviceId: 'takeaway_till',
              operatorId: 'owner',
              displayName: 'Owner',
              role: 'owner',
              credentialHash: 'staff_hash',
            ),
          );
      final register = RegisterAuthority(database, now: () => overnight);
      final takeaway = await register.executePaired(
        commandId: 'takeaway_shift',
        credentialHash: 'staff_hash',
        action: RegisterAction.openShift,
        body: {'day_id': null},
      );
      expect(takeaway['working_day_id'], isNull);
      final side = jsonObject(
        (await database.readSnapshot(second))!['context'],
      );
      expect(side['working_day'], isNull);
      expect(jsonObject(side['cashier_shift'])['id'], 'takeaway_shift');
      await register.execute(
        commandId: 'close_old_shift',
        operatorId: 'owner',
        action: RegisterAction.closeShift,
        body: {
          'shift_id': 'old_shift',
          'activity_revision': shift['activity_revision'],
          'counts': [
            for (final row in jsonRows(shift['counts']))
              {
                'payment_type_id': row['payment_type_id'],
                'currency': row['currency'],
                'declared_minor': 0,
              },
          ],
        },
      );
      final closed = database
          .watchSnapshot(profileId)
          .firstWhere(
            (state) => jsonObject(state!['context'])['working_day'] == null,
          );
      await register.execute(
        commandId: 'close_old_day',
        operatorId: 'owner',
        action: RegisterAction.closeDay,
        body: {'day_id': 'old_day'},
      );
      expect(await closed, isNotNull);
      final events = await database.select(database.storeOperatingEvents).get();
      expect(
        events
            .singleWhere((event) => event.commandId == 'takeaway_shift')
            .profileId,
        second,
      );
      expect((await database.storeOperatingState())?.sequence, 5);
      expect(
        await database.storeHasOpenActivity(
          (await database.storeOperatingState())!,
        ),
        isTrue,
      );
    },
  );

  test('an unfinished cart restores its operator, selections, and quote after restart', () async {
    final directory = await Directory.systemTemp.createTemp('emenu-cart-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File(
      '${directory.path}${Platform.pathSeparator}register.sqlite',
    );
    FlutterSecureStorage.setMockInitialValues({});
    final api = PosApi('https://pos.example.test');
    addTearDown(api.close);

    final portion = {'id': 'large', 'name': 'Large', 'price_minor': 125};
    final milk = {'id': 'milk', 'name': 'Milk', 'price_minor': 25};
    final product = {
      ...coffee,
      'portions': [portion],
      'modifier_groups': [
        {
          'id': 'extras',
          'options': [milk],
        },
      ],
    };
    final original = snapshot('morning');
    original['catalog'] = {
      'products': [product],
    };
    Future<RegisterController> controller(RegisterDatabase db) async =>
        RegisterController(db)..installation.value = await db.installation();

    final first = RegisterDatabase(NativeDatabase(file));
    try {
      await prepare(first);
      await first.saveSnapshot(profileId, original);
      for (final id in ['owner', 'cashier']) {
        final context = jsonObject(original['context']);
        await RegisterAccess(first).enroll(
          api: api,
          slug: 'store',
          email: '$id@example.test',
          pin: '123456',
          session: {'token': 'fixture', 'expires_at': '2026-11-12T00:00:00Z'},
          snapshot: {
            'context': {
              ...context,
              'profile': {
                ...jsonObject(context['profile']),
                'branch_id': 'branch',
              },
              'operator': {
                'id': id,
                'name': id,
                'role': id == 'owner' ? 'owner' : 'staff',
              },
            },
          },
          updateSnapshot: false,
        );
      }
      final current = await controller(first);
      await LoginService(current).unlock('owner', '123456');
      expect(current.stage.value, RegisterStage.ready);
      current.selectTable('table');
      current.selectCustomer('walk_in');
      current.add(CartLine(product, portion: portion, modifiers: [milk]));
      current.quantity(0, 3);
      final line = current.cart.single;
      current.replaceCartLine(
        line,
        line.withLineEdits({
          'base_price_override_minor': 175,
          'discount_minor': 30,
          'note': 'For the patio',
        }),
      );
      expect(current.cartTotal, 627);
      await current.lock();
      await LoginService(current).unlock('cashier', '123456');
      expect(current.hasCartDraft, isFalse);
      current.selectTable('table', cover: 4);
      current.add(CartLine(product, portion: portion));
      await first
          .select(first.registerCartDrafts)
          .watch()
          .firstWhere(
            (drafts) => drafts.any((draft) => draft.operatorId == 'cashier'),
          );
    } finally {
      await first.close();
    }

    final reopened = RegisterDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final restored = await controller(reopened);
    final context = jsonObject(original['context']);
    await reopened.saveSnapshot(profileId, {
      ...original,
      'context': {
        ...context,
        'profile': {
          'id': profileId,
          'config': {...config, 'tax_rate_bps': 2000},
        },
      },
    });
    await LoginService(restored).unlock('owner', '123456');
    expect(restored.cart.single.quantity, 3);
    expect(restored.cart.single.portion?['id'], 'large');
    expect(restored.cart.single.modifiers.single['id'], 'milk');
    expect(restored.tableId.value, 'table');
    expect(restored.customerId.value, 'walk_in');
    expect(restored.cart.single.basePriceOverride, 175);
    expect(restored.cart.single.note, 'For the patio');
    expect(restored.cartTotal, 627);
    await restored.holdCart();
    expect(restored.message.value, 'PRICE_CHANGED');
    expect(await reopened.cartDraft('owner', profileId), isNotNull);
    expect(await reopened.watchHeldBills().first, isEmpty);

    restored.snapshot.value = await reopened.saveSnapshot(profileId, original);
    await restored.holdCart();
    final held = (await reopened.watchHeldBills().first).single;
    expect(await reopened.cartDraft('owner', profileId), isNull);
    expect(restored.hasCartDraft, isFalse);
    restored.resumeBill(held);
    await restored.discardCart();
    expect(await reopened.heldBill(profileId, held.id), isNotNull);
    expect(restored.hasCartDraft, isFalse);

    restored.resumeBill(held);
    restored.quantity(0, 4);
    await restored.lock();
    await LoginService(restored).unlock('owner', '123456');
    expect(restored.cart.single.quantity, 4);
    await restored.checkout([
      {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 847},
    ]);
    expect(restored.message.value, 'SAVED');
    expect(await reopened.heldBill(profileId, held.id), isNull);
    expect(await reopened.cartDraft('owner', profileId), isNull);
    final (savedSale, _) = (await reopened.watchSales().first).single;
    expect(savedSale.total, 847);
    final savedLine = jsonRows(
      jsonObject(jsonDecode(savedSale.request))['quote'],
    ).single;
    expect(savedLine['base_price_override_minor'], 175);
    expect(savedLine['note'], 'For the patio');
    expect(await reopened.cartDraft('cashier', profileId), isNotNull);

    await restored.lock();
    await reopened.saveSnapshot(profileId, {
      ...original,
      'context': {
        ...context,
        'profile': {
          'id': profileId,
          'config': {...config, 'table_mode': 'disabled'},
        },
      },
    });
    await LoginService(restored).unlock('cashier', '123456');
    expect(restored.tab.value, RegisterController.sellTab);
    expect(restored.tableId.value, 'table');
    expect(restored.guestCover.value, 4);
    expect(restored.cart.single.portion?['id'], 'large');
    final counterTotal = restored.cartTotal;
    await restored.checkout([
      {
        'payment_type_id': 'cash',
        'currency': 'USD',
        'amount_minor': counterTotal,
      },
    ]);
    expect(restored.message.value, 'SAVED');
    expect(await reopened.cartDraft('cashier', profileId), isNull);
    final sale = (await reopened.watchSales().first)
        .singleWhere((entry) => entry.$1.operatorId == 'cashier')
        .$1;
    final request = jsonObject(jsonDecode(sale.request));
    final draft = jsonObject(request['draft']);
    expect(draft, containsPair('table_id', null));
    expect(draft['guest_cover'], isNull);
    expect(jsonObject(request['receipt'])['table_label'], isNull);
    expect(sale.total, counterTotal);
  });

  test(
    'opening and switching tables keeps a local draft until submit',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await prepare(database);
      final state = snapshot('morning');
      state['tables'] = [
        ...jsonRows(state['tables']),
        {'id': 'second_table', 'label': 'A2', 'status': 'available'},
      ];
      await database.saveSnapshot(profileId, state);
      final controller = LocalAuthorityRegister(database);
      controller.installation.value = await database.installation();
      controller.operator.value = await database.operatorById('cashier');
      controller.applyProfileSnapshot(state);
      await controller.openTable('table', cover: 2);
      final table = jsonRows(state['tables']).first;
      expect(controller.tableStatus(table), 'vacant');
      expect(await database.watchHeldBills().first, isEmpty);
      expect(await database.nextSubmittedOrder(), isNull);
      controller.add(CartLine(coffee));
      controller.selectTab(RegisterController.tablesTab);

      final withoutShift = {
        ...state,
        'context': {...jsonObject(state['context']), 'cashier_shift': null},
      };
      await database.saveSnapshot(profileId, withoutShift);
      controller.applyProfileSnapshot(withoutShift);
      await controller.openTable('second_table', cover: 3);
      expect(controller.tableId.value, 'second_table');
      expect(controller.guestCover.value, 3);
      expect(controller.cart, isEmpty);
      expect(controller.tab.value, RegisterController.sellTab);
      expect(controller.tableStatus(table), 'vacant');
      expect(await database.watchHeldBills().first, isEmpty);
      expect(await database.nextSubmittedOrder(), isNull);
      expect(await database.parkedTableIds('cashier', profileId), ['table']);

      controller.selectTab(RegisterController.tablesTab);
      await controller.openTable('table');
      expect(controller.tableId.value, 'table');
      expect(controller.guestCover.value, 2);
      expect(controller.cart.single.quantity, 1);
      expect(controller.tableStatus(table), 'vacant');
      expect(await database.parkedTableIds('cashier', profileId), isEmpty);

      await database.saveSnapshot(profileId, state);
      controller.applyProfileSnapshot(state);
      expect(await controller.sales.submitOrder(), isTrue);
      final saved = (await database.watchHeldBills().first).single;
      expect(saved.tableId, 'table');
      final payload = jsonObject(jsonDecode(saved.payload));
      expect(payload['status'], 'submitted');
      expect(payload['table_status'], 'occupied');
      expect((await database.nextSubmittedOrder())?.saleId, saved.id);
      controller.heldBills.add(saved);
      expect(controller.tableStatus(table), 'occupied');
      controller.resumeBill(saved);
      final original = controller.cart.single;
      expect(original.submitted, isTrue);
      expect(controller.sales.hasNewOrderItems, isFalse);
      controller.add(CartLine(coffee));
      expect(controller.cart.length, 2);
      expect(controller.sales.hasNewOrderItems, isTrue);
      expect(controller.cart.last.submitted, isFalse);
      controller.quantity(1, 0);
      expect(controller.cart.single, same(original));
      expect(controller.sales.hasNewOrderItems, isFalse);
      controller.add(CartLine(coffee));
      controller.add(CartLine(coffee));
      expect(controller.cart.last.quantity, 2);
      controller.quantity(0, 0);
      expect(controller.sales.voidedLines.single.voided, isTrue);
      await controller.sales.saveScreenSettings(
        const SaleScreenSettings(showSubmittedDeletions: false),
      );
      expect(controller.sales.visibleDeletedItems.single.voided, isTrue);
      expect((await database.readUiPreferences())!['show_submitted_deletions'], isFalse);
      controller.operator.value = await database.operatorById('owner');
      expect(await controller.sales.submitOrder(), isTrue);
      final revised = jsonObject(
        jsonDecode((await database.watchHeldBills().first).single.payload),
      );
      final added = jsonRows(revised['lines']).single;
      final removed = jsonRows(revised['voided_lines']).single;
      expect(removed['status'], 'void');
      expect(removed['ordered_by'], 'cashier');
      expect(added['status'], 'submitted');
      expect(added['ordered_by'], 'owner');
      expect(added['order_session'], isNot(removed['order_session']));
      final updatedBill = (await database.watchHeldBills().first).single;
      controller.heldBills.value = [updatedBill];
      controller.resumeBill(updatedBill);
      expect(controller.sales.visibleDeletedItems, isEmpty);
      expect(controller.sales.voidedLines.single.voided, isTrue);
      controller.sales.screenSettings.value = const SaleScreenSettings();
      expect(controller.sales.visibleDeletedItems.single.voided, isTrue);
      expect(
        revised['total_minor'],
        controller.totalOf(CartLine(coffee, quantity: 2)).total,
      );
      await controller.lock();
    },
  );

  test(
    'an out-of-catalog table draft can be parked and reopened intact',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await prepare(database);
      final state = snapshot('morning');
      state['tables'] = [
        ...jsonRows(state['tables']),
        {'id': 'second_table', 'label': 'A2', 'status': 'available'},
      ];
      await database.saveSnapshot(profileId, state);
      final controller = LocalAuthorityRegister(database);
      controller.installation.value = await database.installation();
      controller.operator.value = await database.operatorById('cashier');
      controller.applyProfileSnapshot(state);
      await controller.openTable('table', cover: 2);
      controller.add(CartLine(coffee, quantity: 2));

      final changed = {
        ...state,
        'catalog': {'products': []},
      };
      await database.saveSnapshot(profileId, changed);
      controller.applyProfileSnapshot(changed);
      await controller.openTable('second_table', cover: 3);

      expect(controller.tableId.value, 'second_table');
      expect(controller.guestCover.value, 3);
      expect(controller.message.value, 'TABLE_DRAFT_KEPT');
      expect(controller.cart, isEmpty);
      expect(await database.watchHeldBills().first, isEmpty);
      expect(await database.parkedTableIds('cashier', profileId), ['table']);
      expect(await database.parkedTableIds('owner', profileId), isEmpty);

      await controller.openTable('table');
      expect(controller.tableId.value, 'table');
      expect(controller.guestCover.value, 2);
      expect(controller.cart.single.quantity, 2);
      expect(controller.cart.single.product['id'], 'coffee');
      expect(await database.parkedTableIds('cashier', profileId), isEmpty);
      await controller.holdCart();
      expect(controller.message.value, 'SELECTION_CHANGED');
      expect(controller.cart.single.quantity, 2);
      await controller.lock();
    },
  );

  test('live reversal replays its own request and leaves the original receipt intact', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepare(database);
    final body = order();
    final expected = body['expected_context'];
    const originalReceipt = {
      'id': 'server_paid',
      'status': 'paid',
      'reversed_by_sale_id': null,
      'payments': [
        {
          'payment_type_id': 'cash',
          'payment_type_name': 'Cash',
          'payment_kind': 'cash',
          'currency': 'USD',
          'amount_minor': 110,
        },
      ],
    };
    await database.queueSale(
      id: 'local_paid',
      profileId: profileId,
      operatorId: 'cashier',
      total: 110,
      currency: 'USD',
      request: {
        'draft': {'table_id': null, 'expected_context': expected},
        'quote': body['quote'],
      },
    );
    await database.saveSettlement('local_paid', originalReceipt);
    final authority = RegisterAuthority(database, now: () => overnight);
    final reversal = await authority.execute(
      commandId: 'live_reversal',
      operatorId: 'owner',
      action: RegisterAction.reverseSale,
      body: {
        'sale_id': 'local_paid',
        'reason': 'Returned',
        'expected_context': expected,
      },
    );
    expect(reversal['reverses_sale_id'], 'local_paid');
    expect((await database.sale('live_reversal')).total, -110);
    final keys = <String?>[];
    final api = PosApi(
      'https://pos.example.test',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/context')) {
          return http.Response(
            jsonEncode({
              'profile': {'id': profileId},
              'operator': {'id': 'owner'},
              'capabilities': {'sale_context_guard': true},
            }),
            200,
          );
        }
        expect(request.url.path.endsWith('/sales/server_paid/reverse'), isTrue);
        expect(jsonDecode(request.body), {
          'reason': 'Returned',
          'expected_context': expected,
          'expected_total_minor': 110,
        });
        keys.add(
          request.headers['Idempotency-Key'] ??
              request.headers['idempotency-key'],
        );
        if (keys.length == 1) {
          throw http.ClientException('Lost reversal acknowledgment');
        }
        return http.Response(
          jsonEncode({
            'id': 'server_reverse',
            'reverses_sale_id': 'server_paid',
            'total_minor': -110,
            'currency': 'USD',
          }),
          201,
        );
      }),
    );
    addTearDown(api.close);
    final sync = SaleSync(database, api, (actor, profile, work) {
      expect(actor, 'owner');
      return work('token');
    });
    await sync.wake();
    expect((await database.nextJob())?.lastError, 'OFFLINE');
    await database
        .update(database.saleOutbox)
        .write(
          SaleOutboxCompanion(
            retryAt: Value(DateTime.now().subtract(const Duration(seconds: 1))),
          ),
        );
    await sync.wake();
    expect(keys, ['live_reversal_reverse', 'live_reversal_reverse']);
    expect((await database.sale('live_reversal')).settlement, isNotNull);
    expect(
      jsonDecode((await database.sale('local_paid')).settlement!),
      originalReceipt,
    );
  });

  test('working day bill lookup is scoped to managers and the active day', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepare(database);
    await database.startStoreAuthority('day_bill_epoch', 'Asia/Phnom_Penh');
    final authority = RegisterAuthority(database, now: () => overnight);
    await authority.execute(
      commandId: 'opening_day',
      operatorId: 'owner',
      action: RegisterAction.openDay,
      body: {},
    );
    for (final (id, dayId) in [
      ('open_bill', 'opening_day'),
      ('previous_bill', 'previous_day'),
    ]) {
      await database.into(database.heldBills).insert(
        HeldBill(
          id: id,
          profileId: 'other_register',
          workingDayId: dayId,
          payload: jsonEncode({
            'currency': 'USD',
            'total_minor': 600,
            'table_status': 'occupied',
            'lines': [{'product_name': 'Iced tea', 'quantity': 1}],
          }),
          revision: 1,
          updatedAt: overnight,
        ),
      );
    }
    final reports = RegisterShiftReports(database);
    const request = {
      'kind': 'day_bill',
      'id': 'opening_day',
      'bill_id': 'open_bill',
      'profile_id': 'other_register',
    };
    final detail = await reports.read(profileId, 'manager', request);
    expect(detail['status'], 'submitted');
    expect(jsonRows(detail['lines']).single['product_name'], 'Iced tea');
    await expectLater(
      reports.read(profileId, 'staff', request),
      throwsA(errorCode('SHIFT_DETAILS_UNAVAILABLE')),
    );
    await expectLater(
      reports.read(profileId, 'manager', {...request, 'bill_id': 'previous_bill'}),
      throwsA(errorCode('SHIFT_DETAILS_UNAVAILABLE')),
    );
  });

  test('store reconciliation keeps the drawer blind and reopens the saved shift offline', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepare(database);
    final original = snapshot('morning');
    final context = jsonObject(original['context']);
    await database.saveSnapshot(profileId, {
      ...original,
      'context': {
        ...context,
        'capabilities': {
          ...jsonObject(context['capabilities']),
          'shift_management': true,
        },
      },
    });
    await database.startStoreAuthority('shift_epoch', 'Asia/Phnom_Penh');
    final authority = RegisterAuthority(database, now: () => overnight);
    Future<Json> send(
      String id,
      RegisterAction action,
      Json body, [
      String actor = 'owner',
    ]) => authority.execute(
      commandId: id,
      operatorId: actor,
      action: action,
      body: body,
    );
    await send('opening_day', RegisterAction.openDay, {});
    final shift = await send('opening_shift', RegisterAction.openShift, {
      'day_id': 'opening_day',
      'opening_cash': [
        {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 1000},
      ],
    }, 'cashier');
    final reports = RegisterShiftReports(database);
    final preview = cashierShiftMetadata(shift, false);
    expect(
      jsonRows(preview['counts'])
          .every((row) => !row.containsKey('expected_minor')),
      isTrue,
    );
    final result = await reports.read(profileId, 'staff', {
      'kind': 'summary',
      'id': 'opening_shift',
    });
    expect(result['drawer_counts'], isEmpty);
    final count = {
      'activity_revision': preview['activity_revision'],
      'counts': [
        for (final row in jsonRows(preview['counts']))
          {
            'payment_type_id': row['payment_type_id'],
            'currency': row['currency'],
            'declared_minor': row['currency'] == 'USD' ? 990 : 0,
          },
      ],
    };
    final review = await reports.read(profileId, 'staff', {
      'kind': 'review',
      'id': 'opening_shift',
      'count': count,
    });
    expect(
      jsonRows(review['counts'])
          .firstWhere((row) => row['currency'] == 'USD')['variance_minor'],
      -10,
    );
    await send('cash_adjustment', RegisterAction.cashMovement, {
      'shift_id': 'opening_shift',
      'payment_type_id': 'cash',
      'currency': 'USD',
      'kind': 'cash_in',
      'amount_minor': 100,
      'reason': 'add_change',
      'reason_code': 'add_change',
    }, 'cashier');
    await expectLater(
      reports.read(profileId, 'staff', {
        'kind': 'review',
        'id': 'opening_shift',
        'count': count,
      }),
      throwsA(errorCode('RECONCILIATION_CHANGED')),
    );
    await send('pay_shift_bill', RegisterAction.checkout, {
      ...order(),
      'expected_context': {
        'business_date': '2026-11-12',
        'working_day_id': 'opening_day',
        'shift_id': 'opening_shift',
      },
      'payments': [
        {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 110},
      ],
    }, 'cashier');
    await send('closing_shift', RegisterAction.closeShift, {
      ...count,
      'shift_id': 'opening_shift',
      'activity_revision': 3,
    }, 'cashier');
    final closed = await reports.read(profileId, 'staff', {
      'kind': 'summary',
      'id': 'opening_shift',
    });
    expect(
      jsonRows(closed['closing_counts'])
          .firstWhere((row) => row['currency'] == 'USD')['variance_minor'],
      -220,
    );
    expect(jsonRows(closed['sales']).single['amount_minor'], 110);
    expect(jsonRows(closed['payments']).single['payments_minor'], 110);
    await expectLater(
      send('cashier_reopen', RegisterAction.reopenShift, {
        'shift_id': 'opening_shift',
        'reason': 'Mistake',
      }, 'cashier'),
      throwsA(errorCode('MANAGER_REQUIRED')),
    );
    final reopened = await send('manager_reopen', RegisterAction.reopenShift, {
      'shift_id': 'opening_shift',
      'reason': 'Mistake',
    });
    expect(reopened['id'], 'opening_shift');
    expect(reopened['activity_revision'], 4);
    expect(reopened['closing_counts'], isNull);
    expect(
      jsonRows(reopened['counts'])
          .firstWhere((row) => row['currency'] == 'USD')['expected_minor'],
      1210,
    );
    expect(
      (await database.savedCommand('closing_shift'))?.result,
      contains('variance_minor'),
    );
    final history = await reports.read(profileId, 'staff', {'kind': 'history'});
    expect(history['cashier_shifts'], isEmpty);
  });

  for (final (days, shifts) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    test('offline store honors day=$days and shift=$shifts', () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await prepare(database);
      final profileSnapshot = snapshot('old');
      final context = jsonObject(profileSnapshot['context']);
      final profile = jsonObject(context['profile']);
      await database.saveSnapshot(profileId, {
        ...profileSnapshot,
        'context': {
          ...context,
          'profile': {
            ...profile,
            'config': {
              ...config,
              'working_day_enabled': days,
              'cashier_shift_enabled': shifts,
              'table_mode': 'optional',
            },
          },
        },
      });
      await database.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
      final authority = RegisterAuthority(database, now: () => overnight);
      if (days) {
        await authority.execute(
          commandId: 'local_day',
          operatorId: 'owner',
          action: RegisterAction.openDay,
          body: {},
        );
      }
      if (shifts) {
        await authority.execute(
          commandId: 'local_shift',
          operatorId: 'cashier',
          action: RegisterAction.openShift,
          body: {'day_id': days ? 'local_day' : null},
        );
      }
      final effective = jsonObject(
        (await database.readSnapshot(profileId))!['context'],
      );
      final operation = registerOperatingContext(effective, overnight);
      await authority.execute(
        commandId: 'local_checkout',
        operatorId: 'cashier',
        action: RegisterAction.checkout,
        body: {
          ...order(),
          'table_id': null,
          'expected_context': operation,
          'payments': [
            {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 110},
          ],
        },
      );
      final events = await database.select(database.storeOperatingEvents).get();
      expect(events.map((event) => event.kind), [
        if (days) 'open_day',
        if (shifts) 'open_shift',
        'checkout',
      ]);
      final checkout = jsonObject(jsonDecode(events.last.envelope));
      expect(jsonObject(checkout['payload'])['expected_context'], {
        'working_day_id': days ? 'local_day' : null,
        'shift_id': shifts ? 'local_shift' : null,
        'business_date': '2026-11-12',
      });
    });
  }

  test(
    'a till resumes its pending checkout from SQLite after a restart',
    () async {
      final hostDb = RegisterDatabase(NativeDatabase.memory());
      addTearDown(hostDb.close);
      await prepare(hostDb);
      final warn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(() {
        driftRuntimeOptions.dontWarnAboutMultipleDatabases = warn;
      });
      final authority = RegisterAuthority(hostDb, now: () => overnight);
      final host = StoreHost(
        authority,
        StoreCertificate.generate(),
        verifyPosSession: (_) async => {
          'business': {'id': 'store'},
          'profile': {'id': profileId, 'branch_id': 'branch'},
          'operator': {'id': 'owner', 'name': 'Owner', 'role': 'owner'},
        },
      );
      await host.start(address: InternetAddress.loopbackIPv4, port: 0);
      final port = host.port!;
      addTearDown(host.close);
      final invite = host.invitation('127.0.0.1');

      final folder = await Directory.systemTemp.createTemp('emenu-till-');
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}${Platform.pathSeparator}till.sqlite');
      FlutterSecureStorage.setMockInitialValues({});
      final tillDb = RegisterDatabase(NativeDatabase(file));
      final original = RegisterNetwork(
        RegisterAuthority(tillDb),
        RegisterAccess(tillDb),
      );
      final checkout = {
        ...order(),
        'payments': [
          {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 110},
        ],
      };
      final String id;
      try {
        await prepare(tillDb);
        await original.pair(
          code: invite.encode(),
          label: 'Restart till',
          operatorId: 'owner',
          posToken: 'owner-token',
        );
        for (final id in ['owner', 'cashier']) {
          await tillDb.saveCartDraft(
            operatorId: id,
            profileId: profileId,
            billId: null,
            payload: '{}',
          );
        }
        await host.close();
        await expectLater(
          original.submit('owner', RegisterAction.checkout, checkout),
          throwsA(errorCode('STORE_UNREACHABLE')),
        );
        id = (await tillDb.tillCommand('owner'))!.commandId;
        await expectLater(
          original.submit('owner', RegisterAction.checkout, checkout),
          throwsA(errorCode('STORE_COMMAND_PENDING')),
        );
      } finally {
        await original.close();
        await tillDb.close();
      }

      // The host may have committed before the first reply reached the till.
      await authority.execute(
        commandId: id,
        operatorId: 'owner',
        action: RegisterAction.checkout,
        body: checkout,
      );
      await host.start(address: InternetAddress.loopbackIPv4, port: port);
      final restoredDb = RegisterDatabase(NativeDatabase(file));
      addTearDown(restoredDb.close);
      final restored = RegisterNetwork(
        RegisterAuthority(restoredDb),
        RegisterAccess(restoredDb),
      );
      addTearDown(restored.close);
      final api = PosApi('https://pos.example.test');
      addTearDown(api.close);
      await restored.restore(api);
      expect(await restoredDb.cartDraft('owner', profileId), isNotNull);
      expect(await restored.retry('owner'), RegisterAction.checkout);
      expect(await restoredDb.tillCommand('owner'), isNull);
      expect(await restoredDb.cartDraft('owner', profileId), isNull);
      expect(await restoredDb.cartDraft('cashier', profileId), isNotNull);
      expect((await restored.state('owner')).sales.single.$1.id, id);
      expect((await hostDb.watchSales().first).length, 1);

      await restoredDb.saveCartDraft(
        operatorId: 'owner',
        profileId: profileId,
        billId: 'stale_bill',
        payload: '{}',
      );
      await expectLater(
        restored.submit('owner', RegisterAction.checkout, {
          ...checkout,
          'bill_id': 'stale_bill',
          'bill_revision': 1,
        }),
        throwsA(errorCode('BILL_CHANGED')),
      );
      expect(await restoredDb.tillCommand('owner'), isNull);
      expect(
        (await restoredDb.cartDraft('owner', profileId))?.billId,
        'stale_bill',
      );
    },
  );

  test(
    'two paired TLS clients share a bill, shift and checkout with WAN down',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await prepare(database);
      final authority = RegisterAuthority(database, now: () => overnight);
      final certificate = StoreCertificate.generate();
      var wanUp = true;
      final host = StoreHost(
        authority,
        certificate,
        verifyPosSession: (token) async {
          if (!wanUp) throw const PosApiError(0, 'OFFLINE', 'WAN down');
          return {
            'business': {'id': 'store'},
            'profile': {'id': profileId, 'branch_id': 'branch'},
            'operator': {
              'id': token,
              'name': token,
              'role': token == 'owner' ? 'owner' : 'cashier',
              'permissions': {
                'allow_process_payment': true,
                'allow_void_bill': true,
              },
            },
          };
        },
      );
      await host.start(address: InternetAddress.loopbackIPv4, port: 0);
      addTearDown(host.close);
      final firstInvite = StoreInvitation.parse(
        host.invitation('127.0.0.1').encode(),
      );
      expect(host.invitationActive(firstInvite), isTrue);
      final wrongCertificate = StoreClient(
        StoreEndpoint(firstInvite.endpoint.uri.toString(), 'a' * 64),
      );
      addTearDown(wrongCertificate.close);
      await expectLater(
        wrongCertificate.pair(
          invitation: firstInvite,
          attemptId: const Uuid().v4(),
          label: 'spoofed',
          posToken: 'owner',
        ),
        throwsA(errorCode('STORE_CERTIFICATE')),
      );

      final first = StoreClient(firstInvite.endpoint);
      addTearDown(first.close);
      final pairingId = const Uuid().v4();
      Future<Json> firstPair(String id) => first.pair(
        invitation: firstInvite,
        attemptId: id,
        label: 'Front till',
        posToken: 'owner',
      );
      final owner = await firstPair(pairingId);
      expect(host.invitationActive(firstInvite), isFalse);
      expect(await firstPair(pairingId), owner);
      await expectLater(
        firstPair(const Uuid().v4()),
        throwsA(errorCode('PAIRING_USED')),
      );

      final secondInvite = host.invitation('127.0.0.1');
      expect(host.invitationActive(secondInvite), isTrue);
      expect(host.invitationActive(firstInvite), isFalse);
      final second = StoreClient(secondInvite.endpoint);
      addTearDown(second.close);
      final secondOwner = await second.pair(
        invitation: secondInvite,
        attemptId: const Uuid().v4(),
        label: 'Bar till',
        posToken: 'owner',
      );
      final secondDevice = secondOwner['device_credential'] as String;
      final cashier = await second.enroll(secondDevice, 'cashier');
      final firstGrant = owner['staff_credential'] as String;
      final secondGrant = cashier['staff_credential'] as String;
      wanUp = false;

      for (final destination in ['network:127.0.0.1:9100', 'bluetooth']) {
        var active = 0;
        final printed = <String>[];
        Future<void> ticket(String label) async {
          expect(++active, 1);
          try {
            await Future<void>.delayed(const Duration(milliseconds: 15));
            printed.add(label);
          } finally {
            active--;
          }
        }
        await Future.wait([
          first.withPrinterTurn(owner['device_credential'] as String,
              destination, () => ticket('receipt A')),
          second.withPrinterTurn(secondDevice, destination, () => ticket('receipt B')),
          host.printerQueue.run(destination, () => ticket('food')),
          host.printerQueue.run(destination, () => ticket('drink')),
        ]);
        expect(printed, unorderedEquals(['food', 'drink', 'receipt A', 'receipt B']));
        await expectLater(first.withPrinterTurn(storeSecret(), destination,
            () => ticket('unpaired')), throwsFormatException);
      }

      const free = CartLine(coffee, isFree: true, note: 'Complimentary');
      final freeQuote = free.quote(config);

      await first.command(
        staffCredential: firstGrant,
        id: 'lan_hold',
        action: RegisterAction.hold,
        body: {
          ...order(),
          'cart_line_edits_version': 1,
          'total_minor': 0,
          'quote': [freeQuote],
        },
      );
      final shared = await second.state(secondGrant);
      expect(jsonRows(shared['bills']).single['id'], 'lan_hold');
      final view = jsonObject(jsonObject(shared['snapshot'])['context']);
      expect(view['store_cart_line_edits'], isTrue);
      final held = HeldBill.fromJson(jsonRows(shared['bills']).single);
      final sharedLine = CartLine.fromHeldSnapshot(
        jsonRows(jsonObject(jsonDecode(held.payload))['lines']).single,
      );
      expect(sharedLine.isFree, isTrue);
      expect(sharedLine.note, 'Complimentary');
      expect(jsonObject(view['operator'])['id'], 'cashier');
      expect(jsonObject(view['cashier_shift'])['id'], 'morning');
      final known = shared['snapshot_version'] as String;
      expect(
        (await second.state(secondGrant, snapshotVersion: known))['snapshot'],
        isNull,
      );
      await database.saveSnapshot(profileId, snapshot('night'));
      final night = await first.state(firstGrant, snapshotVersion: known);
      final newContext = jsonObject(jsonObject(night['snapshot'])['context']);
      expect(jsonObject(newContext['cashier_shift'])['id'], 'night');

      final body = {
        ...order(billId: 'lan_hold', revision: 1, shift: 'night'),
        'cart_line_edits_version': 1,
        'total_minor': 0,
        'quote': [sharedLine.quote(config)],
        'payments': [],
      };
      await expectLater(
        second.command(
          staffCredential: secondGrant,
          id: 'lan_old_hold',
          action: RegisterAction.hold,
          body: order(billId: 'lan_hold', revision: 1, shift: 'night'),
        ),
        throwsA(errorCode('CART_LINE_UPGRADE_REQUIRED')),
      );
      Future<Json> pay(StoreClient till, String grant, String id) =>
          till.command(
            staffCredential: grant,
            id: id,
            action: RegisterAction.checkout,
            body: body,
          );
      final competing = await Future.wait<Object>([
        pay(
          first,
          firstGrant,
          'lan_pay_a',
        ).then<Object>((value) => value, onError: (Object error) => error),
        pay(
          second,
          secondGrant,
          'lan_pay_b',
        ).then<Object>((value) => value, onError: (Object error) => error),
      ]);
      expect(
        competing.whereType<PosApiError>().single,
        errorCode('BILL_CHANGED'),
      );
      final checkout = competing.whereType<Json>().single;
      expect(checkout['bill_id'], 'lan_hold');
      expect(jsonObject(checkout['sale'])['id'], 'lan_hold');
      final paid = await first.state(firstGrant);
      expect(jsonRows(paid['bills']), isEmpty);
      final posted = jsonObject(jsonRows(paid['sales']).single['sale']);
      expect(posted['total'], 0);
      final cashierWon = posted['operatorId'] == 'cashier';
      expect(
        cashierWon
            ? await pay(second, secondGrant, 'lan_pay_b')
            : await pay(first, firstGrant, 'lan_pay_a'),
        checkout,
      );
      expect((await database.watchSales().first).length, 1);
      await first.command(
        staffCredential: firstGrant,
        id: 'lan_void_bill',
        action: RegisterAction.hold,
        body: order(shift: 'night'),
      );
      Future<Json> discard() => second.command(
        staffCredential: secondGrant,
        id: 'lan_void_command',
        action: RegisterAction.discard,
        body: {
          'bill_id': 'lan_void_bill',
          'bill_revision': 1,
          'reason': 'Guest cancelled',
        },
      );
      expect(await discard(), {'bill_id': 'lan_void_bill'});
      expect(await discard(), {'bill_id': 'lan_void_bill'});
      final history = await first.salesHistory(firstGrant);
      expect(jsonObject(history['history_scope'])['id'], 'night');
      final records = RegisterHistory.fromJson(history);
      expect(records.held, isEmpty);
      expect(records.sales.single.$1.id, 'lan_hold');
      expect(records.discarded.single.billId, 'lan_void_bill');
      expect(records.discarded.single.operatorName, 'cashier');

      final closedShiftSnapshot = snapshot('night');
      (closedShiftSnapshot['context'] as Map).remove('cashier_shift');
      await database.saveSnapshot(profileId, closedShiftSnapshot);
      final archived = await first.salesHistory(
        firstGrant,
        selection: (dates: null, shift: 'night', day: null),
      );
      expect(jsonObject(archived['history_scope'])['kind'], 'archive');
      final historicalRecords = RegisterHistory.fromJson(archived);
      expect(historicalRecords.sales.single.$1.id, 'lan_hold');
      expect(historicalRecords.discarded.single.billId, 'lan_void_bill');
      expect(historicalRecords.held, isEmpty);

      await host.revoke(secondOwner['device_id'] as String);
      await expectLater(
        second.salesHistory(secondGrant),
        throwsA(errorCode('STORE_ACCESS_REQUIRED')),
      );
      await expectLater(
        second.state(secondGrant),
        throwsA(errorCode('STORE_ACCESS_REQUIRED')),
      );
      await expectLater(
        second.enroll(secondDevice, 'cashier'),
        throwsA(errorCode('STORE_ACCESS_REQUIRED')),
      );
    },
  );

  test(
    'store register checks price and serializes two edits of one bill',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await prepare(database);
      final authority = RegisterAuthority(database, now: () => overnight);
      await expectLater(
        authority.execute(
          commandId: 'forged',
          operatorId: 'cashier',
          action: RegisterAction.hold,
          body: order(product: {...coffee, 'price_minor': 10}),
        ),
        throwsA(errorCode('PRICE_CHANGED')),
      );
      expect(await database.savedCommand('forged'), isNull);
      await authority.execute(
        commandId: 'first',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: order(),
      );
      final edits = await Future.wait<Object>([
        for (final (actor, qty) in [('cashier', 2), ('owner', 3)])
          authority
              .execute(
                commandId: 'edit_$actor',
                operatorId: actor,
                action: RegisterAction.hold,
                body: order(billId: 'first', revision: 1, quantity: qty),
              )
              .then<Object>(
                (response) => response,
                onError: (Object error) => error,
              ),
      ]);
      expect(edits.whereType<PosApiError>(), [errorCode('BILL_CHANGED')]);
      expect(edits.whereType<Json>().single, {'bill_id': 'first'});
      expect((await database.heldBill(profileId, 'first'))?.revision, 2);
    },
  );

  test('per-user grants protect a requested bill and allow unchanged discounted payment', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepare(database);
    final authority = RegisterAuthority(database, now: () => overnight);
    final permissions = {
      'allow_start_working_day': false,
      'allow_close_working_day': false,
      'allow_start_cashier_shift': false,
      'allow_close_cashier_shift': false,
      'allow_change_product_price': false,
      'allow_free_item': false,
      'allow_discount_on_item': false,
      'allow_discount_on_bill': false,
      'allow_process_payment': true,
      'allow_cancel_print_bill': false,
    };
    Future<void> grant() => database.saveOperatorPermissions(profileId, {
      'id': 'cashier', 'permissions': permissions,
    });
    await grant();
    final controller = RegisterController(database);
    controller.installation.value = await database.installation();
    controller.operator.value = await database.operatorById('cashier');
    await controller.loadUserPermissions('cashier');
    controller.snapshot.value = {
      ...snapshot('morning'), 'context': {
        ...jsonObject(snapshot('morning')['context']),
        'operator': {'id': 'owner', 'permissions': {'allow_free_item': true}},
      },
    };
    expect(controller.allowsAction('allow_free_item'), isFalse);
    expect(controller.allowsAction('allow_process_payment'), isTrue);
    await expectLater(authority.execute(commandId: 'denied_day', operatorId: 'cashier',
      action: RegisterAction.openDay, body: {}), throwsA(errorCode('PERMISSION_DENIED')));
    final line = CartLine(coffee).withLineEdits({'discount_minor': 10});
    final quoted = line.quote(config);
    final printed = {
      ...order(), 'cart_line_edits_version': 1, 'table_status': 'bill_requested',
      'submit_order': true, 'quote': [quoted], 'total_minor': quoted['total_minor'],
    };
    await authority.execute(commandId: 'printed', operatorId: 'owner',
      action: RegisterAction.hold, body: printed);
    final held = (await database.heldBill(profileId, 'printed'))!;
    final saved = jsonObject(jsonDecode(held.payload));
    expect(saved['status'], 'bill_requested');
    final input = {
      ...order(billId: held.id, revision: held.revision),
      'cart_line_edits_version': 1,
      'quote': CartLine.billLines(saved).map((line) => line.quote(config)).toList(),
      'total_minor': saved['total_minor'],
    };
    await expectLater(authority.execute(commandId: 'edit_locked', operatorId: 'owner',
      action: RegisterAction.hold, body: input), throwsA(errorCode('BILL_REQUESTED')));
    await expectLater(authority.execute(commandId: 'unlock_denied', operatorId: 'cashier',
      action: RegisterAction.hold, body: {'bill_id': held.id, 'bill_revision': held.revision,
      'cancel_print_bill': true}), throwsA(errorCode('PERMISSION_DENIED')));
    await expectLater(authority.execute(commandId: 'pay_changed', operatorId: 'cashier',
      action: RegisterAction.checkout, body: {...input, 'note': 'changed', 'payments': [
        {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': saved['total_minor']},
      ]}), throwsA(errorCode('BILL_REQUESTED')));
    await authority.execute(commandId: 'pay_locked', operatorId: 'cashier',
      action: RegisterAction.checkout, body: {...input, 'payments': [
        {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': saved['total_minor']},
      ]});
    expect(await database.heldBill(profileId, held.id), isNull);
    expect((await database.nextJob())?.saleId, held.id);

    await authority.execute(commandId: 'printed_again', operatorId: 'owner',
      action: RegisterAction.hold, body: printed);
    permissions['allow_cancel_print_bill'] = true;
    await grant();
    final next = (await database.heldBill(profileId, 'printed_again'))!;
    await authority.execute(commandId: 'unlock_allowed', operatorId: 'cashier',
      action: RegisterAction.hold, body: {'bill_id': next.id, 'bill_revision': next.revision,
      'cancel_print_bill': true});
    final unlocked = (await database.heldBill(profileId, next.id))!;
    expect(jsonObject(jsonDecode(unlocked.payload))['status'], 'submitted');
    expect(unlocked.revision, next.revision + 1);
  });

  test('resubmitting a local table bill uses the replacement day on the same date', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final authority = RegisterAuthority(database, now: () => overnight);
    await prepare(database);
    await authority.execute(
      commandId: 'original_bill',
      operatorId: 'owner',
      action: RegisterAction.hold,
      body: {
        ...order(),
        'submit_order': true,
        'table_status': 'occupied',
      },
    );
    await database.acknowledgeSubmittedOrder(
      (await database.nextSubmittedOrder())!,
    );
    final held = (await database.heldBill(profileId, 'original_bill'))!;
    final previous = CartLine.billLines(jsonObjectFromString(held.payload)).single;
    final added = CartLine(coffee, quantity: 2);
    final edit = {
      ...order(billId: held.id, revision: held.revision, shift: 'night'),
      'submit_order': true,
      'table_status': 'occupied',
      'total_minor': previous.totals(config).total + added.totals(config).total,
      'quote': [previous.quote(config), added.quote(config)],
    };

    Future<Json> replaceDay(String date) async {
      final state = snapshot('night');
      final context = jsonObject(state['context'])
        ..['working_day'] = {'id': 'replacement_day', 'business_date': date};
      await database.saveSnapshot(profileId, {...state, 'context': context});
      return registerOperatingContext(context, overnight);
    }

    final differentDate = await replaceDay('2026-11-12');
    await expectLater(
      authority.execute(
        commandId: 'different_day',
        operatorId: 'cashier',
        action: RegisterAction.hold,
        body: {...edit, 'expected_context': differentDate},
      ),
      throwsA(errorCode('BILL_WORKING_DAY_CHANGED')),
    );
    expect(await database.nextSubmittedOrder(), isNull);
    expect((await database.heldBill(profileId, held.id))?.revision, held.revision);

    final replacement = await replaceDay('2026-11-11');
    await authority.execute(
      commandId: 'submit_edit',
      operatorId: 'cashier',
      action: RegisterAction.hold,
      body: {...edit, 'expected_context': replacement},
    );
    final updated = (await database.heldBill(profileId, held.id))!;
    expect(updated.workingDayId, 'replacement_day');
    expect(updated.revision, held.revision + 1);
    final submitted = (await database.nextSubmittedOrder())!;
    expect(submitted.saleId, held.id);
    final payload = jsonObjectFromString(submitted.payload);
    expect(payload['expected_context'], replacement);
    expect(jsonRows(payload['lines']).map((line) => line['quantity']), [1, 2]);
  });

  test('checkout after shift handoff keeps business date and replays after restart', () async {
    final directory = await Directory.systemTemp.createTemp('emenu-register-');
    final file = File('${directory.path}${Platform.pathSeparator}register.db');
    addTearDown(() => directory.delete(recursive: true));
    final database = RegisterDatabase(NativeDatabase(file));
    final authority = RegisterAuthority(database, now: () => overnight);
    const payments = [
      {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 60},
      {'payment_type_id': 'cash', 'currency': 'KHR', 'amount_minor': 2000},
    ];
    final paymentCommand = {
      ...order(billId: 'held', revision: 1, shift: 'night'),
      'payments': payments,
    };
    try {
      await prepare(database);
      await authority.execute(
        commandId: 'held',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: order(),
      );
      await database.saveSnapshot(profileId, snapshot('night'));
      await expectLater(
        authority.execute(
          commandId: 'pay',
          operatorId: 'cashier',
          action: RegisterAction.checkout,
          body: {
            ...order(billId: 'held', revision: 1),
            'payments': payments,
          },
        ),
        throwsA(errorCode('SALE_CONTEXT_CHANGED')),
      );
      expect(await database.nextJob(), isNull);
      expect(await database.heldBill(profileId, 'held'), isNotNull);
      await authority.execute(
        commandId: 'pay',
        operatorId: 'cashier',
        action: RegisterAction.checkout,
        body: paymentCommand,
      );
    } finally {
      await database.close();
    }

    final reopened = RegisterDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    final restarted = RegisterAuthority(reopened, now: () => overnight);
    await reopened.saveSnapshot(profileId, snapshot('later'));
    expect(
      await restarted.execute(
        commandId: 'pay',
        operatorId: 'cashier',
        action: RegisterAction.checkout,
        body: paymentCommand,
      ),
      {'bill_id': 'held'},
    );
    await expectLater(
      restarted.execute(
        commandId: 'pay',
        operatorId: 'owner',
        action: RegisterAction.checkout,
        body: paymentCommand,
      ),
      throwsA(errorCode('IDEMPOTENCY_CONFLICT')),
    );
    await expectLater(
      restarted.execute(
        commandId: 'pay',
        operatorId: 'cashier',
        action: RegisterAction.checkout,
        body: {...paymentCommand, 'payments': []},
      ),
      throwsA(errorCode('IDEMPOTENCY_CONFLICT')),
    );
    expect(await reopened.heldBill(profileId, 'held'), isNull);
    expect(
      await reopened.hasHeldBillsOnDay('day', profileId: profileId),
      isFalse,
    );
    expect(
      await reopened.hasUnsyncedSales(profileId, 'shift_id', 'night'),
      isTrue,
    );
    final sales = await reopened.watchSales().first;
    final (sale, job) = sales.single;
    expect(sale.operatorId, 'cashier');
    expect(job.status, 'pending');
    expect(sale.total, 110);
    final draft = jsonObject(jsonObject(jsonDecode(sale.request))['draft']);
    expect(draft['expected_context'], {
      'business_date': '2026-11-11',
      'working_day_id': 'day',
      'shift_id': 'night',
    });
  });
}
