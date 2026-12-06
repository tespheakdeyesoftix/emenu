part of 'sale_service.dart';

extension StaleDraftMethods on SaleService {
  List<CartLine> _unsavedAdditions(String? destination) {
    final remaining = Map<String, num>.of(_savedLineQuantities ?? const {});
    final onlineIds = {
      if (cart.any((line) => line.order['online_order'] != null))
        for (final bill in heldBills)
          for (final row in jsonRows(
            jsonObjectFromString(bill.payload)['lines'],
          ))
            if (row['online_order'] != null)
              (row['online_order']['id'], row['online_order_product_id']),
    };
    final added = <CartLine>[];
    for (final line in cart) {
      final key = line.order['line_key'];
      // Older drafts may have lost their original revision. An identified
      // saved line is only reusable if its added quantity can be established.
      final original = key == null ? 0 : remaining[key] ?? line.quantity;
      if (key is String && remaining.containsKey(key)) {
        remaining[key] = normalizedQuantity(
          (original - line.quantity).clamp(0, original),
        );
      }
      final extra = normalizedQuantity(line.quantity - original);
      if (!line.canEditQuantity || extra <= 0) continue;
      final online = line.order['online_order'];
      if (online != null &&
          (tableId.value != destination ||
              onlineIds.contains((
                online['id'],
                line.order['online_order_product_id'],
              )))) {
        continue;
      }
      final item = original > 0 && line.discount > 0
          ? line.withDiscount()
          : line;
      added.add(
        item.withQuantity(
          extra,
          order: {
            'status': 'new',
            'online_order': ?online,
            'online_order_product_id': ?line.order['online_order_product_id'],
            'ordered_at': ?line.order['ordered_at'],
            'ordered_by_name': operator.value?.displayName,
          },
        ),
      );
    }
    return added;
  }

  Future<UnsavedItemsChoice?> _reviewStaleDraft({
    BuildContext? dialogContext,
    required String? table,
    required HeldBill? Function() findTarget,
    required bool Function() destinationAvailable,
    int? cover,
    bool startNew = false,
    bool navigate = true,
  }) async {
    final screen = dialogContext ?? Get.overlayContext;
    final actor = operator.value;
    final profile = installation.value?.profileId;
    final active = _activeBill.value;
    if (screen == null ||
        !screen.mounted ||
        actor == null ||
        profile == null ||
        active == null) {
      return null;
    }
    final generation = billGeneration;
    final wasPaired = paired.value;
    bool sameSession() =>
        identical(operator.value, actor) &&
        installation.value?.profileId == profile &&
        paired.value == wasPaired &&
        !commandPending.value &&
        billGeneration == generation &&
        _activeBill.value == active;
    HeldBill? source() => heldBills
        .where((b) => b.id == active.id && b.profileId == profile)
        .firstOrNull;
    final original = source();
    final target = findTarget();
    final parked =
        !startNew && target == null && table != null && hasParkedTable(table);
    final saved = target == null
        ? <String, dynamic>{}
        : jsonObjectFromString(target.payload);
    final canAdd =
        saved['status'] != 'bill_requested' &&
        saved['table_status'] != 'bill_requested' &&
        (saved['hosted_revision'] == null ||
            target?.workingDayId == operatingContext['working_day_id']);
    final chooseBill = table != null && (target != null || parked);
    final canStartNew = chooseBill && canStartTableBill(table);
    final tableData = tables.where((t) => t['id'] == table).firstOrNull;
    final destination = [
      tableData == null ? 'counter'.tr : tableLabel(tableData),
      if (saved['document_number'] case final String number) number,
    ].join(' · ');

    try {
      await flushCart();
      final draft = await database.cartDraft(actor.id, profile);
      if (!sameSession() || !screen.mounted || draft?.billId != active.id) {
        return null;
      }
      final payload = draft!.payload;
      final additions = _unsavedAdditions(table);
      final allowedOnline = {
        for (final item in additions)
          if (item.order['online_order'] != null)
            (
              item.order['online_order']['id'],
              item.order['online_order_product_id'],
            ),
      };
      final review = await UnsavedItemsDialog.open(
        screen,
        UnsavedItemsDialog(
          additions: additions,
          localItems: [...cart, ...voidedLines],
          copyableItems: [
            for (final item in cart)
              if (!item.voided &&
                  item.quantity > 0 &&
                  (item.order['online_order'] == null ||
                      allowedOnline.contains((
                        item.order['online_order']['id'],
                        item.order['online_order_product_id'],
                      ))))
                item,
          ],
          unknownQuantities:
              _savedLineQuantities == null &&
              cart.any(
                (item) =>
                    item.canEditQuantity && item.order['line_key'] != null,
              ),
          destination: destination,
          chooseBill: chooseBill,
          canAdd: canAdd,
          canStartNew: canStartNew,
          currency: currency,
          language: screenSettings.value.languageCode(
            Get.locale?.languageCode ?? 'km',
          ),
          note: saleNote.value,
          customer: customerId.value == null
              ? null
              : selectedCustomer?['name'] as String?,
        ),
      );
      if (review == null || !sameSession() || !screen.mounted || busy.value) {
        return null;
      }
      final choice = review.choice;
      if (!await _refreshPendingBills({
        active.id,
        ?target?.id,
      }, isCurrent: sameSession)) {
        return null;
      }
      if (!sameSession() ||
          original != source() ||
          target != findTarget() ||
          !destinationAvailable() ||
          (choice == UnsavedItemsChoice.newBill &&
              !canStartTableBill(table!))) {
        message.value = 'stale_draft_changed_again';
        return null;
      }
      final additional = startNew || choice == UnsavedItemsChoice.newBill;
      final existing = additional ? null : target;
      var completed = false;
      await register.run(() async {
        await flushCart();
        await database.transaction(() async {
          final current = await database.cartDraft(actor.id, profile);
          if (!sameSession() ||
              original != source() ||
              target != findTarget() ||
              current?.billId != active.id ||
              current?.payload != payload ||
              await database.tillCommand(actor.id) != null) {
            throw const FormatException('stale_draft_changed_again');
          }
          if (!wasPaired &&
              (await database.heldBill(profile, active.id) != original ||
                  (target != null &&
                      await database.heldBill(profile, target.id) != target))) {
            throw const FormatException('stale_draft_changed_again');
          }
          if (target == null && !startNew && table != null) {
            final parkedIds = await database.parkedTableIds(actor.id, profile);
            if (parkedIds.contains(table) != parked) {
              throw const FormatException('stale_draft_changed_again');
            }
            if (!wasPaired && !parked) {
              await database.assertTableAvailable(profile, table);
            }
          }
          await database.removeCartDraft(actor.id, profile, billId: active.id);
          if (choice == UnsavedItemsChoice.discard) return;
          await _saveRecoveredItems(
            profile: profile,
            operatorId: actor.id,
            existing: existing,
            table: table,
            cover: cover,
            restoreParked: parked && !additional,
            additional: additional,
            additions: additions,
            copies: review.copies,
            sameBill: existing?.id == active.id,
          );
        });
        if (!sameSession()) return;
        await loadCart(actor);
        if (!identical(operator.value, actor) ||
            installation.value?.profileId != profile) {
          return;
        }
        if (choice != UnsavedItemsChoice.discard) {
          message.value = null;
          if (navigate) {
            if (existing == null) {
              showTableSale();
            } else {
              showOpenedBill();
            }
          }
        }
        completed = true;
      }, showLoading: false);
      return completed ? choice : null;
    } catch (error) {
      register.showError(error);
      return null;
    }
  }

  // Called in the same transaction that releases the old draft.
  Future<void> _saveRecoveredItems({
    required String profile,
    required String operatorId,
    required HeldBill? existing,
    required String? table,
    required int? cover,
    required bool restoreParked,
    required bool additional,
    required List<CartLine> additions,
    required List<CartLine>? copies,
    required bool sameBill,
  }) async {
    Json base;
    if (existing != null) {
      final saved = jsonObjectFromString(existing.payload);
      base = {
        ...saved,
        'table_id': existing.tableId,
        'bill_revision': existing.revision,
        'saved_line_quantities': CartLine.savedQuantities(saved),
        'lines': CartLine.billLines(saved)
            .map((line) => line.heldSnapshot)
            .toList(),
      };
    } else if (restoreParked) {
      await database.restoreTableDraft(operatorId, profile, table!);
      base = jsonObjectFromString(
        (await database.cartDraft(operatorId, profile))!.payload,
      );
    } else {
      base = {
        'table_id': table,
        'guest_cover': cover,
        if (additional) 'additional_table_bill': true,
        'quote_context': {
          for (final key in ['business', 'profile', 'payment_types'])
            key: context[key],
        },
      };
    }
    final lines = jsonRows(base['lines']);
    final recovered = copies == null
        ? additions
        : _copyDeviceItems(
            copies,
            lines,
            jsonRows(base['voided_lines']),
            sameBill: sameBill,
          );
    if (lines.length + recovered.length > 60) {
      throw const FormatException('CART_LIMIT');
    }
    final targetCurrency =
        base['quote_context']?['business']?['currency'] ??
        context['business']['currency'];
    if (targetCurrency != currency) {
      throw const FormatException('SALE_CONTEXT_CHANGED');
    }
    final onlineIds = {
      for (final row in lines)
        if (row['online_order'] != null)
          (row['online_order']['id'], row['online_order_product_id']),
    };
    if (recovered.any(
      (line) =>
          line.order['online_order'] != null &&
          onlineIds.contains((
            line.order['online_order']['id'],
            line.order['online_order_product_id'],
          )),
    )) {
      throw const FormatException('BILL_CHANGED');
    }
    await database.saveCartDraft(
      operatorId: operatorId,
      profileId: profile,
      billId: existing?.id,
      payload: jsonEncode({
        ...base,
        'lines': [...lines, ...recovered.map((line) => line.heldSnapshot)],
      }),
    );
  }

  List<CartLine> _copyDeviceItems(
    List<CartLine> selected,
    List<Json> lines,
    List<Json> voids, {
    required bool sameBill,
  }) {
    // A legacy key is a row position and only identifies a line within its own bill.
    final accounted = <(String, Object?, Object?), num>{};
    for (final row in [...lines, ...voids]) {
      final key = row['source_line_key'] ?? row['line_key'];
      if (key is! String || (!sameBill && key.startsWith('legacy_'))) continue;
      final identity = (key, row['product']?['id'], row['portion']?['id']);
      accounted[identity] = normalizedQuantity(
        (accounted[identity] ?? 0) + (row['quantity'] as num),
      );
    }
    final result = <CartLine>[];
    for (final item in selected) {
      final key = item.order['line_key'];
      final identity = (key, item.product['id'], item.portion?['id']);
      final present = accounted[identity] ?? 0;
      final missing = normalizedQuantity(item.quantity - present);
      if (key is String && present > 0) {
        accounted[(key, item.product['id'], item.portion?['id'])] =
            normalizedQuantity((present - item.quantity).clamp(0, present));
      }
      if (missing <= 0) continue;
      final copy = present > 0 && item.discount > 0
          ? item.withDiscount()
          : item;
      result.add(
        copy.withQuantity(
          missing,
          order: {
            'status': 'new',
            'ordered_by_name': operator.value?.displayName,
            'online_order': ?item.order['online_order'],
            'online_order_product_id': ?item.order['online_order_product_id'],
          },
        ),
      );
    }
    return result;
  }
}
