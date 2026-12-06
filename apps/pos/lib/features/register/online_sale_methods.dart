part of 'register_controller.dart';

extension RegisterOnlineSales on RegisterController {
  void _publishHeldBills() {
    final profile = installation.value?.profileId;
    heldBills.assignAll([
      for (final bill in _localBills)
        if (bill.profileId == profile &&
            (!directOnlineSales ||
                (!_onlineBills.containsKey(bill.id) &&
                    !_closedOnlineBills.contains(bill.id))))
          bill,
      if (directOnlineSales)
        ..._onlineBills.values.where((bill) => bill.profileId == profile),
    ]);
  }

  Future<List<HeldBill>> _readOnlineBills(
    String actor,
    String profile,
    Set<String> ids,
  ) async {
    final profileSnapshot = snapshot.value;
    if (profileSnapshot == null || !directOnlineSales || !online.value) {
      throw const FormatException('server_bill_online_required');
    }
    final operating = operatingContext;
    final closed = <String>{};
    final bills = await access.withSession(api, actor, (token) async {
      final sales = OnlineSaleCommands(api, token, profileSnapshot);
      return Future.wait(
        ids.map((id) async {
          try {
            final sale = await sales.read(id);
            if (!OnlineSaleCommands.openStatuses.contains(sale['status'])) {
              closed.add(id);
              return null;
            }
            if (sale['working_day_id'] != operating['working_day_id']) {
              return null;
            }
            return sales.heldBill(sale, operating);
          } on PosApiError catch (error) {
            if (error.status == 404) return null;
            rethrow;
          }
        }),
      );
    }, profileId: profile);
    final current = bills.nonNulls.toList();
    if (operator.value?.id == actor &&
        installation.value?.profileId == profile &&
        directOnlineSales) {
      _onlineBills.removeWhere((id, _) => ids.contains(id));
      _closedOnlineBills.removeAll(ids);
      _closedOnlineBills.addAll(closed);
      _onlineBills.addEntries(current.map((bill) => MapEntry(bill.id, bill)));
      _publishHeldBills();
    }
    return current;
  }

  Future<Json> _sendOnlineSale(
    String actor,
    RegisterAction action,
    Json body,
  ) => authority.serialize(() async {
    if (storeAuthorityPending) {
      throw const FormatException('STORE_AUTHORITY_PENDING');
    }
    if (context['store_authority_required'] == true) {
      throw const FormatException('STORE_REGISTER_REQUIRED');
    }
    final setup = installation.value!;
    final profile = setup.profileId;
    final billId = body['bill_id'] as String?;
    final local = billId == null
        ? null
        : await database.heldBill(profile, billId);
    final bill = billId == null ? null : _onlineBills[billId] ?? local;
    final pending = await database.tillCommand(actor);
    final prior = pending == null
        ? null
        : jsonObjectFromString(pending.payload);
    if (pending != null &&
        (pending.action != OnlineSaleCommands.pendingAction ||
            prior!['profile_id'] != profile ||
            prior['action'] != action.name ||
            jsonEncode(prior['input']) != jsonEncode(body))) {
      throw const FormatException('cloud_sale_retry_required');
    }
    if (pending == null && !online.value) {
      throw const FormatException('online_sale_connection_required');
    }
    final saved = bill == null ? null : jsonObjectFromString(bill.payload);
    if (pending == null &&
        saved != null &&
        saved['hosted_revision'] == null &&
        OnlineSaleCommands.openStatuses.contains(saved['status'])) {
      unawaited(refreshOnlineSales());
      throw const FormatException('SYNC_REQUIRED');
    }
    final key = pending?.commandId ?? const Uuid().v4();
    // Persist the exact command before sending it. A lost reply can be
    // recovered using the same idempotency key and original request.
    final envelope =
        prior ??
        {
          'profile_id': profile,
          'action': action.name,
          'input': body,
          'saved': saved,
        };
    Future<void> persist() => database
        .into(database.tillCommands)
        .insertOnConflictUpdate(
          TillCommand(
            operatorId: actor,
            commandId: key,
            action: OnlineSaleCommands.pendingAction,
            payload: jsonEncode(envelope),
          ),
        );
    await persist();
    final profileSnapshot = snapshot.value!;
    final operating = jsonObject(body['expected_context'] ?? operatingContext);
    try {
      final (result, bills) = await access.withSession(api, actor, (
        token,
      ) async {
        final commands = OnlineSaleCommands(api, token, profileSnapshot);
        final result = await commands.save(
          action,
          key,
          body,
          saved: envelope['saved'] as Json?,
        );
        return (
          result,
          jsonRows(result['open_bills'])
              .map((sale) => commands.heldBill(sale, operating))
              .toList(),
        );
      }, profileId: profile);
      await database.transaction(() async {
        final sale =
            result['hosted_sale'] ?? jsonRows(result['open_bills']).firstOrNull;
        final billKey = result['bill_id'] as String?;
        if (sale is Map &&
            billKey != null &&
            (action == RegisterAction.checkout ||
                body['submit_order'] == true)) {
          final lines = [
            for (final (index, line) in sales.cart.indexed)
              if (!line.submitted)
                line.withQuantity(
                  line.quantity,
                  order: {
                    ...line.order,
                    'line_key': line.order['line_key'] ?? '${key}_line_$index',
                  },
                ),
            ...sales.voidedLines.where(
              (line) => !jsonRows(envelope['saved']?['voided_lines'])
                  .any((saved) => saved['line_key'] == line.order['line_key']),
            ),
          ];
          await KitchenOrderStore(database).enqueue(
            context: {...context, 'station_name': await database.stationName()},
            billId: billKey,
            table: (sale['table_label'] ?? sale['table_code']) as String?,
            tableNumber: sale['table_code'] as String?,
            saleNumber: sale['document_number'] as String?,
            submitter: operator.value!.displayName,
            date: DateTime.parse(sale['updated_at'] as String),
            changes: lines,
          );
        }
        if (billKey != null) {
          await OnlineOrderStore(database).recordBill(
            business: setup.businessId,
            billId: billKey,
            lines: jsonRows(body['quote']),
            submit:
                body['submit_order'] == true ||
                action == RegisterAction.checkout,
            discard: action == RegisterAction.discard,
          );
        }
        if (action.consumesCart) {
          await database.finishCartCommand(
            actor,
            profile,
            billId: action == RegisterAction.discard ? billId : null,
            nextTableId: action.nextTableId(body),
            reopenedBill: action.reopenedBill(body),
            mergedBill: bills
                .where((bill) => bill.id == result['open_cart'])
                .firstOrNull,
          );
        }
        if (action == RegisterAction.requestTableBills) {
          await database.refreshRequestedCartDraft(actor, profile, bills);
        }
        if (local != null) {
          await database.discardHeldBill(local.id, profile, local.revision);
        }
        await database.removeTillCommand(key);
      });
      if (billId != null) _onlineBills.remove(billId);
      _onlineBills.addEntries(bills.map((bill) => MapEntry(bill.id, bill)));
      _publishHeldBills();
      commandPending.value = false;
      if (result['request_print'] == true) {
        result['requested_bills'] = bills.map((bill) => bill.toJson()).toList();
      }
      unawaited(refreshOnlineSales());
      return result;
    } on PosApiError catch (error) {
      if (!error.transient || error.code == 'SERVER_UPGRADE_REQUIRED') {
        await database.removeTillCommand(key);
        commandPending.value = false;
      } else {
        commandPending.value = true;
      }
      if (!error.transient) unawaited(refreshOnlineSales());
      rethrow;
    } catch (_) {
      commandPending.value = true;
      rethrow;
    }
  });

  Future<void> _recoverOnlineSale(
    RegisterOperator actor,
    TillCommand pending,
  ) async {
    final envelope = jsonObjectFromString(pending.payload);
    if (envelope['profile_id'] != installation.value?.profileId ||
        !identical(operator.value, actor)) {
      return;
    }
    final action = RegisterAction.values.byName(envelope['action'] as String);
    final input = jsonObject(envelope['input']);
    final result = await _sendOnlineSale(actor.id, action, input);
    if (!identical(operator.value, actor)) return;
    await sales.loadCart(actor);
    message.value = result['hosted_sale'] != null
        ? 'SAVED'
        : switch (action) {
            RegisterAction.discard => 'BILL_VOIDED',
            _ when result['request_print'] == true => 'BILL_REQUESTED',
            _ when input['submit_order'] == true => 'ORDER_SAVED',
            _ => 'BILL_HELD',
          };
    wakeSaleSync();
    await sales.printRecoveredOnlineSale(result, input);
  }

  Future<void> refreshOnlineSales() async {
    if (!directOnlineSales || stage.value != RegisterStage.ready) return;
    _refreshOnlineSalesAgain = true;
    if (_refreshingOnlineSales) return;
    _refreshingOnlineSales = true;
    try {
      while (_refreshOnlineSalesAgain &&
          directOnlineSales &&
          stage.value == RegisterStage.ready) {
        _refreshOnlineSalesAgain = false;
        final actor = operator.value;
        final setup = installation.value;
        if (actor == null || setup == null) return;
        await authority.serialize(() async {
          final tables = await access.withSession(
            api,
            actor.id,
            (token) => api.pages(ApiEndpoint.tables, 'tables', token),
            profileId: setup.profileId,
          );
          if (!identical(operator.value, actor) ||
              installation.value != setup ||
              !directOnlineSales) {
            return;
          }
          _onlineTablesRevision++;
          snapshot.value = {...snapshot.value!, 'tables': tables};
          online.value = true;
          final ids = {..._onlineBills.keys, ?sales.activeBillId};
          if (ids.isNotEmpty) {
            await readPendingBills(setup.profileId, actor.id, ids);
          }
        });
      }
    } on PosApiError catch (error) {
      if (!error.transient) showError(error);
    } catch (error) {
      showError(error);
    } finally {
      _refreshingOnlineSales = false;
      saleRefreshRevision.value++;
    }
  }
}
