import '../../../core/closed_bill_correction.dart';
import '../../../core/pos_api.dart';
import '../../../core/register_database.dart';
import '../../../core/register_operating.dart';
import '../../../core/user_permissions.dart';
import 'editable_bill_snapshot.dart';

Future<Json> reopenStoreOrder(
  RegisterDatabase db,
  RegisterOperating? store,
  Json snapshot,
  RegisterActor actor,
  Json input,
  String commandId,
  DateTime time,
) async {
  final context = jsonObject(snapshot['context']);
  requireUserAction(context, actor.role, 'allow_edit_closed_bill');
  if (store == null || context['capabilities']?['reopen_paid_sale'] != true) {
    throw const FormatException('SERVER_UPGRADE_REQUIRED');
  }
  final profile = jsonObject(context['profile']);
  final local = await db.originalSale(
    profile['id'],
    input['sale_id'] as String,
  );
  final reason = (input['reason'] as String?)?.trim() ?? '';
  if (reason.isEmpty || reason.length > 500) {
    throw const FormatException('REASON_REQUIRED');
  }
  if (local == null ||
      local.reversesSaleId != null ||
      await db.hasReversal(local.id)) {
    throw const FormatException('BILL_CHANGED');
  }
  final request = jsonObjectFromString(local.request);
  final sourceCommand = request['register_command_id'];
  if (input['checkout_command'] != null &&
      input['checkout_command'] != sourceCommand) {
    throw const FormatException('BILL_CHANGED');
  }
  final Json paid;
  if (local.settlement != null) {
    paid = jsonObjectFromString(local.settlement!);
  } else {
    final checkout = await db.checkoutEvent(local.id);
    if (checkout == null ||
        checkout.commandId != sourceCommand ||
        checkout.status == 'attention') {
      throw const FormatException('SYNC_REQUIRED');
    }
    final body = jsonObject(jsonObjectFromString(checkout.envelope)['payload']);
    paid = {
      ...body,
      ...jsonObject(request['bill_totals']),
      ...jsonObject(body['expected_context']),
      'id': local.id,
      'profile_id': profile['id'],
      'status': 'paid',
      'revision': -checkout.sequence,
      'split_rounding_minor': request['receipt']?['split_rounding_minor'],
      'created_at': request['created_at'],
      'created_by': request['created_by'],
      'created_by_name': request['created_by_name'],
      'secondary_exchange_rate': body['exchange_rate'],
      'voided_lines': request['print_voided_lines'] ?? [],
      'payments': RegisterOperating.savedCheckoutPayments(body),
    };
  }
  final current = registerOperatingContext(context, time);
  if (paid['status'] != 'paid' ||
      paid['profile_id'] != profile['id'] ||
      paid['reversed_by_sale_id'] != null ||
      paid['reverses_sale_id'] != null ||
      (input['checkout_command'] == null &&
          paid['revision'] != input['revision']) ||
      current.entries.any(
        (e) => input['expected_context']?[e.key] != e.value,
      )) {
    throw const FormatException('BILL_CHANGED');
  }
  if (!matchesCorrectionPeriod(jsonObject(profile['config']), current, paid)) {
    throw const FormatException('BILL_CORRECTION_PERIOD_CLOSED');
  }
  final revision = paid['revision'] as int;
  final id = paid['id'] as String;
  final bill = {
    ...paid,
    'status': 'submitted',
    'revision': revision + 1,
    'payments': [],
    'settled_at': null,
    'settled_by': null,
    'closed_by_name': null,
    'tip_minor': 0,
    'currency_rounding_minor': 0,
    'currency_rounding_rule': null,
    'working_day_id': current['working_day_id'],
    'shift_id': current['shift_id'],
    'opening_shift_id': current['shift_id'],
    'additional_table_bill': paid['table_id'] != null,
    'lines': [
      for (final line in jsonRows(paid['lines']))
        {...line, 'status': 'submitted'},
    ],
  };
  final payload = editableBillSnapshot(bill, snapshot, current)
    ..['reopened_paid_revision'] = revision;
  payload.remove(
    'hosted_revision',
  ); // Ordered store events supply their own concurrency guard.
  // The existing invoice already owns its document number.
  payload.remove('document_claim');
  await db.saveReopenedOrder(
    profileId: profile['id'],
    payload: payload,
    original: local,
    actorId: actor.id,
    reason: reason,
    paidRevision: revision,
    storeCheckout: true,
  );
  await store.reopenSale(commandId, id, {
    if (revision > 0)
      'revision': revision
    else
      'checkout_command': sourceCommand,
    'reason': reason,
    'expected_context': current,
  }, jsonRows(paid['payments']));
  return {
    'bill_id': id,
    'bill': (await db.heldBill(profile['id'], id))!.toJson(),
  };
}
