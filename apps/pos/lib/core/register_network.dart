import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'api_endpoint.dart';
import 'pos_api.dart';
import 'printer_queue.dart';
import 'online_order_store.dart';
import 'register_history_scope.dart';
import 'register_access.dart';
import 'register_authority.dart';
import 'register_database.dart';
import 'register_therapists.dart';
import 'store_booking_drafts.dart';
import 'store_host.dart';
import 'store_transport.dart';
import 'telegram_notifications.dart';

class RegisterNetwork {
  RegisterNetwork(this.authority, this.access, {this.onError});

  final RegisterAuthority authority;
  final RegisterAccess access;
  final void Function(Object error)? onError;
  RegisterDatabase get _db => authority.database;

  static const _certificateKey = 'emenu.pos.store.certificate';
  static const _deviceKey = 'emenu.pos.store.device';
  StoreHost? host;
  final _printerQueue = PrinterQueue();
  StoreClient? _till;
  Timer? _staffValidation;
  Completer<void>? _validatingStaff;
  String? _snapshotVersion;
  String? _attemptId;
  String? _attemptCode;
  final _bookingDraftPollAt = <String, DateTime>{};
  final _bookingDraftPolls = <String>{};
  final _therapistTimingPollAt = <String, DateTime>{};
  final _therapistTimingPolls = <String>{};

  bool get isTill => _till != null;

  Future<void> withPrinterTurn(String destination, Future<void> Function() write) async {
    final client = _till;
    if (client != null) {
      final credential = await access.vault.read(key: _deviceKey);
      if (credential == null) throw _signInRequired;
      return client.withPrinterTurn(credential, destination, write);
    }
    return _printerQueue.run(destination, write);
  }

  Future<void> restore(PosApi api) async {
    final settings = await _db.networkSettings();
    if (settings?.mode == 'host') {
      await _startHost(api, createIdentity: false);
    } else if (settings?.mode == 'till' && _till == null) {
      _till = StoreClient(
        StoreEndpoint(settings!.endpoint!, settings.fingerprint!),
      );
    }
  }

  Future<void> enableHost(PosApi api) async {
    if (isTill) throw _alreadyPaired;
    await _startHost(api, createIdentity: true);
    await _db
        .into(_db.storeNetworkSettings)
        .insertOnConflictUpdate(
          StoreNetworkSettingsCompanion.insert(id: const Value(1), mode: 'host'),
        );
  }

  Future<void> disableHost() async {
    await (_db.delete(_db.storeNetworkSettings)
          ..where((row) => row.mode.equals('host')))
        .go();
    _staffValidation?.cancel();
    _staffValidation = null;
    final server = host;
    host = null;
    await server?.close();
    await _validatingStaff?.future;
  }

  Future<void> _startHost(PosApi api, {required bool createIdentity}) async {
    if (host != null) return;
    final saved = await access.vault.read(key: _certificateKey);
    final StoreCertificate certificate;
    if (saved != null) {
      certificate = StoreCertificate.fromJson(jsonObject(jsonDecode(saved)));
    } else {
      if (!createIdentity) {
        throw const PosApiError(
          409,
          'STORE_CERTIFICATE',
          'The store identity is unavailable.',
        );
      }
      certificate = StoreCertificate.generate();
      await access.vault.write(
        key: _certificateKey,
        value: jsonEncode(certificate.toJson()),
      );
    }
    final server = StoreHost(
      authority,
      certificate,
      printerQueue: _printerQueue,
      verifyPosSession: (token) =>
          api.request(ApiEndpoint.context, token: token),
      reloadProfile: (operatorId, profileId, {scope}) async {
        final store = await _db.storeOperatingState();
        final snapshot = await access.withSession(
          api,
          operatorId,
          (token) => scope == null
              ? access.prepareProfile(api, token)
              : access.prepareProfileReload(api, token, scope),
          profileId: profileId,
        );
        if (scope != ProfileReload.catalog) {
          final context = jsonObject(snapshot['context']);
          if (jsonObject(context['profile'])['id'] != profileId ||
              jsonObject(context['operator'])['id'] != operatorId) {
            throw _wrongActor;
          }
        }
        await authority.serialize(() async {
          final current = await _db.storeOperatingState();
          if (current?.epoch != store?.epoch ||
              current?.phase != store?.phase) {
            throw const FormatException('SALE_CONTEXT_CHANGED');
          }
          if (scope == null) {
            await _db.saveSnapshot(profileId, snapshot);
          } else {
            await _db.saveProfileReload(profileId, scope, snapshot);
          }
        });
      },
      readServerSaleHistory:
          (operatorId, profileId, page, saleId, selection, ids) =>
              access.withSession(
                api,
                operatorId,
                (token) => saleId == null
                    ? api.activeSalesPage(
                        token,
                        page!,
                        filters: {
                          ...historyParameters(selection),
                          if (ids != null) 'history_ids': ids.join(','),
                        },
                      )
                    : api.request(ApiEndpoint.saleById(saleId), token: token),
                profileId: profileId,
              ),
      requestCustomerDirectory: (operatorId, profileId, input) =>
          _cloudCustomerDirectory(api, operatorId, profileId, input),
      syncBookingDrafts: (operatorId, profileId) =>
          syncBookingDrafts(api, operatorId, profileId),
      syncTherapistTimings: (operatorId, profileId) =>
          syncTherapistTimings(api, operatorId, profileId),
      discoveryName: () async {
        if ((await _db.storeOperatingState())?.phase != 'active') return null;
        return (await _db.installation())?.businessSlug;
      },
      onVerified: (context, token) async {
        final profileId = jsonObject(context['profile'])['id'] as String;
        if (profileId != (await _db.installation())!.profileId) {
          final snapshot = await access.prepareProfile(
            api,
            token,
            context: context,
          );
          await authority.serialize(
            () => _db.saveSnapshot(profileId, snapshot),
          );
        }
        await access.rememberPairedSession(api, context, token);
      },
      onError: onError,
    );
    try {
      await server.start();
    } on SocketException {
      throw const PosApiError(
        409,
        'STORE_PORT_BUSY',
        'Port 8879 is unavailable.',
      );
    }
    host = server;
    _staffValidation = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_validateStaff(api)),
    );
    unawaited(_validateStaff(api));
  }

  void syncBookingDrafts(PosApi api, String operatorId, String profileId) {
    if (host == null || _bookingDraftPolls.contains(profileId)) return;
    final now = DateTime.now();
    final previous = _bookingDraftPollAt[profileId];
    if (previous != null &&
        now.difference(previous) < const Duration(seconds: 10)) {
      return;
    }
    _bookingDraftPollAt[profileId] = now;
    _bookingDraftPolls.add(profileId);
    unawaited(_receiveBookingDrafts(api, operatorId, profileId));
  }

  Future<void> _receiveBookingDrafts(
    PosApi api,
    String operatorId,
    String profileId,
  ) async {
    final server = host;
    try {
      final store = await _db.storeOperatingState();
      if (store == null || store.phase != 'active') return;
      String? after;
      do {
        final page = await access.withSession(
          api,
          operatorId,
          (token) => api.request(
            ApiEndpoint.storeBookingDrafts,
            token: token,
            query: {if (after != null) 'after': after!},
          ),
          profileId: profileId,
        );
        final drafts = jsonRows(page['sales']);
        if (drafts.isNotEmpty) {
          await authority.serialize(() async {
            final active = await _db.storeOperatingState();
            if (host != server ||
                active?.epoch != store.epoch ||
                active?.phase != 'active') {
              return;
            }
            final snapshot = await _db.readSnapshot(profileId);
            if (snapshot == null) return;
            for (final bill in drafts) {
              try {
                await adoptStoreBookingDraft(_db, snapshot, store.epoch, bill);
              } on FormatException catch (error) {
                developer.log(
                  'Could not restore the held booking bill',
                  error: error,
                );
              }
            }
          });
        }
        after = page['next_id'] as String?;
      } while (after != null && host == server);
    } on PosApiError catch (error) {
      // LAN sales continue while the cloud endpoint is unreachable.
      if (!error.transient && error.status != 404) {
        developer.log('Could not fetch held booking bills', error: error.code);
      }
    } catch (error, stack) {
      developer.log(
        'Could not fetch held booking bills',
        error: error,
        stackTrace: stack,
      );
    } finally {
      _bookingDraftPolls.remove(profileId);
    }
  }

  void syncTherapistTimings(PosApi api, String operatorId, String profileId) {
    if (isTill || _therapistTimingPolls.contains(profileId)) return;
    final now = DateTime.now();
    final last = _therapistTimingPollAt[profileId];
    if (last != null && now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _therapistTimingPollAt[profileId] = now;
    _therapistTimingPolls.add(profileId);
    unawaited(_receiveTherapistTimings(api, operatorId, profileId));
  }

  Future<void> _receiveTherapistTimings(
    PosApi api,
    String operatorId,
    String profileId,
  ) async {
    try {
      final store = await _db.storeOperatingState();
      if (store == null || store.phase != 'active' || await _db.nextStoreEvent() != null) {
        return;
      }
      final snapshot = await _db.readSnapshot(profileId);
      if (snapshot == null || !registerSupportsTherapists(jsonObject(snapshot['context']))) {
        return;
      }
      final board = await access.withSession(
        api,
        operatorId,
        (token) => api.request(ApiEndpoint.therapists, token: token),
        profileId: profileId,
      );
      if (isTill) return;
      await authority.serialize(
        () => cacheCloudTherapistTimings(_db, profileId, store, board),
      );
    } on PosApiError catch (error) {
      if (!error.transient) {
        developer.log('Could not restore service timers', error: error.code);
      }
    } catch (error, stack) {
      developer.log('Could not restore service timers', error: error, stackTrace: stack);
    } finally {
      _therapistTimingPolls.remove(profileId);
    }
  }

  Future<void> _validateStaff(PosApi api) async {
    if (_validatingStaff != null) return;
    final validation = _validatingStaff = Completer<void>();
    try {
      final setup = await _db.installation();
      if (setup == null) return;
      final grants = await (_db.select(_db.storeStaffGrants).join([
        innerJoin(
          _db.storeDevices,
          _db.storeDevices.id.equalsExp(_db.storeStaffGrants.deviceId),
        ),
      ])..where(_db.storeDevices.revokedAt.isNull())).get();
      final ids = {
        for (final row in grants)
          (
            row.readTable(_db.storeStaffGrants).operatorId,
            row.readTable(_db.storeDevices).profileId ?? setup.profileId,
          ),
      };
      final refreshed = {setup.profileId};
      for (final (id, profileId) in ids) {
        try {
          final context = await access.withSession(api, id, (token) async {
            final store = await _db.storeOperatingState();
            final context = await api.request(
              ApiEndpoint.context,
              token: token,
            );
            if (jsonObject(context['profile'])['id'] != profileId ||
                jsonObject(context['operator'])['id'] != id) {
              throw _wrongActor;
            }
            if (!refreshed.contains(profileId)) {
              final snapshot = await access.prepareProfile(
                api,
                token,
                context: context,
              );
              await authority.serialize(() async {
                final current = await _db.storeOperatingState();
                if (current?.epoch == store?.epoch &&
                    current?.phase == store?.phase) {
                  await _db.saveSnapshot(profileId, snapshot);
                  refreshed.add(profileId);
                }
              });
            }
            return context;
          }, profileId: profileId);
          final actor = jsonObject(context['operator']);
          await _db.saveOperatorPermissions(profileId, actor);
          final devices = _db.selectOnly(_db.storeDevices)
            ..addColumns([_db.storeDevices.id])
            ..where(
              _db.storeDevices.profileId.equals(profileId) |
                  (profileId == setup.profileId
                      ? _db.storeDevices.profileId.isNull()
                      : const Constant(false)),
            );
          await (_db.update(_db.storeStaffGrants)..where(
                (row) =>
                    row.operatorId.equals(id) & row.deviceId.isInQuery(devices),
              ))
              .write(
                StoreStaffGrantsCompanion(
                  role: Value(actor['role'] as String),
                  displayName: Value(actor['name'] as String),
                ),
              );
        } on PosApiError catch (error) {
          if (error.transient) return;
        }
      }
    } catch (error) {
      onError?.call(error);
    } finally {
      validation.complete();
      _validatingStaff = null;
    }
  }

  Future<void> pair({
    required String code,
    required String label,
    required String operatorId,
    required String posToken,
  }) async {
    if (isTill || host != null) throw _alreadyPaired;
    final bills = await (_db.select(_db.heldBills)..limit(1)).get();
    final sales = await (_db.select(_db.localSales)..limit(1)).get();
    if (bills.isNotEmpty || sales.isNotEmpty) {
      throw const PosApiError(
        409,
        'STORE_HAS_SALES',
        'Pair a new register before recording sales.',
      );
    }
    final invitation = StoreInvitation.parse(code);
    final client = StoreClient(invitation.endpoint);
    if (_attemptCode != code) {
      _attemptCode = code;
      _attemptId = const Uuid().v4();
    }
    try {
      final reply = await client.pair(
        invitation: invitation,
        attemptId: _attemptId!,
        label: label,
        posToken: posToken,
      );
      if (reply['operator_id'] != operatorId) throw _wrongActor;
      await access.vault.write(
        key: _deviceKey,
        value: reply['device_credential'] as String,
      );
      await _saveStaff(operatorId, reply);
      await _db.transaction(() async {
        await _db.clearLocalCartDrafts();
        await _db.into(_db.storeNetworkSettings).insertOnConflictUpdate(
          StoreNetworkSettingsCompanion.insert(
            id: const Value(1),
            mode: 'till',
            endpoint: Value(client.endpoint.uri.toString()),
            fingerprint: Value(client.endpoint.fingerprint),
          ),
        );
      });
      _till = client;
      _attemptCode = null;
      _attemptId = null;
    } catch (_) {
      client.close();
      rethrow;
    }
  }

  Future<void> enroll(String operatorId, String posToken) async {
    final device = await access.vault.read(key: _deviceKey);
    if (device == null) throw _signInRequired;
    final reply = await _till!.enroll(device, posToken);
    await _saveStaff(operatorId, reply);
  }

  Future<void> checkDetachedTillCommands() async {
    if (await (_db.select(_db.tillCommands)..limit(1)).getSingleOrNull() != null) {
      throw const FormatException('TILL_RECOVERY_PENDING');
    }
  }

  Future<void> removeTillSettings() async {
    await (_db.delete(_db.storeNetworkSettings)
          ..where((row) => row.mode.equals('till')))
        .go();
  }

  void closeDetachedTill() {
    _till?.close();
    _till = null;
    _snapshotVersion = null;
    _attemptId = null;
    _attemptCode = null;
  }

  Future<void> _saveStaff(String operatorId, Json reply) async {
    final profileId = reply['profile_id'];
    if (reply['operator_id'] != operatorId ||
        (profileId != null &&
            profileId != (await _db.installation())?.profileId)) {
      throw _wrongActor;
    }
    await access.vault.write(
      key: _staffKey(operatorId),
      value: reply['staff_credential'] as String,
    );
  }

  Future<
    ({
      Json? snapshot,
      List<HeldBill> bills,
      List<(LocalSale, SaleOutboxData)> sales,
    })
  >
  state(
    String operatorId, {
    bool reloadMenu = false,
    ProfileReload? reload,
  }) async {
    final client = _till!;
    final setup = (await _db.installation())!;
    final reply = await client.state(
      await _staff(operatorId),
      snapshotVersion: _snapshotVersion,
      reloadMenu: reloadMenu,
      reload: reload,
    );
    final received = reply['snapshot'];
    if ((reloadMenu && (reply['menu_reloaded'] != true || received is! Map)) ||
        (reload != null &&
            (reply['profile_reloaded'] != reload.name || received is! Map))) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the store register to reload settings or catalog.',
      );
    }
    if (!identical(_till, client) ||
        (await _db.installation())?.profileId != setup.profileId) {
      throw const FormatException('SALE_CONTEXT_CHANGED');
    }
    Json? snapshot;
    if (received is Map) {
      snapshot = jsonObject(received);
      if (reload == null) {
        await _db.saveSnapshot(setup.profileId, snapshot);
      } else {
        snapshot = await _db.saveProfileReload(
          setup.profileId,
          reload,
          snapshot,
        );
      }
    }
    // A scoped response does not advance the version of the full local snapshot.
    if (reload == null) _snapshotVersion = reply['snapshot_version'] as String;
    return (
      snapshot: snapshot,
      bills: jsonRows(reply['bills']).map(HeldBill.fromJson).toList(),
      sales: jsonRows(reply['sales'])
          .map(
            (row) => (
              LocalSale.fromJson(jsonObject(row['sale'])),
              SaleOutboxData.fromJson(jsonObject(row['sync'])),
            ),
          )
          .toList(),
    );
  }

  Future<Json> salesHistory(
    String operatorId, {
    int? serverPage,
    String? saleId,
    List<String>? heldIds,
    HistorySelection? selection,
    List<String>? historyIds,
  }) async => _till!.salesHistory(
    await _staff(operatorId),
    serverPage: serverPage,
    saleId: saleId,
    heldIds: heldIds,
    selection: selection,
    historyIds: historyIds,
  );

  Future<Json> customerDirectory(
    PosApi api,
    String operatorId,
    String profileId,
    Json input, {
    bool directCloud = false,
  }) async {
    final till = _till;
    if (till == null || directCloud) {
      return _cloudCustomerDirectory(api, operatorId, profileId, input);
    }
    final result = await till.customerDirectory(
      await _staff(operatorId),
      input,
    );
    await _cacheCustomerResult(input, result);
    return result;
  }

  Future<Json> _cloudCustomerDirectory(
    PosApi api,
    String operatorId,
    String profileId,
    Json input,
  ) async {
    final operation = input['operation'];
    if (operation == 'groups') {
      return access.withSession(
        api,
        operatorId,
        (token) async => {
          'customer_groups': await api.pages(
            ApiEndpoint.customerGroups,
            'customer_groups',
            token,
          ),
        },
        profileId: profileId,
      );
    }
    final id = input['customer_id'];
    if (operation != 'create' &&
        (id is! String || !RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(id))) {
      throw RegisterAuthority.invalidCommand;
    }
    if (operation == 'photo') {
      return access.withSession(
        api,
        operatorId,
        (token) => api.request(
          ApiEndpoint.customerPhotoFor(id as String),
          token: token,
        ),
        profileId: profileId,
      );
    }
    final commandId = input['command_id'];
    if (commandId is! String) throw RegisterAuthority.invalidCommand;
    final (method, path) = switch (operation) {
      'create' => ('POST', ApiEndpoint.customers),
      'update' => ('PATCH', ApiEndpoint.customerFor(id as String)),
      'delete' => ('DELETE', ApiEndpoint.customerFor(id as String)),
      _ => throw RegisterAuthority.invalidCommand,
    };
    final result = await access.withSession(
      api,
      operatorId,
      (token) => api.request(
        path,
        method: method,
        token: token,
        commandId: commandId,
        body: operation == 'delete' ? {} : jsonObject(input['fields']),
      ),
      profileId: profileId,
    );
    await _cacheCustomerResult(input, result);
    return result;
  }

  Future<void> _cacheCustomerResult(Json input, Json result) async {
    if (input['operation'] == 'groups' || input['operation'] == 'photo') return;
    final deleted = input['operation'] == 'delete';
    final id = (deleted ? input['customer_id'] : result['id']) as String;
    final setup = await _db.installation();
    if (setup != null) {
      await authority.serialize(
        () => _db.cacheCustomerChange(
          setup.businessId,
          id,
          deleted ? null : result,
        ),
      );
    }
  }

  Future<Json> submit(
    String operatorId,
    RegisterAction action,
    Json body,
  ) async {
    final command = await _db.transaction(() async {
      if (await _db.tillCommand(operatorId) != null) {
        throw const PosApiError(
          409,
          'STORE_COMMAND_PENDING',
          'Waiting for the store register.',
        );
      }
      final command = TillCommand(
        operatorId: operatorId,
        commandId: const Uuid().v4(),
        action: action.name,
        payload: jsonEncode({
          ...body,
          if (action == RegisterAction.hold || action == RegisterAction.checkout ||
              action == RegisterAction.requestTableBills)
            'station_name': await _db.stationName(),
        }),
      );
      await _db.into(_db.tillCommands).insert(command);
      return command;
    });
    return _send(command);
  }

  Future<Json> shiftManagement(String operatorId, Json body) async =>
      _till!.shiftManagement(await _staff(operatorId), body);

  Future<Json> therapists(String operatorId) async =>
      _till!.therapists(await _staff(operatorId));

  Future<RegisterAction?> retry(String operatorId) async {
    final command = await _db.tillCommand(operatorId);
    if (command == null || command.action == 'cloud_shift') return null;
    await _send(command, verify: true);
    return RegisterAction.values.byName(command.action);
  }

  Future<Json> _send(
    TillCommand command, {
    bool verify = false,
  }) async {
    final action = RegisterAction.values.byName(command.action);
    final notification = TelegramCloseEvent.forAction(action);
    final body = jsonObject(jsonDecode(command.payload));
    final mergeTarget = action == RegisterAction.hold
        ? body['merge_target_id'] as String?
        : null;
    HeldBill? mergedBill;
    var acknowledged = false;
    Json result = {};
    try {
      var found = false;
      if (verify &&
          notification == null &&
          !action.consumesCart &&
          action != RegisterAction.requestTableBills &&
          action != RegisterAction.reverseSale && action != RegisterAction.reopenSale) {
        try {
          found =
              (await shiftManagement(command.operatorId, {
                'kind': 'command',
                'id': command.commandId,
              }))['found'] ==
              true;
        } on PosApiError catch (error) {
          if (error.status != 404) rethrow;
        }
      }
      if (!found) {
        final staff = await _staff(command.operatorId);
        result = await _till!.command(
          staffCredential: staff,
          id: command.commandId,
          action: action,
          body: body,
        );
        acknowledged = true;
        if (body['split_parts'] != null || body['restore_split'] == true ||
            body['table_split'] != null) {
          mergedBill = HeldBill.fromJson(jsonObject(result['merged_bill']));
        } else if (mergeTarget != null) {
          if (result['merged_bill'] case final Map bill) {
            mergedBill = HeldBill.fromJson(jsonObject(bill));
          } else {
            // Earlier store registers acknowledge the merge with the ID only.
            final state = await _till!.state(staff);
            final bill = jsonRows(state['bills'])
                .where((row) => row['id'] == mergeTarget)
                .firstOrNull;
            if (bill != null) mergedBill = HeldBill.fromJson(bill);
          }
          if (mergedBill != null &&
              (mergedBill.id != mergeTarget ||
                  mergedBill.revision <= (body['merge_target_revision'] as int))) {
            throw const PosApiError(
              409,
              'BILL_CHANGED',
              'The store did not return the merged bill.',
            );
          }
        }
      }
    } on PosApiError catch (error) {
      // A definitive rejection can be corrected. Keep ambiguous writes until acknowledged.
      if (!acknowledged &&
          !error.transient &&
          error.status != 401 &&
          error.status != 403 &&
          error.status != 408) {
        await _db.removeTillCommand(command.commandId);
      }
      rethrow;
    }
    // Save the review before removing the durable till command. A crash here
    // replays the same host command and review, never a second sale.
    if (action.consumesCart && result['bill_id'] is String) {
      final setup = await _db.installation();
      if (setup != null) await OnlineOrderStore(_db).recordBill(
        business: setup.businessId, billId: result['bill_id'] as String,
        lines: jsonRows(body['quote']),
        submit: body['submit_order'] == true || action == RegisterAction.checkout,
        discard: action == RegisterAction.discard,
        previouslySubmitted: {
          for (final line in jsonRows(body['quote']))
            if (line['status'] == 'submitted' && line['online_order'] is Map)
              line['online_order']['id'] as String,
        },
      );
    }
    Future<void> acknowledge() => _db.acknowledgeTillCommand(
      command,
      consumeCart: action.consumesCart,
      billId: action == RegisterAction.discard
          ? body['bill_id'] as String
          : null,
      nextTableId: action.nextTableId(body),
      reopenedBill: action.reopenedBill(body),
      mergedBill: mergedBill,
      requestedBills: action == RegisterAction.requestTableBills
          ? jsonRows(result['requested_bills']).map(HeldBill.fromJson).toList()
          : const [],
    );
    if (notification == null) {
      await acknowledge();
    } else {
      // Replaying an acknowledged close with the same command ID returns its
      // committed result. Save its message before removing the till command.
      await _db.transaction(() async {
        if ((await _db.tillCommand(command.operatorId))?.commandId != command.commandId) return;
        final setup = await _db.installation();
        final snapshot = setup == null ? null : await _db.readSnapshot(setup.profileId);
        if (setup != null && snapshot != null) {
          await TelegramNotifications(_db).enqueue(
            profileId: setup.profileId,
            commandId: command.commandId,
            event: notification,
            context: jsonObject(snapshot['context']),
            result: result,
          );
        }
        await acknowledge();
      });
    }
    return result;
  }

  Future<String> _staff(String id) async {
    final credential = await access.vault.read(key: _staffKey(id));
    if (credential == null) throw _signInRequired;
    return credential;
  }

  String _staffKey(String id) => 'emenu.pos.store.staff.$id';

  Future<List<String>> addresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: true,
    );
    return {
      for (final interface in interfaces)
        for (final address in interface.addresses) address.address,
      '127.0.0.1',
    }.toList();
  }

  Future<void> close() async {
    _staffValidation?.cancel();
    _till?.close();
    await host?.close();
    await _validatingStaff?.future;
  }

  static const _alreadyPaired = PosApiError(
    409,
    'STORE_ALREADY_CONFIGURED',
    'This register is already configured.',
  );
  static const _wrongActor = PosApiError(
    403,
    'STORE_ACCESS_REQUIRED',
    'Sign in with the matching store account.',
  );
  static const _signInRequired = PosApiError(
    401,
    'SIGN_IN_REQUIRED',
    'Sign in with your password.',
  );
}
