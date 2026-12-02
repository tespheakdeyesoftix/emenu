import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_access.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_network.dart';
import 'package:emenu_pos/core/store_host.dart';
import 'package:emenu_pos/core/store_transport.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as fixture;

class _Access extends RegisterAccess {
  _Access(super.database);
  @override
  Future<T> withSession<T>(
    PosApi api,
    String operatorId,
    Future<T> Function(String token) request, {
    String? profileId,
  }) => request('test-device-session');
  @override
  Future<Json> prepareProfile(
    PosApi api,
    String token, {
    Json? context,
    bool enablingStore = false,
  }) async => (await database.readSnapshot(fixture.profileId))!;
  @override
  Future<void> adoptDeviceSession(
    PosApi api,
    String operatorId,
    Json context,
  ) async {}
}

class _Register extends RegisterController {
  _Register(super.database, this.testApi) : super(access: _Access(database));
  final PosApi testApi;
  Object? lastError;
  @override
  PosApi get api => testApi;
  @override
  Future<void> run(
    Future<void> Function() action, {
    bool showLoading = true,
  }) async {
    busy.value = true;
    message.value = null;
    try {
      await action();
    } catch (error) {
      lastError = error;
      showError(error);
    } finally {
      busy.value = false;
    }
  }
}

class _SetupRegister extends _Register {
  _SetupRegister(super.database, super.testApi);

  late final _network = _SetupNetwork(authority, access);

  @override
  RegisterNetwork get network => _network;
}

class _SetupNetwork extends RegisterNetwork {
  _SetupNetwork(super.authority, super.access);

  @override
  Future<void> enableHost(PosApi api) async {
    await authority.database
        .into(authority.database.storeNetworkSettings)
        .insert(StoreNetworkSettingsCompanion.insert(mode: 'host'));
    host = StoreHost(
      authority,
      StoreCertificate.generate(),
      verifyPosSession: (_) async => {},
    );
  }
}

void main() {
  setUpAll(tz.initializeTimeZones);
  for (final occupied in [false, true]) {
    test(
      'one-step offline server setup with assigned branch=$occupied',
      () async {
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await fixture.prepare(db);
        final raw = fixture.snapshot('old-shift');
        raw['context']['capabilities']['store_operations'] = true;
        await db.saveSnapshot(fixture.profileId, raw);
        final api = PosApi(
          'https://pos.example.test',
          client: MockClient((request) async {
            expect(request.method, 'POST');
            expect(
              request.url.path.endsWith(ApiEndpoint.storeAuthority),
              isTrue,
            );
            return http.Response(
              jsonEncode(
                occupied
                    ? {
                        'code': 'STORE_REGISTER_REQUIRED',
                        'error': 'Assigned elsewhere',
                      }
                    : {
                        'epoch': 'epoch-1',
                        'last_sequence': 0,
                        'timezone': 'Asia/Phnom_Penh',
                      },
              ),
              occupied ? 409 : 201,
              headers: {'Content-Type': 'application/json'},
            );
          }),
        );
        addTearDown(api.close);
        final register = _SetupRegister(db, api)
          ..installation.value = await db.installation()
          ..operator.value = await db.operatorById('owner')
          ..snapshot.value = raw;
        addTearDown(register.stop);
        await register.setupOfflineServer();
        expect(register.hosting.value, !occupied);
        expect(
          register.storeOperations,
          !occupied,
          reason: '${register.lastError} / ${await db.storeOperatingState()}',
        );
        expect((await db.networkSettings())?.mode, occupied ? null : 'host');
        expect(
          (await db.storeOperatingState())?.phase,
          occupied ? null : 'active',
        );
        expect(
          register.message.value,
          occupied ? 'STORE_ASSIGNED_ELSEWHERE' : null,
        );
      },
    );
  }
  for (final scenario in [
    'owned branch',
    'other register',
    'missing local state',
    'unsaved draft',
  ]) {
    test('reset offline server: $scenario', () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      await db.saveSnapshot(fixture.profileId, fixture.snapshot('old-shift'));
      await db
          .into(db.storeNetworkSettings)
          .insert(StoreNetworkSettingsCompanion.insert(mode: 'host'));
      if (scenario == 'owned branch' || scenario == 'unsaved draft') {
        await db.startStoreAuthority('epoch-1', 'Asia/Phnom_Penh');
      }
      if (scenario == 'unsaved draft') {
        await db.saveCartDraft(
          operatorId: 'owner',
          profileId: fixture.profileId,
          billId: null,
          payload: '{}',
        );
      }
      final methods = <String>[];
      final api = PosApi(
        'https://pos.example.test',
        client: MockClient((request) async {
          methods.add(request.method);
          expect(request.url.path.endsWith(ApiEndpoint.storeAuthority), isTrue);
          if (request.method == 'DELETE') {
            expect(jsonDecode(request.body), {
              'epoch': 'epoch-1',
              'last_sequence': 0,
            });
          }
          return http.Response(
            jsonEncode(
              request.method == 'DELETE'
                  ? {'ok': true}
                  : {
                      'authority': {
                        'owned_by_device': scenario == 'missing local state',
                      },
                    },
            ),
            200,
            headers: {'Content-Type': 'application/json'},
          );
        }),
      );
      final register = _Register(db, api)
        ..installation.value = await db.installation()
        ..operator.value = await db.operatorById('owner')
        ..snapshot.value = await db.readSnapshot(fixture.profileId)
        ..hosting.value = true;
      addTearDown(api.close);
      await register.resetOfflineServer();
      switch (scenario) {
        case 'owned branch':
          expect(methods, ['DELETE']);
          expect(await db.storeOperatingState(), isNull);
          expect(await db.networkSettings(), isNull);
          expect(register.hosting.value, isFalse);
        case 'other register':
          expect(methods, ['GET']);
          expect(await db.networkSettings(), isNull);
          expect(register.hosting.value, isFalse);
        case 'missing local state':
          expect(methods, ['GET']);
          expect(register.message.value, 'RESTORE_STORE_DATA');
          expect((await db.networkSettings())?.mode, 'host');
        case 'unsaved draft':
          expect(methods, isEmpty);
          expect(register.message.value, 'STORE_SYNC_FIRST');
          expect((await db.storeOperatingState())?.phase, 'active');
          expect(await db.hasLocalDrafts(), isTrue);
      }
    });
  }
  test(
    'failed branch assignment does not strand the main POS in pending setup',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      final raw = jsonObject(
        jsonDecode(jsonEncode(fixture.snapshot('cloud-shift'))),
      );
      raw['context']['capabilities']['store_operations'] = true;
      raw['context']['store_authority_required'] = true;
      await db.saveSnapshot(fixture.profileId, raw);
      final api = PosApi(
        'https://pos.example.test',
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path.endsWith(ApiEndpoint.storeAuthority), isTrue);
          return http.Response(
            jsonEncode({
              'code': 'STORE_REGISTER_REQUIRED',
              'error': 'Use the designated store register',
            }),
            409,
            headers: {'Content-Type': 'application/json'},
          );
        }),
      );
      final register = _Register(db, api)
        ..installation.value = await db.installation()
        ..operator.value = await db.operatorById('owner')
        ..snapshot.value = raw;
      register.network.host = StoreHost(
        register.authority,
        StoreCertificate.generate(),
        verifyPosSession: (_) async => {},
      );
      try {
        await register.enableOfflineOperations();
        expect(register.message.value, 'STORE_ASSIGNED_ELSEWHERE');
        expect(await db.storeOperatingState(), isNull);
        expect(register.storeAuthorityPending, isFalse);
        expect(register.context['store_authority_required'], isTrue);
      } finally {
        await register.stop();
        api.close();
      }
    },
  );
  for (final scenario in [
    'saved authority',
    'recover unused authority',
    'recover day and shift',
    'another device',
    'missing operation history',
    'unverified owner',
    'orphaned local events',
  ]) {
    test('main register shift: $scenario', () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      final raw = jsonObject(
        jsonDecode(jsonEncode(fixture.snapshot('old-cloud-shift'))),
      );
      raw['context']['cashier_shift'] = null;
      raw['context']['working_day'] = null;
      raw['context']['store_authority_required'] = true;
      raw['context']['capabilities']['store_operations'] = true;
      raw['context']['profile']['config'] = {
        ...fixture.config,
        'working_day_enabled': scenario == 'recover day and shift',
      };
      await db.saveSnapshot(fixture.profileId, raw);
      await db
          .into(db.storeNetworkSettings)
          .insert(StoreNetworkSettingsCompanion.insert(mode: 'host'));
      if (scenario == 'saved authority') {
        await db.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
      }
      if (scenario == 'orphaned local events') {
        await db
            .into(db.storeOperatingEvents)
            .insert(
              StoreOperatingEventsCompanion.insert(
                epoch: 'epoch',
                sequence: 1,
                commandId: 'old-command',
                resourceId: 'old-shift',
                operatorId: 'owner',
                kind: 'shift.opened',
                envelope: '{}',
                retryAt: DateTime.now(),
              ),
            );
      }
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        expect(request.method, 'GET');
        expect(request.url.path.endsWith(ApiEndpoint.storeAuthority), isTrue);
        return http.Response(
          jsonEncode({
            'authority': {
              'owned_by_device': scenario == 'another device'
                  ? false
                  : scenario == 'unverified owner'
                  ? null
                  : true,
              'epoch': 'epoch',
              'timezone': 'Asia/Phnom_Penh',
              'last_sequence': scenario == 'missing operation history' ? 3 : 0,
            },
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      });
      final api = PosApi('https://pos.example.test', client: client);
      final register = _Register(db, api)
        ..installation.value = await db.installation()
        ..operator.value = await db.operatorById('owner')
        ..snapshot.value =
            raw // Reproduce a stale cloud snapshot on the main POS.
        ..online.value = true;
      try {
        expect(register.storeOperations, isFalse);
        final result = await register.openCashierShift({
          'opening_cash': [],
        }, businessDate: register.operatingContext['business_date'] as String);
        if (scenario == 'saved authority' ||
            scenario == 'recover unused authority' ||
            scenario == 'recover day and shift') {
          expect(result, isTrue, reason: register.message.value);
          expect(register.storeOperations, isTrue);
          expect(register.context['cashier_shift'], isNotNull);
          expect(
            (await db.storeOperatingState())!.sequence,
            scenario == 'recover day and shift' ? 2 : 1,
          );
          expect(await db.hasPendingCloudShift(), isFalse);
          expect(requests.length, scenario == 'saved authority' ? 0 : 1);
        } else {
          expect(result, isFalse);
          expect(
            register.message.value,
            ['another device', 'unverified owner'].contains(scenario)
                ? 'STORE_ASSIGNED_ELSEWHERE'
                : 'RESTORE_STORE_DATA',
          );
          expect(await db.storeOperatingState(), isNull);
          expect(register.context['cashier_shift'], isNull);
          expect(await db.hasPendingCloudShift(), isFalse);
        }
      } finally {
        await register.stop();
        api.close();
      }
    });
  }
}
