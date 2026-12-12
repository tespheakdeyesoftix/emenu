import 'user_permissions.dart';
import 'online_order_store.dart';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../features/sales/sale/cart_line.dart';
import '../features/printing/kitchen_order_store.dart';
import '../features/sales/sale/split_bill.dart';
import 'catalog_prices.dart';
import 'document_numbers.dart';
import 'pos_api.dart';
import 'bill_information.dart';
import 'pricing.dart';
import 'sale_types.dart';
import 'register_database.dart';
import 'register_operating.dart';
import 'register_therapists.dart';
import 'telegram_notifications.dart';
import '../features/sales/sale/sale_reversal.dart';
import '../features/sales/sale/reopen_paid_sale.dart';

export 'register_operating.dart' show RegisterAction, registerOperatingContext;

/// Owns mutations for both the store register and paired tills.
class RegisterAuthority {
  RegisterAuthority(this.database, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final RegisterDatabase database;
  final DateTime Function() _now;
  Future<void> _operationTail = Future.value();

  Future<T> serialize<T>(Future<T> Function() operation) {
    final result = _operationTail.then((_) => operation());
    _operationTail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<Json> execute({
    required String commandId,
    required String operatorId,
    required RegisterAction action,
    required Json body,
    bool consumeLocalCart = false,
  }) => _execute(
    commandId: commandId,
    action: action,
    body: body,
    consumeLocalCart: consumeLocalCart,
    notifyLocally: true,
    authenticate: () async {
      final operator = await database.operatorById(operatorId);
      return operator == null || operator.accessRevoked
          ? null
          : (
              profileId: null,
              stationName: await database.stationName(),
              actor: (
                id: operator.id,
                displayName: operator.displayName,
                role: operator.role,
              ),
            );
    },
  );

  Future<Json> executePaired({
    required String commandId,
    required String credentialHash,
    required RegisterAction action,
    required Json body,
  }) => _execute(
    commandId: commandId,
    action: action,
    // The station is print metadata. Keep replay fingerprints compatible
    // with commands saved before tills included their station name.
    body: {...body}..remove('station_name'),
    authenticate: () async {
      final staff = await database.storeStaff(credentialHash);
      return staff == null
          ? null
          : (
              profileId: staff.profileId,
              stationName: RegisterDatabase.validStationName(body['station_name'])
                  ? (body['station_name'] as String).trim() : staff.deviceName,
              actor: (
                id: staff.grant.operatorId,
                displayName: staff.grant.displayName,
                role: staff.grant.role,
              ),
            );
    },
  );

  Future<Json> _execute({
    required String commandId,
    required RegisterAction action,
    required Json body,
    required Future<({String? profileId, RegisterActor actor, String stationName})?> Function()
    authenticate,
    bool consumeLocalCart = false,
    bool notifyLocally = false,
  }) async {
    if (!_validId(commandId)) throw invalidCommand;
    final canonical = _canonicalJson(body);
    final digest = await Sha256().hash(
      utf8.encode('${action.name}:$canonical'),
    );
    final fingerprint = base64Encode(digest.bytes);
    final input = jsonObject(jsonDecode(canonical));
    return serialize(
      () => database.transaction(() async {
        final setup = await database.installation();
        final session = await authenticate();
        if (setup == null || session == null) {
          throw const PosApiError(
            403,
            'SIGN_IN_REQUIRED',
            'Enroll on this register.',
          );
        }
        final actor = session.actor;
        final profileId = session.profileId ?? setup.profileId;
        final prior = await database.savedCommand(commandId);
        if (prior != null) {
          if (prior.operatorId != actor.id ||
              (prior.profileId ?? setup.profileId) != profileId ||
              prior.fingerprint != fingerprint) {
            throw const PosApiError(
              409,
              'IDEMPOTENCY_CONFLICT',
              'This command ID belongs to a different request.',
            );
          }
          final result = jsonObject(jsonDecode(prior.result));
          if (result['local_transactions_reset'] == true) {
            throw const PosApiError(410, 'local_transactions_reset', 'The owner cleared local transactions. Refresh this till.');
          }
          return result;
        }
        final time = _now();
        final snapshot = await database.readSnapshot(profileId);
        if (snapshot == null) {
          throw const PosApiError(
            409,
            'SYNC_REQUIRED',
            'Load the POS profile.',
          );
        }
        final context = jsonObject(snapshot['context']);
        final permissions = await database.operatorPermissions(profileId, actor.id);
        snapshot['context'] = {
          ...context,
          'operator': { 'id': actor.id, 'name': actor.displayName, 'role': actor.role, 'permissions': permissions },
        };
        final actionPermission = switch (action) {
          RegisterAction.openDay => 'allow_start_working_day',
          RegisterAction.closeDay => 'allow_close_working_day',
          RegisterAction.openShift => 'allow_start_cashier_shift',
          RegisterAction.closeShift => 'allow_close_cashier_shift',
          RegisterAction.checkout => 'allow_process_payment',
          RegisterAction.discard => 'allow_void_bill',
          _ => null,
        };
        if (actionPermission != null) requireUserAction(jsonObject(snapshot['context']), actor.role, actionPermission);
        final actorContext = {...jsonObject(snapshot['context']), 'station_name': session.stationName};

        if (context['read_only'] == true &&
            !const [
              RegisterAction.closeDay,
              RegisterAction.closeShift,
              RegisterAction.discard,
            ].contains(action)) {
          throw const PosApiError(
            402,
            'READ_ONLY',
            'The profile is read only.',
          );
        }
        final store = await database.storeOperatingState();
        if (store == null && context['store_authority_required'] == true) {
          throw const PosApiError(
            409,
            'STORE_REGISTER_REQUIRED',
            'Use the designated store register.',
          );
        }
        if (store != null && store.phase != 'active') {
          throw const PosApiError(
            409,
            'STORE_AUTHORITY_PENDING',
            'Finish assigning or releasing the store register.',
          );
        }
        final operating = store == null
            ? null
            : RegisterOperating(
                database,
                store,
                snapshot,
                actor,
                time,
                await database.readStoreActivity(store),
              );
        final result = switch (action) {
          RegisterAction.serviceTiming => operating == null
              ? throw invalidCommand
              : await changeRegisterServiceTiming(database, profileId, commandId, operating, input, time),
          RegisterAction.requestTableBills => await _requestTableBills(
            commandId, profileId, actor, snapshot, actorContext, input, time, operating,
          ),
          RegisterAction.reopenSale => await reopenStoreOrder(
            database, operating, snapshot, actor, input, commandId, time,
          ),
          RegisterAction.reverseSale => await recordRegisterReversal(
            database: database,
            id: commandId,
            profileId: profileId,
            actor: actor,
            context: actorContext,
            input: input,
            time: time,
            store: operating,
          ),
          RegisterAction.hold ||
          RegisterAction.discard ||
          RegisterAction.checkout => await _billAction(
            action,
            commandId,
            profileId,
            actor,
            snapshot,
            actorContext,
            input,
            time,
            operating,
          ),
          _ =>
            await (operating ??
                    (throw const PosApiError(
                      409,
                      'STORE_OPERATIONS_DISABLED',
                      'Enable offline operations on the store register.',
                    )))
                .apply(action, commandId, input),
        };
        if (consumeLocalCart && action.consumesCart) {
          await database.finishCartCommand(
            actor.id,
            profileId,
            billId: action == RegisterAction.discard
                ? input['bill_id'] as String
                : null,
            nextTableId: action.nextTableId(input),
            reopenedBill: action.reopenedBill(input),
            mergedBill: result['merged_bill'] is Map
                ? HeldBill.fromJson(jsonObject(result['merged_bill']))
                : null,
          );
        }
        if (consumeLocalCart && action == RegisterAction.requestTableBills) {
          await database.refreshRequestedCartDraft(
            actor.id, profileId,
            jsonRows(result['requested_bills']).map(HeldBill.fromJson).toList(),
          );
        }
        await database
            .into(database.registerCommands)
            .insert(
              RegisterCommandsCompanion.insert(
                id: commandId,
                operatorId: actor.id,
                profileId: Value(profileId),
                fingerprint: fingerprint,
                result: jsonEncode(result),
                createdAt: time.toUtc(),
              ),
            );
        if (TelegramCloseEvent.forAction(action) case final event? when notifyLocally) {
          await TelegramNotifications(database).enqueue(
            profileId: profileId,
            commandId: commandId,
            event: event,
            context: actorContext,
            result: result,
          );
        }
        return result;
      }),
    );
  }

  Future<Json> _billAction(
    RegisterAction action,
    String commandId,
    String profileId,
    RegisterActor actor,
    Json snapshot,
    Json context,
    Json input,
    DateTime time,
    RegisterOperating? operating,
  ) async {
    final existingId = input['bill_id'];
    final revision = input['bill_revision'];
    if (existingId != null &&
        (existingId is! String || !_validId(existingId) || revision is! int)) {
      throw invalidCommand;
    }
    if (existingId == null && revision != null) throw invalidCommand;
    final held = existingId == null
        ? null
        : await database.heldBill(profileId, existingId as String);
    if (existingId != null && (held == null || held.revision != revision)) {
      throw const PosApiError(409, 'BILL_CHANGED', 'Reload the held bill.');
    }
    if (held != null) {
      final saved = jsonObjectFromString(held.payload);
      if (saved['hosted_revision'] != null) {
        final scope = registerOperatingContext(context, time);
        // A hosted carryover can be settled by the active shift. _saveBill
        // still validates the command's expected context against that shift.
        if (held.workingDayId != scope['working_day_id']) {
          throw const FormatException('SALE_CONTEXT_CHANGED');
        }
      }
    }
    final id = held?.id ?? commandId;
    final onlinePending = [
      ...jsonRows(input['quote']),
      if (held != null) ...jsonRows(jsonObjectFromString(held.payload)['lines']),
    ].any((line) => line['online_order'] is Map && line['status'] != 'submitted');
    if (onlinePending && (input['split_parts'] != null || input['table_split'] != null ||
        input['restore_split'] == true || input['merge_target_id'] != null || action == RegisterAction.checkout)) {
      throw const FormatException('Submit the online order before splitting, merging, or paying this bill.');
    }
    if (input['split_parts'] != null || input['restore_split'] == true ||
        input['table_split'] != null) {
      if (action != RegisterAction.hold || held == null) throw invalidCommand;
      return _splitBill(commandId, actor, snapshot, context, held, input, time, operating);
    }
    if (input['merge_target_id'] != null) {
      if (action != RegisterAction.hold || input['submit_order'] != true) {
        throw invalidCommand;
      }
      return _mergeBill(commandId, profileId, actor, snapshot, context, held,
          input, time, operating);
    }
    final moving = input['move_table'] == true;
    if (moving &&
        (action != RegisterAction.hold ||
            input['submit_order'] != true ||
            input['table_id'] == null ||
            input['table_id'] == held?.tableId)) {
      throw invalidCommand;
    }
    if (moving) _requireTableChanges(context);
    if (action == RegisterAction.hold && input['cancel_print_bill'] == true) {
      if (held == null) throw invalidCommand;
      final saved = jsonObject(jsonDecode(held.payload));
      if (saved['status'] != 'bill_requested') throw invalidCommand;
      requireUserAction(context, actor.role, 'allow_cancel_print_bill');
      final rawReason = input['reason'];
      if (rawReason != null &&
          (rawReason is! String ||
              rawReason.trim().isEmpty ||
              rawReason.trim().length > 500)) {
        throw invalidCommand;
      }
      final reason = (rawReason as String?)?.trim();
      await database.holdBill(
        id: id,
        profileId: profileId,
        tableId: held.tableId,
        workingDayId: held.workingDayId,
        revision: held.revision,
        allowOccupiedTable: true,
        payload: {
          ...saved,
          'status': 'submitted',
          'table_status': 'occupied',
          if (saved['hosted_revision'] case final int revision) 'hosted_revision': revision + 1,
          'cancel_print_reason': ?reason,
        },
      );
      if (operating != null) {
        await operating.cancelPrintBill(commandId, id, {'reason': ?reason});
      } else {
        await database.queueSubmittedOrder(
          commandId: commandId,
          saleId: id,
          profileId: profileId,
          operatorId: actor.id,
          payload: {
            'cancel_print_bill': true,
            'hosted_revision': ?saved['hosted_revision'],
            'revision': held.revision,
            'reason': ?reason,
          },
        );
      }
      return {'bill_id': id};
    }
    final saved = held == null ? null : jsonObjectFromString(held.payload);
    if (saved?['status'] == 'bill_requested' &&
        action != RegisterAction.checkout &&
        action != RegisterAction.discard &&
        !moving) {
      throw const PosApiError(409, 'BILL_REQUESTED', 'Cancel Print Bill before editing this bill.');
    }
    if (action == RegisterAction.discard) {
      if (held == null || saved == null) throw invalidCommand;
      final reason = input['reason'];
      if (reason is! String ||
          reason.trim().isEmpty ||
          reason.trim().length > 500) {
        throw const FormatException('REASON_REQUIRED');
      }
      final text = reason.trim();
      final previousStatus = saved['status'];
      final operatingContext = registerOperatingContext(context, time);
      await database.recordDiscardedBill(
        commandId: commandId,
        bill: held,
        operatorName: actor.displayName,
        time: time,
        operating: operatingContext,
        payload: {
          ...saved,
          'status': 'void',
          'reason': text,
          'voided_from_status': ?previousStatus,
        },
      );
      if (const ['submitted', 'bill_requested'].contains(previousStatus) ||
          saved['hosted_revision'] != null ||
          saved['store_booking_draft'] == true) {
        final cancellation = {
          'reason': text,
          'hosted_revision': ?saved['hosted_revision'],
          'expected_context': operatingContext,
        };
        if (operating != null) {
          await operating.cancelSale(commandId, id, cancellation);
        } else {
          await database.queueSubmittedOrder(
            commandId: commandId,
            saleId: id,
            profileId: profileId,
            operatorId: actor.id,
            payload: cancellation,
            cancel: true,
          );
        }
      }
    } else {
      await _saveBill(
        action,
        commandId,
        id,
        profileId,
        actor,
        snapshot,
        context,
        held,
        input,
        time,
        operating,
      );
    }
    final setup = await database.installation();
    if (setup != null) {
      await OnlineOrderStore(database).recordBill(
        business: setup.businessId, billId: id,
        lines: jsonRows(input['quote']),
        submit: input['submit_order'] == true || action == RegisterAction.checkout,
        discard: action == RegisterAction.discard,
        previouslySubmitted: {
          for (final line in jsonRows(saved?['lines']))
            if (line['status'] == 'submitted' && line['online_order'] is Map)
              line['online_order']['id'] as String,
        },
      );
    }
    if (action == RegisterAction.checkout) {
      final sale = await database.originalSale(profileId, id);
      return {'bill_id': id, if (sale != null) 'sale': sale.toJson()};
    }
    if (action == RegisterAction.hold && input['table_status'] == 'bill_requested') {
      final bill = await database.heldBill(profileId, id);
      return {'bill_id': id, 'requested_bills': [if (bill != null) bill.toJson()]};
    }
    return {'bill_id': id};
  }

  void _requireTableChanges(Json context) {
    if ((context['capabilities'] as Map?)?['table_bill_changes'] != true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
  }

  Future<Json> _splitBill(
    String commandId,
    RegisterActor actor,
    Json snapshot,
    Json context,
    HeldBill current,
    Json input,
    DateTime time,
    RegisterOperating? operating,
  ) async {
    if ((context['capabilities'] as Map?)?['split_bill'] != true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    final requestBill = input['request_bill'] == true;
    if (requestBill &&
        (context['capabilities'] as Map?)?['bill_request_lock'] != true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    if (requestBill && input['restore_split'] == true) throw invalidCommand;
    final activity = registerOperatingContext(context, time);
    if (_canonicalJson(activity) != _canonicalJson(input['expected_context']) ||
        current.workingDayId != activity['working_day_id']) {
      throw const FormatException('SALE_CONTEXT_CHANGED');
    }
    final config = jsonObject(jsonObject(context['profile'])['config']);
    if (config['working_day_enabled'] == true && activity['working_day_id'] == null) {
      throw const FormatException('WORKING_DAY_REQUIRED');
    }
    if (config['cashier_shift_enabled'] == true && activity['shift_id'] == null) {
      throw const FormatException('CASHIER_SHIFT_REQUIRED');
    }
    final saved = jsonObjectFromString(current.payload);
    if (saved['status'] != 'submitted') {
      throw const FormatException('SPLIT_SUBMIT_REQUIRED');
    }
    var root = current;
    String? activeBillId;
    late Json payload;
    if (input['table_split'] case final Map layout) {
      if ((context['capabilities'] as Map?)?['table_bill_split'] != true) {
        throw const FormatException('SERVER_UPGRADE_REQUIRED');
      }
      final savedTable = await _saveTableSplit(
        commandId, actor, current, saved, jsonObject(layout), activity, time, context,
      );
      payload = savedTable.payload;
      activeBillId = savedTable.activeBillId;
    } else if (input['restore_split'] == true) {
      final id = saved['split_root_id'];
      if (id is! String) throw const FormatException('BILL_CHANGED');
      final original = await database.heldBill(current.profileId, id);
      if (original == null) throw const FormatException('SPLIT_RESTORE_CHANGED');
      root = original;
      final rootData = jsonObjectFromString(root.payload);
      final manifest = jsonRows(rootData['split_manifest']);
      final snapshot = jsonObject(rootData['split_original'] ?? {});
      if (manifest.length < 2 || snapshot.isEmpty) {
        throw const FormatException('SPLIT_RESTORE_CHANGED');
      }
      final siblings = <HeldBill>[];
      for (final part in manifest) {
        final bill = await database.heldBill(current.profileId, part['id'] as String);
        if (bill == null || bill.revision != part['revision']) {
          throw const FormatException('SPLIT_RESTORE_CHANGED');
        }
        if (bill.id != root.id) siblings.add(bill);
      }
      await database.holdBill(
        id: root.id, profileId: root.profileId, tableId: root.tableId,
        workingDayId: root.workingDayId, revision: root.revision,
        allowOccupiedTable: true, payload: {
          ...snapshot,
          'lines': restoreRegisterServiceTimings(snapshot, [
            rootData,
            for (final sibling in siblings) jsonObjectFromString(sibling.payload),
          ]),
          if (rootData['hosted_revision'] case final int revision) 'hosted_revision': revision + 1,
        },
      );
      for (final (index, bill) in siblings.indexed) {
        await database.recordDiscardedBill(
          commandId: '${commandId}_${index + 1}',
          bill: bill,
          operatorName: actor.displayName,
          time: time,
          operating: activity,
          payload: {
            ...jsonObjectFromString(bill.payload),
            'status': 'void',
            'reason': 'Merged back into ${root.id}',
            'merged_into_bill_id': root.id,
            'merged_into_document_number': ?rootData['document_number'],
          },
        );
      }
      payload = {'restore': true, 'expected_context': activity};
    } else {
      final existingGroupId = saved['split_root_id'] as String?;
      if (existingGroupId != null &&
          (context['capabilities'] as Map?)?['repeat_bill_split'] != true) {
        throw const FormatException('SERVER_UPGRADE_REQUIRED');
      }
      final inputParts = input['split_parts'];
      if (inputParts is! List || inputParts.length > maxSplitBills) {
        throw const FormatException('INVALID_SPLIT');
      }
      final quantities = [
        for (final part in inputParts)
          if (part is List && part.every((units) => units is int))
            part.cast<int>()
          else
            throw const FormatException('INVALID_SPLIT'),
      ];
      final lines = CartLine.billLines(saved);
      if (lines.any((line) => !line.submitted)) {
        throw const FormatException('SPLIT_SUBMIT_REQUIRED');
      }
      final quote = jsonObject(saved['quote_context']);
      final pricing = jsonObject(jsonObject(quote['profile'])['config']);
      final parts = priceSplitBill(lines, quantities, pricing,
        readBillDiscount(saved['bill_discount']), saved['total_minor'] as int,
        saved['guest_cover'] as int?,
      );
      final groupId = existingGroupId ?? current.id;
      final groupRoot = groupId == current.id
          ? current
          : await database.heldBill(current.profileId, groupId);
      final groupData = groupRoot == null
          ? <String, dynamic>{}
          : jsonObjectFromString(groupRoot.payload);
      final manifest = [...jsonRows(groupData['split_manifest'])];
      final ids = [current.id, for (var i = 1; i < parts.length; i++) const Uuid().v4()];
      var nextIndex = 1;
      if (existingGroupId == null) {
        manifest.add({'id': current.id, 'revision': current.revision + 1});
      } else if (groupRoot != null) {
        final entry = manifest.where((part) => part['id'] == current.id).firstOrNull;
        if (entry == null) throw const FormatException('BILL_CHANGED');
        // Preserve the revision mismatch for bills edited since the original split.
        if (entry['revision'] == current.revision) {
          entry['revision'] = current.revision + 1;
        }
        nextIndex = manifest.length;
      } else {
        nextIndex = await database.nextHeldSplitIndex(current.profileId, groupId);
      }
      manifest.addAll(ids.skip(1).map((id) => {'id': id, 'revision': 1}));
      final originalSnapshot = groupData['split_original'] ?? saved;
      final partData = {...saved}
        ..remove('document_claim')
        ..remove('document_number')
        ..remove('split_manifest')
        ..remove('split_original');
      if (groupRoot != null && groupRoot.id != current.id) {
        await database.updateHeldSplitManifest(groupRoot, manifest);
      }
      for (final (index, part) in parts.indexed) {
        final document = index == 0
            ? {'document_number': ?saved['document_number'], 'document_claim': ?saved['document_claim']}
            : <String, dynamic>{};
        await database.holdBill(
          id: ids[index], profileId: root.profileId, tableId: root.tableId,
          workingDayId: root.workingDayId, revision: index == 0 ? root.revision : null,
          allowOccupiedTable: true,
          payload: {
            ...partData,
            ...document,
            if (saved['hosted_revision'] case final int revision) 'hosted_revision': index == 0 ? revision + 1 : 1,
            'split_root_id': groupId,
            'split_index': index == 0
                ? (saved['split_index'] as int? ?? 0)
                : nextIndex + index - 1,
            if (index == 0 && current.id == groupId) ...{
              'split_manifest': manifest,
              'split_original': originalSnapshot,
            },
            if (index != 0 && root.tableId != null) 'additional_table_bill': true,
            'guest_cover': part.guests,
            'bill_discount': billDiscountJson(part.discount),
            'bill_discount_amount_minor': part.billDiscount,
            'bill_totals': part.totals.amounts,
            'total_minor': part.totals.total,
            'quote_context': splitBillQuote(quote, part.totals.rounding),
            'lines': part.lines.map((line) => line.heldSnapshot).toList(),
            'voided_lines': index == 0 ? saved['voided_lines'] : [],
          },
        );
      }
      payload = {
        'expected_context': activity,
        'split_root_id': ?existingGroupId,
        'expected_total_minor': saved['total_minor'],
        'line_keys': lines.map((line) => line.order['line_key']).toList(),
        'parts': [
          for (final (index, id) in ids.indexed)
            {'id': id, 'quantities': quantities[index], 'total_minor': parts[index].totals.total},
        ],
      };
    }
    if (operating == null) {
      await database.queueSubmittedOrder(
        commandId: commandId, saleId: root.id, profileId: root.profileId,
        operatorId: actor.id, payload: {'split_operation': payload},
      );
    } else {
      await operating.splitBill(commandId, root.id, payload);
    }
    var requested = <HeldBill>[];
    if (requestBill) {
      final tableParts = payload['table_split'];
      final parts = tableParts is Map
          ? jsonRows(tableParts['parts']).where((part) => (part['items'] as List).isNotEmpty)
          : jsonRows(payload['parts']);
      final bills = <HeldBill>[];
      for (final part in parts) {
        final held = await database.heldBill(root.profileId, part['id'] as String);
        if (held == null) throw const FormatException('BILL_CHANGED');
        bills.add(held);
      }
      requested = await _requestHeldBills(commandId, actor, snapshot, context, bills, time, operating, input['requested_template_name'] as String?);
    }
    final bill = (await database.heldBill(root.profileId, activeBillId ?? root.id))!;
    return {'bill_id': bill.id, 'merged_bill': bill.toJson(),
      if (requestBill) 'requested_bills': requested.map((bill) => bill.toJson()).toList()};
  }

  Future<Json> _requestTableBills(
    String commandId, String profileId, RegisterActor actor, Json snapshot,
    Json context, Json input, DateTime time, RegisterOperating? operating,
  ) async {
    if ((context['capabilities'] as Map?)?['bill_request_lock'] != true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    if (_canonicalJson(input['expected_context']) !=
        _canonicalJson(registerOperatingContext(context, time))) {
      throw const FormatException('SALE_CONTEXT_CHANGED');
    }
    final tableId = input['table_id'];
    final references = jsonRows(input['bills']);
    if (tableId is! String || !_validId(tableId) || references.isEmpty) {
      throw invalidCommand;
    }
    final ids = <String>{};
    final bills = <HeldBill>[];
    for (final reference in references) {
      final id = reference['id'];
      if (id is! String || !ids.add(id)) throw invalidCommand;
      final bill = await database.heldBill(profileId, id);
      if (bill == null || bill.tableId != tableId) {
        throw const FormatException('BILL_CHANGED');
      }
      final data = jsonObjectFromString(bill.payload);
      if (data['status'] != 'submitted') continue;
      if (bill.revision != reference['revision'] || !CartLine.billItemsSubmitted(data)) {
        throw const FormatException('BILL_CHANGED');
      }
      bills.add(bill);
    }
    final requested = await _requestHeldBills(
      commandId, actor, snapshot, context, bills, time, operating,
      input['requested_template_name'] as String?,
    );
    return {'requested_bills': requested.map((bill) => bill.toJson()).toList()};
  }

  Future<List<HeldBill>> _requestHeldBills(
    String commandId, RegisterActor actor, Json snapshot, Json context,
    List<HeldBill> bills, DateTime time, RegisterOperating? operating,
    String? templateName,
  ) async {
    final requested = <HeldBill>[];
    for (final (index, held) in bills.indexed) {
      final data = jsonObjectFromString(held.payload);
      final quote = jsonObject(data['quote_context']);
      final pricing = jsonObject(jsonObject(quote['profile'])['config']);
      final business = jsonObject(quote['business']);
      await _saveBill(
        RegisterAction.hold, '${commandId}_print_${index + 1}', held.id,
        held.profileId, actor, snapshot, context, held, {
          'table_status': 'bill_requested',
          'requested_template_name': ?templateName,
          'submit_order': true,
          'table_id': held.tableId,
          'guest_cover': data['guest_cover'],
          'customer_id': data['customer_id'],
          if (data['posting_date'] != null) 'posting_date': data['posting_date'],
          'currency': data['currency'],
          'exchange_rate': business['secondary_exchange_rate'].toString(),
          'total_minor': data['total_minor'],
          'quote': CartLine.billLines(data).map((line) => line.quote(pricing)).toList(),
          if ((context['capabilities'] as Map?)?['cart_line_edits'] == true)
            'cart_line_edits_version': 1,
          'expected_context': registerOperatingContext(context, time),
        }, time, operating, queueParentCommandId: commandId,
      );
      requested.add((await database.heldBill(held.profileId, held.id))!);
    }
    return requested;
  }

  Future<({Json payload, String activeBillId})> _saveTableSplit(
    String commandId,
    RegisterActor actor,
    HeldBill current,
    Json saved,
    Json layout,
    Json activity,
    DateTime time,
    Json context,
  ) async {
    final references = jsonRows(layout['bills']);
    if (current.tableId == null || references.length < 2 ||
        references.length > maxSplitBills || references.first['id'] != current.id) {
      throw const FormatException('INVALID_SPLIT');
    }
    final bills = <HeldBill>[];
    final snapshots = <Json>[];
    final seen = <String>{};
    for (final reference in references) {
      final id = reference['id'];
      if (id is! String || !_validId(id) || !seen.add(id)) throw invalidCommand;
      final bill = id == current.id ? current : await database.heldBill(current.profileId, id);
      if (bill == null || bill.revision != reference['revision'] ||
          bill.tableId != current.tableId || bill.workingDayId != current.workingDayId) {
        throw const FormatException('BILL_CHANGED');
      }
      final data = id == current.id ? saved : jsonObjectFromString(bill.payload);
      if (data['status'] != 'submitted' || !CartLine.billItemsSubmitted(data)) {
        throw const FormatException('SPLIT_SUBMIT_REQUIRED');
      }
      if (!compatibleTableSplitBills(saved, data)) {
        throw const FormatException('SPLIT_TAX_MISMATCH');
      }
      bills.add(bill);
      snapshots.add(data);
    }
    final inputParts = layout['parts'];
    if (inputParts is! List || inputParts.length < bills.length || inputParts.length > maxSplitBills) {
      throw const FormatException('INVALID_SPLIT');
    }
    final quantities = [
      for (final row in inputParts)
        if (row is List && row.every((units) => units is int))
          row.cast<int>()
        else
          throw const FormatException('INVALID_SPLIT'),
    ];
    final sources = snapshots.map(tableSplitSource).toList();
    if (!quantities.first.any((units) => units > 0)) {
      throw const FormatException('SPLIT_ORIGINAL_EMPTY');
    }
    final seed = const Uuid().v4();
    final priced = priceTableSplit(sources, quantities, seed);
    if (priced.any((part) => (part?.lines.length ?? 0) > 60)) {
      throw const FormatException('SPLIT_LINE_LIMIT');
    }
    final parts = <Json>[];
    String? activeBillId;
    for (final (index, part) in priced.indexed) {
      final bill = index < bills.length ? bills[index] : null;
      if (part == null && bill == null) continue;
      final id = bill?.id ?? const Uuid().v4();
      if (part != null) activeBillId ??= id;
      parts.add({
        'id': id,
        'total_minor': part?.totals.total ?? 0,
        'items': [
          for (final (column, units) in quantities[index].indexed)
            if (units > 0) [column, units],
        ],
      });
      if (part == null) {
        await database.recordDiscardedBill(
          commandId: '${commandId}_${index + 1}',
          bill: bill!,
          operatorName: actor.displayName,
          time: time,
          operating: activity,
          payload: {
            ...snapshots[index],
            'status': 'void',
            'reason': 'Merged in table split',
          },
        );
        continue;
      }
      if (bill != null && tableSplitUnchanged(index, quantities[index], sources)) continue;
      final metadata = bill == null
          ? ({...saved}
              ..remove('split_root_id')
              ..remove('document_claim')
              ..remove('document_number')
              ..remove('split_index')
              ..remove('split_manifest')
              ..remove('split_original')
              ..remove('voided_lines')
              ..['additional_table_bill'] = true)
          : snapshots[index];
      await database.holdBill(
        id: id,
        profileId: current.profileId,
        tableId: current.tableId,
        workingDayId: current.workingDayId,
        revision: bill?.revision,
        allowOccupiedTable: true,
        payload: {
          ...metadata,
          if (metadata['hosted_revision'] case final int revision) 'hosted_revision': bill == null ? 1 : revision + 1,
          'guest_cover': part.guests,
          'bill_discount': billDiscountJson(part.discount),
          'bill_discount_amount_minor': part.billDiscount,
          'bill_totals': part.totals.amounts,
          'total_minor': part.totals.total,
          'quote_context': splitBillQuote(jsonObject(metadata['quote_context']), part.totals.rounding),
          'lines': part.lines.map((line) => line.heldSnapshot).toList(),
        },
      );
    }
    final payload = {
      'expected_context': activity,
      'table_split': {
        'seed': seed,
        'sources': [
          for (final (index, bill) in bills.indexed)
            {
              'id': bill.id,
              'total_minor': sources[index].total,
              'line_keys': sources[index].lines.map((line) => line.order['line_key']).toList(),
            },
        ],
        'parts': parts,
      },
    };
    return (payload: payload, activeBillId: activeBillId!);
  }

  Future<Json> _mergeBill(
    String commandId,
    String profileId,
    RegisterActor actor,
    Json snapshot,
    Json context,
    HeldBill? source,
    Json input,
    DateTime time,
    RegisterOperating? operating,
  ) async {
    _requireTableChanges(context);
    if (source == null) throw const FormatException('MERGE_SUBMIT_REQUIRED');
    final targetId = input['merge_target_id'];
    if (targetId is! String || !_validId(targetId)) {
      throw invalidCommand;
    }
    if (targetId == source.id) throw const FormatException('MERGE_SAME_BILL');
    final target = await database.heldBill(profileId, targetId);
    if (target == null ||
        target.revision != input['merge_target_revision'] ||
        target.tableId == null ||
        target.tableId != input['merge_table_id']) {
      throw const FormatException('BILL_CHANGED');
    }
    final sourceData = jsonObjectFromString(source.payload);
    final targetData = jsonObjectFromString(target.payload);
    if (!CartLine.billItemsSubmitted(sourceData) ||
        !CartLine.billItemsSubmitted(targetData)) {
      throw const FormatException('MERGE_SUBMIT_REQUIRED');
    }
    if (sourceData['status'] == 'bill_requested' ||
        targetData['status'] == 'bill_requested') {
      requireUserAction(context, actor.role, 'allow_cancel_print_bill');
    }
    final activity = registerOperatingContext(context, time);
    if (source.workingDayId != null &&
        source.workingDayId != activity['working_day_id']) {
      throw const FormatException('BILL_WORKING_DAY_CHANGED');
    }
    if (input['currency'] != targetData['currency']) {
      throw const FormatException('CURRENCY_CHANGED');
    }
    final sourceRows = jsonRows(input['quote']);
    if (sourceRows.isEmpty) throw const FormatException('EMPTY_CART');
    final savedSourceLines = CartLine.billLines(sourceData);
    final submittedKeys = savedSourceLines
        .map((line) => line.order['line_key'])
        .toSet();
    if (sourceRows.any(
      (row) =>
          row['status'] != 'submitted' ||
          !submittedKeys.contains(row['line_key']),
    )) {
      throw const FormatException('MERGE_SUBMIT_REQUIRED');
    }
    final targetLines = CartLine.billLines(targetData);
    final keys = {
      for (final line in targetLines) line.order['line_key'],
      for (final row in jsonRows(targetData['voided_lines'])) row['line_key'],
    };
    final replacements = <String, String>{};
    final incoming = [
      for (final row in sourceRows)
        if (row['line_key'] case final String key when keys.contains(key))
          {
            ...row,
            'line_key': replacements.putIfAbsent(key, () => const Uuid().v4()),
          }
        else
          row,
    ];
    final sourceLines = [
      for (final line in savedSourceLines)
        line.withQuantity(
          line.quantity,
          order: {
            ...line.order,
            if (replacements[line.order['line_key']] case final String key)
              'line_key': key,
          },
        ),
    ];
    final sourceCover = input['guest_cover'];
    if (sourceCover != null && (sourceCover is! int || sourceCover < 1)) {
      throw invalidCommand;
    }
    final cover = (targetData['guest_cover'] as int? ?? 0) +
        (sourceCover as int? ?? 0);
    final notes = {
      if (targetData['note'] case final String note when note.isNotEmpty) note,
      if (input['note'] case final String note when note.isNotEmpty) note,
    };
    final quote = jsonObject(targetData['quote_context']);
    final config = withCurrentTaxSettings(
      jsonObject(jsonObject(quote['profile'])['config']),
      jsonObject(jsonObject(context['profile'])['config']),
    );
    final savedSourceDiscount = readBillDiscount(sourceData['bill_discount']);
    final sourceDiscount = input.containsKey('bill_discount')
        ? readBillDiscount(input['bill_discount'])
        : savedSourceDiscount;
    if (sourceDiscount != savedSourceDiscount) {
      requireUserAction(context, actor.role, 'allow_discount_on_bill');
    }
    var combinedDiscount = readBillDiscount(targetData['bill_discount']);
    if (sourceDiscount != null) {
      final sourceConfig = jsonObject(jsonObject(jsonObject(sourceData['quote_context'])['profile'])['config']);
      final sourcePricing = sourceData['status'] == 'bill_requested'
          ? sourceConfig
          : withCurrentTaxSettings(sourceConfig, config);
      final sourceAmount = CartLine.billTotals(
        _pricedLines(snapshot, savedSourceLines, sourceRows), sourcePricing, sourceDiscount,
      ).billDiscount;
      if (sourceAmount > 0) {
        // Keep each bill's applied discount when transferring the source.
        final targetAmount = CartLine.billTotals(targetLines, config, combinedDiscount).billDiscount;
        final combinedNote = {if (combinedDiscount != null) combinedDiscount.note, sourceDiscount.note}.join('\n');
        if (sourceAmount + targetAmount > maxPosAmount) {
          throw const FormatException('AMOUNT_LIMIT');
        }
        combinedDiscount = (
          amount: sourceAmount + targetAmount,
          bps: null,
          note: combinedNote.length > 500 ? combinedNote.substring(0, 500).trimRight() : combinedNote,
        );
      }
    }
    await _saveBill(
      RegisterAction.hold,
      commandId,
      target.id,
      profileId,
      actor,
      snapshot,
      context,
      target,
      {
        'table_id': target.tableId,
        'guest_cover': cover == 0 ? null : cover,
        'customer_id': targetData['customer_id'],
        if (targetData['posting_date'] != null)
          'posting_date': targetData['posting_date'],
        'note': notes.isEmpty ? null : notes.join('\n'),
        if (input.containsKey('bill_discount') || combinedDiscount != null)
          'bill_discount': billDiscountJson(combinedDiscount),
        'quote': [...targetLines.map((line) => line.quote(config)), ...incoming],
        'table_status': 'occupied',
        'submit_order': true,
        'expected_context': input['expected_context'],
        'cart_line_edits_version': input['cart_line_edits_version'],
      },
      time,
      operating,
      merge: (
        lines: sourceLines,
        sourceId: source.id,
        rounding: (config['split_rounding_minor'] as int? ?? 0) +
            (jsonObject(jsonObject(jsonObject(sourceData['quote_context'])['profile'])['config'])['split_rounding_minor'] as int? ?? 0),
        keys: {
          for (final row in sourceRows)
            if (row['line_key'] case final String key)
              (replacements[key] ?? key): key,
        },
      ),
    );
    await database.recordDiscardedBill(
      commandId: commandId,
      bill: source,
      operatorName: actor.displayName,
      time: time,
      operating: activity,
      payload: {
        ...sourceData,
        'status': 'void',
        'reason': 'Merge bill into ${target.id}',
        'merged_into_bill_id': target.id,
        'merged_into_document_number': ?targetData['document_number'],
      },
    );
    final merged = (await database.heldBill(profileId, target.id))!;
    return {'bill_id': target.id, 'merged_bill': merged.toJson()};
  }

  Future<void> _saveBill(
    RegisterAction action,
    String commandId,
    String id,
    String profileId,
    RegisterActor actor,
    Json snapshot,
    Json context,
    HeldBill? held,
    Json input,
    DateTime time,
    RegisterOperating? store, {
    String? queueParentCommandId,
    ({List<CartLine> lines, String? sourceId, Map<String, String> keys, int rounding})? merge,
  }) async {
    final activeConfig = jsonObject(jsonObject(context['profile'])['config']);
    final operating = registerOperatingContext(context, time);
    final workingDay = operating['working_day_id'] as String?;
    if (activeConfig['working_day_enabled'] == true && workingDay == null) {
      throw const PosApiError(
        409,
        'WORKING_DAY_REQUIRED',
        'Open the working day.',
      );
    }
    if (activeConfig['cashier_shift_enabled'] == true &&
        operating['shift_id'] == null) {
      throw const PosApiError(
        409,
        'CASHIER_SHIFT_REQUIRED',
        'Open a cashier shift.',
      );
    }
    if (_canonicalJson(operating) != _canonicalJson(input['expected_context'])) {
      throw const PosApiError(
        409,
        'SALE_CONTEXT_CHANGED',
        'The working day or shift changed.',
      );
    }
    final saved = held == null ? null : jsonObject(jsonDecode(held.payload));
    final oldBillDiscount = readBillDiscount(saved?['bill_discount']);
    final saleTypes = ProfileSaleTypes(context);
    final saleTypeFields = saleTypes.forBill(input, saved);
    final billDiscount = input.containsKey('bill_discount')
        ? readBillDiscount(input['bill_discount'])
        : oldBillDiscount;
    final sendsBillDiscount = input.containsKey('bill_discount') || oldBillDiscount != null;
    if (sendsBillDiscount && (context['capabilities'] as Map?)?['bill_discount'] != true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    if (billDiscount != oldBillDiscount) {
      requireUserAction(context, actor.role, 'allow_discount_on_bill');
    }
    final savedDay = held?.workingDayId;
    if (savedDay != null && savedDay != workingDay) {
      final savedOperating = saved?['operating_context'] as Map?;
      // A new day record can replace one that was removed from the server.
      // An explicit submit can recover a local table bill for the same date.
      final canRecoverLocalBill =
          action == RegisterAction.hold &&
          input['submit_order'] == true &&
          held?.tableId != null &&
          workingDay != null &&
          savedOperating?['working_day_id'] == savedDay &&
          savedOperating?['business_date'] == operating['business_date'] &&
          !jsonRows(snapshot['tables']).any(
            (table) =>
                table['open_sale_id'] == id ||
                jsonRows(
                  table['submitted_sales'],
                ).any((sale) => sale['id'] == id),
          );
      if (!canRecoverLocalBill) {
        throw const PosApiError(
          409,
          'BILL_WORKING_DAY_CHANGED',
          'This bill belongs to a different working day.',
        );
      }
    }
    final rawNote = input.containsKey('note') ? input['note'] : saved?['note'];
    if (rawNote != null && (rawNote is! String || rawNote.trim().length > 500)) {
      throw const FormatException('cart_note_too_long');
    }
    final text = (rawNote as String?)?.trim();
    final note = text == null || text.isEmpty ? null : text;
    final postingOverride =
        input['posting_date'] ??
        (activeConfig['cashier_shift_enabled'] != true
            ? (saved?['posting_date'])
            : null);
    final postingDate = resolveBillPostingDate(
      postingOverride,
      activeConfig,
      operating['business_date'] as String,
    );
    final savedQuote = saved == null
        ? {
            'profile': context['profile'],
            'business': context['business'],
            'payment_types': context['payment_types'],
          }
        : jsonObject(saved['quote_context']);
    final quoteProfile = jsonObject(savedQuote['profile']);
    final pricing = saved?['status'] == 'bill_requested' && merge == null
        ? jsonObject(quoteProfile['config'])
        : withCurrentTaxSettings(jsonObject(quoteProfile['config']), activeConfig);
    final config = merge == null
        ? pricing
        : {...pricing, 'split_rounding_minor': merge.rounding};
    if (input['tax_rule_id'] case final Object ruleId) {
      if (ruleId != defaultTaxRule(config)?['id']) {
        requireUserAction(context, actor.role, 'allow_change_tax_rule');
      }
      if (saved?['status'] == 'bill_requested' &&
          ruleId != defaultTaxRule(config)?['id']) {
        throw invalidCommand;
      }
      if (saved?['status'] != 'bill_requested') {
        final rule = jsonRows(activeConfig['tax_rules'])
            .where((rule) => rule['id'] == ruleId).firstOrNull;
        if (rule == null) throw invalidCommand;
        config['sale_tax_rule'] = rule;
      }
    }
    final quoteContext = {
      ...savedQuote,
      'payment_types': context['payment_types'] ?? savedQuote['payment_types'],
      'profile': {...quoteProfile, 'config': config},
    };
    final business = jsonObject(quoteContext['business']);
    final currency = business['currency'] as String;
    final rate = business['secondary_exchange_rate'].toString();
    final tableId = input['table_id'] as String?;
    final moving = input['move_table'] == true;
    final sameHeldTable = held != null && tableId == held.tableId;
    final additionalTableBill = tableId != null &&
        ((sameHeldTable && saved?['additional_table_bill'] == true) ||
            ((held == null || moving) && input['additional_table_bill'] == true));
    final startNewAtTable = input['start_new_at_table'] == true;
    if ((additionalTableBill || startNewAtTable) &&
        (context['capabilities'] as Map?)?['additional_table_bills'] != true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    final allowOccupiedTable = sameHeldTable || additionalTableBill;
    final existingCounterCover = saved != null && saved['table_id'] == null && tableId == null
        ? saved['guest_cover'] : null;
    final cover = input.containsKey('guest_cover') ? input['guest_cover'] : existingCounterCover;
    if ((postingOverride != null || (tableId == null && cover != null)) &&
        (context['capabilities'] as Map?)?['bill_information'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to save bill dates and counter guest cover.',
      );
    }
    if (cover != null &&
        (cover is! int ||
            cover < 1 ||
            cover > 1000 ||
            (tableId == null && activeConfig['prompt_guest_cover'] != true && cover != existingCounterCover))) {
      throw const FormatException('INVALID_GUEST_COVER');
    }
    final tableStatus = input['table_status'] ?? 'hold';
    if (!const ['hold', 'occupied', 'bill_requested'].contains(tableStatus) ||
        (tableStatus != 'hold' && action != RegisterAction.hold)) {
      throw invalidCommand;
    }
    final submit = input['submit_order'] == true;
    if (startNewAtTable && (!submit || tableId == null)) throw invalidCommand;
    if (submit &&
        (action != RegisterAction.hold || !const ['occupied', 'bill_requested'].contains(tableStatus))) {
      throw invalidCommand;
    }
    final submitted = submit || const ['submitted','bill_requested'].contains(saved?['status']);
    final requested = tableStatus == 'bill_requested';
    final table = jsonRows(snapshot['tables'])
        .where((row) => row['id'] == tableId)
        .firstOrNull;
    final tableMode = activeConfig['table_mode'];
    final requiresTable = saleTypes.requiresTableForBill(
      saleTypeFields['sale_type'],
      tableMode,
    );
    if (requiresTable && tableId == null) {
      throw const FormatException('TABLE_REQUIRED');
    }
    if (tableId != null &&
        (tableMode == 'disabled' ||
            (table == null && held?.tableId != tableId))) {
      throw const PosApiError(
        409,
        'SELECTION_CHANGED',
        'This table is unavailable.',
      );
    }
    final matchesServerBill = sameHeldTable &&
        (table?['open_sale_id'] == id ||
            jsonRows(table?['submitted_sales']).any((sale) => sale['id'] == id));
    if (table?['status'] == 'occupied' &&
        !additionalTableBill &&
        !matchesServerBill) {
      throw const PosApiError(
        409,
        'TABLE_OCCUPIED',
        'This table has a server bill.',
      );
    }
    final customerId = input['customer_id'] ?? config['default_customer_id'];
    final customer = jsonRows(snapshot['customers'])
        .where((row) => row['id'] == customerId)
        .firstOrNull;
    if (customer == null && customerId != saved?['customer_id']) {
      throw const PosApiError(
        409,
        'SELECTION_CHANGED',
        'This customer is unavailable.',
      );
    }

    final quoted = jsonRows(input['quote']);
    final previous = saved == null ? <CartLine>[] : CartLine.billLines(saved);
    final pricingHistory = [...previous, ...?merge?.lines];
    final priorQuotes = pricingHistory.map((line) => line.quote(config)).toList();
    final locked = saved?['status'] == 'bill_requested' && merge == null;
    final customerChanged = customerId != saved?['customer_id'];
    var assigningAtCheckout = false;
    if (locked && customerChanged && action == RegisterAction.checkout &&
        isNamedPaymentCustomer(customer)) {
      final originalId = saved?['customer_id'];
      final original = jsonRows(snapshot['customers'])
          .where((row) => row['id'] == originalId)
          .firstOrNull;
      assigningAtCheckout = (originalId is String && originalId.startsWith('walkin_')) ||
          (original != null && !isNamedPaymentCustomer(original));
    }
    const lockedFields = [
      'line_key','product_id','portion_id','modifier_ids','quantity',
      'unit_price_minor','subtotal_minor','total_minor','tax_minor',
      'base_price_override_minor','price_change_reason','is_free','free_reason',
      'discount_minor','discount_bps','discount_note','note',
      'product_name',
    ];
    Json project(Json line, List<String> fields) => {for (final field in fields) field: line[field]};
    if (locked && (
        (!moving && tableId != held?.tableId) || cover != saved?['guest_cover'] ||
        (customerChanged && !assigningAtCheckout) || note != saved?['note'] ||
        billDiscount != oldBillDiscount ||
        postingDate != (saved?['posting_date'] ?? operating['business_date']) ||
        _canonicalJson(quoted.map((line) => project(line, lockedFields)).toList()) !=
          _canonicalJson(priorQuotes.map((line) => project(line, lockedFields)).toList()))) {
      throw const PosApiError(409, 'BILL_REQUESTED', 'Cancel Print Bill before editing this bill.');
    }
    for (final line in quoted) {
      final old = priorQuotes.where((row) => line['line_key'] != null && row['line_key'] == line['line_key']).firstOrNull;
      final sameSelection = old != null &&
          _canonicalJson(project(line, ['product_id','portion_id','modifier_ids','quantity'])) ==
          _canonicalJson(project(old, ['product_id','portion_id','modifier_ids','quantity']));
      bool changed(List<String> fields) => !sameSelection ||
          _canonicalJson(project(line, fields)) != _canonicalJson(project(old, fields));
      if (changed(['base_price_override_minor','price_change_reason']) &&
          (line['base_price_override_minor'] != null || old?['base_price_override_minor'] != null)) {
        requireUserAction(context, actor.role, 'allow_change_product_price');
      }
      if (changed(['is_free','free_reason']) && (line['is_free'] == true || old?['is_free'] == true)) {
        requireUserAction(context, actor.role, 'allow_free_item');
      }
      if (changed(['discount_minor','discount_bps','discount_note']) &&
          [line['discount_minor'],line['discount_bps'],old?['discount_minor'],old?['discount_bps']]
            .any((value) => (value as num? ?? 0) > 0)) {
        requireUserAction(context, actor.role, 'allow_discount_on_item');
      }
    }
    final savedLines = jsonRows(saved?['lines']);
    bool hasEdits(Json line) =>
        line['base_price_override_minor'] != null ||
        line['price_change_reason'] != null ||
        line['is_free'] == true ||
        line['note'] != null;
    if ((savedLines.any(hasEdits) || quoted.any(hasEdits)) &&
        (input['cart_line_edits_version'] != 1 ||
            (context['capabilities'] as Map?)?['cart_line_edits'] != true)) {
      throw const PosApiError(
        409,
        'CART_LINE_UPGRADE_REQUIRED',
        'Update the register and server to use these order line edits.',
      );
    }
    if (quoted.isEmpty &&
        !((saved?['status'] == 'submitted' ||
                (moving && locked)) &&
            (previous.any((line) => line.submitted) ||
                jsonRows(saved?['voided_lines']).isNotEmpty))) {
      throw const FormatException('EMPTY_CART');
    }
    final startsServices = submit && !moving && merge == null && registerSupportsTherapists(context);
    final lines = [
      for (final line in _pricedLines(snapshot, pricingHistory, quoted))
        line.withQuantity(
          line.quantity,
          order: {
            if (!line.submitted) 'ordered_at': time.toUtc().toIso8601String(),
            if (!line.submitted) 'ordered_by_name': actor.displayName,
            ...line.order,
            'line_key': line.order['line_key'] ?? const Uuid().v4(),
            if (!line.submitted &&
                (submit || action == RegisterAction.checkout)) ...{
              'status': 'submitted',
              'order_session': commandId,
              'ordered_at': time.toUtc().toIso8601String(),
              'ordered_by': actor.id,
              'ordered_by_name': actor.displayName,
            },
          },
        ),
    ].map((line) => startsServices && line.submitted ? startRegisterServices(line, time) : line).toList();
    if (action == RegisterAction.checkout && lines.any((line) => line.needsEmployee)) {
      throw const FormatException('EMPLOYEE_ASSIGNMENT_REQUIRED');
    }
    final activeKeys = lines.map((line) => line.order['line_key']).toSet();
    final savedVoids = jsonRows(saved?['voided_lines']);
    final knownKeys = savedVoids.map((row) => row['line_key']).toSet();
    final previousByKey = {
      for (final line in previous) line.order['line_key']: line,
    };
    final voidedLines = [...savedVoids];
    for (final change in jsonRows(input['voided_lines'])) {
      final key = change['line_key'];
      if (knownKeys.contains(key)) continue;
      final source = previousByKey[change['source_line_key']];
      final count = change['quantity'];
      final reason = change['void_reason'];
      final discount = change['discount_minor'] ?? 0;
      if (key is! String ||
          key.isEmpty ||
          activeKeys.contains(key) ||
          source == null ||
          !source.submitted ||
          source.product['id'] != change['product_id'] ||
          count is! num ||
          !validSaleQuantity(count) ||
          discount is! int ||
          reason is! String ||
          reason.trim().isEmpty ||
          reason.length > 250)
        throw invalidCommand;
      final removed = source.withQuantity(
        count,
        order: {
          ...source.order,
          'line_key': key,
          'source_line_key': change['source_line_key'],
          'status': 'void',
          'void_reason': reason.trim(),
        },
      ).withLineEdits({
        ...source.lineEdits,
        'discount_minor': discount,
        'discount_bps': change['discount_bps'],
        'discount_note': change['discount_note'],
      });
      removed.totals(config);
      voidedLines.add({...removed.heldSnapshot, 'kitchen_pending': true});
      knownKeys.add(key);
    }
    voidedLines.addAll([
      for (final old in previous)
        if (old.submitted &&
            !activeKeys.contains(old.order['line_key']) &&
            !knownKeys.contains(old.order['line_key']))
          {...old.heldSnapshot, 'status': 'void', 'kitchen_pending': true},
    ]);
    final deletions = [
      for (final row in voidedLines)
        if (row['void_reason'] != null)
          {
            for (final field in [
              'line_key',
              'source_line_key',
              'quantity',
              'discount_minor',
              'discount_bps',
              'discount_note',
              'void_reason',
            ])
              if (row[field] != null) field: row[field],
          },
    ];
    final prices = lines.map((line) => line.quote(config)).toList();
    final summary = CartLine.billTotals(lines, config, billDiscount);
    final total = summary.totals.total;
    const amountFields = [
      'unit_price_minor',
      'subtotal_minor',
      'tax_minor',
      'total_minor',
    ];
    if (merge == null && (input['currency'] != currency ||
        input['exchange_rate'] != rate ||
        input['total_minor'] != total ||
        prices.indexed.any(
          (pair) =>
              amountFields.any((key) => pair.$2[key] != quoted[pair.$1][key]) ||
              (pair.$2['discount_minor'] ?? 0) !=
                  (quoted[pair.$1]['discount_minor'] ?? 0),
        ))) {
      throw const PosApiError(
        409,
        'PRICE_CHANGED',
        'Refresh the product prices.',
      );
    }
    if (total > maxPosAmount) throw const FormatException('AMOUNT_LIMIT');
    final currentTableLabel = table?['label'];
    final tableLabel = held?.tableId == tableId
        ? (saved?['table_label'] ?? currentTableLabel)
        : currentTableLabel;
    final tableCode = held?.tableId == tableId
        ? (saved?['table_code'] ?? table?['code'])
        : table?['code'];
    final customerName = customer?['name'] ?? saved?['customer_name'];
    final tableChanges = {
      if (additionalTableBill) 'additional_table_bill': true,
      if (moving) 'move_table': true,
      if (merge != null) 'merge_bill': true,
      if ((context['capabilities'] as Map?)?['split_bill'] == true)
        'split_root_id': saved?['split_root_id'],
      if (merge?.sourceId case final String source) ...{
        'merge_source_id': source,
        if (merge!.keys.isNotEmpty) 'merge_line_keys': merge.keys,
      },
    };
    final needsNumber = action == RegisterAction.checkout ||
        (requested && activeConfig['sale_document_number_on'] != 'close_order');
    final document = (saved?['document_number'] as String?)?.trim().isNotEmpty == true
        ? <String, dynamic>{'document_number': saved!['document_number'], 'document_claim': ?saved['document_claim']}
        : needsNumber
            ? await issueDocumentNumber(database, context, 'sale', operating['business_date'] as String)
            : <String, dynamic>{};
    final draft = {
      ...saleTypeFields,
      'hosted_revision': ?saved?['hosted_revision'],
      'register_command_id': ?queueParentCommandId,
      if (config['sale_tax_rule'] is Map)
        'tax_rule_id': defaultTaxRule(config)?['id'],
      ...document,
      if (postingOverride != null) 'posting_date': postingDate,
      'table_id': tableId,
      ...tableChanges,
      'guest_cover': cover,
      'customer_id': customerId,
      if (input.containsKey('note') || note != null) 'note': note,
      if (sendsBillDiscount) 'bill_discount': billDiscountJson(billDiscount),
      'lines': lines.map((line) => line.request).toList(),
      'expected_total_minor': total,
      if (deletions.isNotEmpty) 'voided_lines': deletions,
      'expected_context': operating,
      if (requested) 'request_bill': true,
    };
    final types = jsonRows(quoteContext['payment_types']);
    final quotedProfile = jsonObject(quoteContext['profile']);
    final cancelPrintReason = saved?['cancel_print_reason'] as String?;
    final creatorId = held == null ? actor.id : saved?['created_by'];
    final creatorName = saved == null ? actor.displayName : billCreatorName(saved);
    final historyFields = {
      'booking_id': ?saved?['booking_id'],
      'shift_number': ?(context['cashier_shift'] as Map?)?['document_number'],
      'working_day_number': ?(context['working_day'] as Map?)?['document_number'],
      'table_group_name': ?table?['group_name'],
    };
    final receipt = {
      ...historyFields,
      if (saleTypeFields['sale_type'] case final String code)
        'sale_type_name': saleTypes.typeName(code),
      if (saleTypeFields['delivery_company'] case final String id)
        'delivery_company_name': saleTypes.findCompanyName(id),
      'business_id': business['id'],
      'branch_id': quotedProfile['branch_id'],
      'table_code': tableCode,
      'working_day_id': operating['working_day_id'],
      'shift_id': operating['shift_id'],
      'tax_mode': defaultTaxRule(config)?['tax_mode'] ?? legacyTaxSettings(config)['tax_mode'] ?? 'disabled',
      'tax_rate_bps': legacyTaxSettings(config)['tax_rate_bps'] ?? 0,
      'document_number': ?document['document_number'],
      'business_name': business['name'],
      'profile_name': quotedProfile['name'],
      'branch_name': quotedProfile['branch_name'],
      'business_date': postingDate,
      'operator_name': actor.displayName,
      'created_by_name': creatorName,
      if (action == RegisterAction.checkout) 'closed_by_name': actor.displayName,
      'customer_name': customerName,
      if (summary.totals.rounding != 0)
        'split_rounding_minor': summary.totals.rounding,
      'cancel_print_reason': ?cancelPrintReason,
      'table_label': tableLabel,
      'guest_cover': cover,
      'payment_type_names': {
        for (final type in types) type['id'] as String: type['name'],
      },
    };
    Json productDetails(CartLine line) => {
      'product_name': line.saleProductName,
      'revenue_group': line.product['revenue_group'],
      'revenue_group_name': line.product['revenue_group_name'],
      'allow_discount': line.product['allow_discount'] != false,
      'portion_name': [
        for (final key in ['label', 'label_km', 'label_en', 'label_zh'])
          line.portion?[key],
      ].whereType<String>().where((label) => label.trim().isNotEmpty).firstOrNull,
      'unit': ?(line.portion?['unit'] ?? line.product['unit']),
      'modifiers': line.ticketModifiers,
    };
    if (submit || action == RegisterAction.checkout) {
      final pendingVoids = voidedLines.where((row) => row['kitchen_pending'] == true).toList();
      await KitchenOrderStore(database).enqueue(
        context: context,
        billId: id,
        table: (tableLabel ?? tableCode) as String?,
        tableNumber: tableCode as String?,
        saleNumber: document['document_number'] as String?,
        submitter: actor.displayName,
        date: time,
        changes: [
          for (final line in lines)
            if (line.order['order_session'] == commandId) line,
          ...pendingVoids.map(CartLine.fromHeldSnapshot),
        ],
      );
      for (final row in pendingVoids) {
        row.remove('kitchen_pending');
      }
    }
    final printVoids = [for (final row in voidedLines) {
      ...CartLine.fromHeldSnapshot(row).quote(config),
      ...productDetails(CartLine.fromHeldSnapshot(row)),
      'product_code': jsonObject(row['product'])['code'],
    }];
    Json storeSale() {
      final catalog = jsonObject(snapshot['catalog']);
      final legacyTax = legacyTaxSettings(config);
      final taxRule = defaultTaxRule(config);
      return {
        ...saleTypeFields,
        if (postingOverride != null) 'posting_date': postingDate,
        ...document,
        'expected_context': operating,
        'currency': currency,
        'exchange_rate': rate,
        'tax_mode': taxRule?['tax_mode'] ?? legacyTax['tax_mode'] ?? 'disabled',
        'tax_rate_bps': legacyTax['tax_rate_bps'] ?? 0,
        'tax_rule': ?taxRule,
        'table_mode': tableMode,
        'sale_type_requires_table': requiresTable,
        'table_id': tableId,
        ...tableChanges,
        'guest_cover': cover,
        'table_label': tableLabel,
        'table_code': tableCode,
        'customer_id': customerId,
        'customer_name': customerName,
        if (input.containsKey('note') || note != null) 'note': note,
        if (sendsBillDiscount) 'bill_discount': billDiscountJson(billDiscount),
        'total_minor': total,
        'lines': [
          for (final (index, line) in lines.indexed)
            {
              ...prices[index],
              'allow_discount': line.product['allow_discount'] != false,
              'product_code': line.product['code'],
              ...productDetails(line),
              'price_list_id':
                  (line.portion ?? line.product)['price_list_id'] ??
                  catalog['price_list_id'],
            },
        ],
        'payment_types': types,
        if (requested) 'request_bill': true,
        if (deletions.isNotEmpty) 'voided_lines': deletions,
        'receipt': receipt,
      };
    }

    if (action == RegisterAction.hold) {
      final rule = input.containsKey('price_list_rule_id')
          ? input['price_list_rule_id']
          : saved?['price_list_rule_id'];
      if (rule != null && (rule is! String || !_validId(rule))) {
        throw invalidCommand;
      }
      await database.holdBill(
        id: id,
        profileId: profileId,
        tableId: tableId,
        workingDayId: workingDay,
        revision: held?.revision,
        allowOccupiedTable: allowOccupiedTable,
        payload: {
          ...document,
          ...historyFields,
          if (!submit && saved?['store_booking_draft'] == true)
            'store_booking_draft': true,
          'requested_template_name': ?(requested ? input['requested_template_name'] : saved?['requested_template_name']),
          'reopened_paid_revision': ?saved?['reopened_paid_revision'],
          if (saved?['hosted_revision'] case final int revision)
            'hosted_revision': submit ? revision + 1 : revision,
          ...saleTypeFields,
          'operating_context': operating,
          if (additionalTableBill) 'additional_table_bill': true,
          'operator_name': actor.displayName,
          'created_by': creatorId,
          'created_by_name': creatorName,
          'customer_id': customerId,
          'customer_name': customerName,
          'note': ?note,
          'receipt': receipt,
          'exchange_rate': rate,
          'tax_rule': defaultTaxRule(config),
          'bill_totals': summary.totals.amounts,
          'print_lines': [for (final (index, line) in lines.indexed) {
            ...prices[index], ...productDetails(line),
            'unit': ?line.product['unit'],
            'product_code': line.product['code'],
          }],
          'print_voided_lines': printVoids,
          if (billDiscount != null) ...{
            'bill_discount': billDiscountJson(billDiscount),
            'bill_discount_amount_minor': summary.billDiscount,
          },
          'cancel_print_reason': ?cancelPrintReason,
          'table_code': tableCode,
          'table_label': tableLabel,
          'guest_cover': cover,
          if (postingOverride != null) 'posting_date': postingDate,
          'table_status': tableStatus,
          if (submitted) 'status': requested ? 'bill_requested' : 'submitted',
          'created_at': heldBillOpenedAt(saved ?? {}, held?.updatedAt ?? time)
              .toUtc()
              .toIso8601String(),
          'total_minor': total,
          'currency': currency,
          'quote_context': quoteContext,
          'price_list_rule_id': ?rule,
          if (saved?['split_root_id'] != null) ...{
            'split_root_id': saved!['split_root_id'],
            'split_index': ?saved['split_index'],
            'split_manifest': ?saved['split_manifest'],
            'split_original': ?saved['split_original'],
          },
          'lines': lines.map((line) => line.heldSnapshot).toList(),
          'voided_lines': voidedLines,
        },
      );
      if (submit) {
        if (store != null) {
          await store.submitSale(commandId, id, storeSale());
        } else {
          await database.queueSubmittedOrder(
            commandId: commandId,
            saleId: id,
            profileId: profileId,
            operatorId: actor.id,
            payload: draft,
          );
        }
      }
      return;
    }

    final payments = jsonRows(input['payments']).map(_payment).toList();
    if (!isNamedPaymentCustomer(customer) &&
        payments.any((entry) =>
            entry['entry_type'] != 'change' &&
            (entry['amount_minor'] as int) > 0 &&
            types.any((type) =>
                type['id'] == entry['payment_type_id'] &&
                paymentCurrencies(type).contains(entry['currency']) &&
                paymentTypeRequiresCustomer(type)))) {
      throw const FormatException('PAYMENT_CUSTOMER_REQUIRED');
    }
    final tip = input['tip_minor'] ?? 0;
    final rounding = input['currency_rounding_minor'] ?? 0;
    if (rounding is! int || (rounding != 0 &&
        (input['currency_rounding_rule'] != currencyRoundingRule ||
        (context['capabilities'] as Map?)?['currency_rounding'] != true))) {
      throw const FormatException('INVALID_CURRENCY_ROUNDING');
    }
    if (tip is! int) throw const FormatException('INVALID_TIP');
    if (tip != 0 && (context['capabilities'] as Map?)?['sale_tips'] != true) {
      throw const FormatException('SERVER_UPGRADE_REQUIRED');
    }
    validateCheckoutPayments(
      entries: payments,
      paymentTypes: types,
      primary: currency,
      rate: rate,
      billTotal: total,
      tip: tip,
      currencyRounding: rounding,
      roundingEnabled: jsonObject(jsonObject(context['profile'])['config'])['currency_rounding_enabled'] == true,
    );
    await database.queueSale(
      id: id,
      profileId: profileId,
      operatorId: actor.id,
      total: total,
      currency: currency,
      heldRevision: held?.revision,
      allowOccupiedTable: allowOccupiedTable,
      createdAt: time,
      request: {
        ...document,
        'draft': draft,
        'booking_id': ?saved?['booking_id'],
        'reopened_paid_revision': ?saved?['reopened_paid_revision'],
        ...saleTypeFields,
        'note': ?note,
        'register_command_id': commandId,
        'checkout_sync_id': commandId,
        if (assigningAtCheckout) 'checkout_customer_id': customerId,
        'created_at': heldBillOpenedAt(saved ?? {}, held?.updatedAt ?? time).toUtc().toIso8601String(),
        'settled_at': time.toUtc().toIso8601String(),
        'created_by': creatorId,
        'created_by_name': creatorName,
        'closed_by_name': actor.displayName,
        if (submitted || saved?['hosted_revision'] != null) 'submitted_order': true,
        if (locked) 'bill_requested': true,
        'quote': [
          for (final (index, line) in lines.indexed)
            {
              ...prices[index],
              ...productDetails(line),
              'unit': ?line.product['unit'],
              'product_code': line.product['code'],
              'category_id': line.product['category_id'],
              'category_name': line.product['category_name'],
            },
        ],
        'bill_totals': summary.totals.amounts,
        'tax_rule': defaultTaxRule(config),
        if (billDiscount != null) ...{
          'bill_discount': billDiscountJson(billDiscount),
          'bill_discount_amount_minor': summary.billDiscount,
        },
        'voided_lines': voidedLines,
        'print_voided_lines': printVoids,
        'exchange_rate': rate,
        'payments': payments,
        if (tip != 0) 'tip_minor': tip,
        if (rounding != 0) 'currency_rounding_minor': rounding,
        if (rounding != 0) 'currency_rounding_rule': currencyRoundingRule,
        'receipt': receipt,
      },
    );
    if (store != null) {
      await store.checkout(commandId, id, {
        ...storeSale(),
        'payments': payments,
        if (tip != 0) 'tip_minor': tip,
        if (rounding != 0) 'currency_rounding_minor': rounding,
        if (rounding != 0) 'currency_rounding_rule': currencyRoundingRule,
      });
    }
  }

  List<CartLine> _pricedLines(
    Json snapshot,
    List<CartLine> previous,
    List<Json> quoted,
  ) {
    if (quoted.length > 60) throw const FormatException('CART_LIMIT');
    final catalog = jsonObject(snapshot['catalog']);
    final products = {
      for (final row in jsonRows(catalog['products']))
        row['id']: row,
    };
    final usedKeys = <String>{};
    return quoted.map((row) {
      final ids = (row['modifier_ids'] as List).cast<String>();
      final selected = ids.toSet();
      if (ids.length > 120 || selected.length != ids.length) {
        throw invalidCommand;
      }
      final key = row['line_key'];
      if (key != null && (key is! String || !usedKeys.add(key)))
        throw invalidCommand;
      final existing = previous
          .where(
            (line) => key != null
                ? line.order['line_key'] == key
                : row['status'] != 'new' &&
                      !usedKeys.contains(line.order['line_key']) &&
                      line.matchesSelection(row, selected),
          )
          .firstOrNull;
      if (existing != null) usedKeys.add(existing.order['line_key'] as String);
      if (existing != null && existing.matchesSelection(row, selected)) {
        final current = products[row['product_id']];
        // Keep the quoted price, but pick up a routing change made before submission.
        final product = !existing.submitted && current != null
            ? {...existing.product,
                for (final field in ['allow_send_to_kitchen', 'printers', 'label_printers', 'require_select_employee'])
                  if (current.containsKey(field)) field: current[field]}
            : existing.product;
        return existing.withQuantity(row['quantity'] as num, product: product)
            .withLineEdits(row).applyCommissions(row);
      }
      final raw = products[row['product_id']];
      if (raw == null) throw CartLine.unavailable;
      final ruleId = row['price_list_id'];
      var product = raw;
      if (ruleId != null) {
        if (ruleId is! String || (ruleId.isNotEmpty && !_validId(ruleId))) {
          throw invalidCommand;
        }
        if (hasCatalogPriceList(catalog, ruleId) ||
            (ruleId.isEmpty && catalog['normal_price_list_id'] == '')) {
          product = catalogProductAtPriceList(catalog, raw, ruleId);
        } else {
          final portionId = row['portion_id'];
          final priced = portionId == null
              ? raw
              : jsonRows(raw['portions'])
                    .where((portion) => portion['id'] == portionId)
                    .firstOrNull;
          if (priced?['price_list_id'] != ruleId) {
            throw const FormatException('PRICE_LIST_UNAVAILABLE');
          }
        }
      }
      final line = CartLine.fromCatalog(product, row, selected);
      if (line.isOpenProduct && (line.openProductName == null || line.basePriceOverride == null)) {
        throw const FormatException('INVALID_OPEN_PRODUCT');
      }
      return line.withQuantity(line.quantity, order: {
        if (existing != null) ...existing.order else ...{
          if (row['online_order'] is Map) 'online_order': row['online_order'],
          if (row['online_order_product_id'] != null)
            'online_order_product_id': row['online_order_product_id'],
        },
        'service_duration_min': ?line.serviceDurationMinutes,
      });
    }).toList();
  }

  Json _payment(Json payment) {
    final reference = payment['reference'];
    if (reference != null && (reference is! String || reference.length > 160)) {
      throw invalidCommand;
    }
    return {
      'payment_type_id': payment['payment_type_id'],
      'currency': payment['currency'],
      'amount_minor': payment['amount_minor'],
      'entry_type': payment['entry_type'] ?? 'tender',
      'reference': ?reference,
    };
  }

  static bool _validId(String id) =>
      RegExp(r'^[a-zA-Z0-9_-]{1,80}$').hasMatch(id);

  static const invalidCommand = PosApiError(
    400,
    'INVALID_COMMAND',
    'Invalid register command.',
  );
}

String _canonicalJson(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return '{${keys.map((key) => '${jsonEncode(key)}:${_canonicalJson(value[key])}').join(',')}}';
  }
  if (value is List) return '[${value.map(_canonicalJson).join(',')}]';
  return jsonEncode(value);
}
