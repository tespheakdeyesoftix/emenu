import '../features/sales/sale/editable_bill_snapshot.dart';
import 'pos_api.dart';
import 'register_authority.dart';
import 'register_database.dart';

/// Receives a cloud check-in as a held bill on the register that owns sales.
Future<void> adoptStoreBookingDraft(
  RegisterDatabase database,
  Json snapshot,
  String epoch,
  Json bill,
) async {
  final context = jsonObject(snapshot['context']);
  final profile = jsonObject(context['profile']);
  final business = jsonObject(context['business']);
  final receipt = jsonObject(bill['receipt'] ?? {});
  final operating = registerOperatingContext(context, DateTime.now());
  final workingDayId = operating['working_day_id'] as String?;
  final config = jsonObject(profile['config']);
  if (bill['status'] != 'open' ||
      bill['business_id'] != business['id'] ||
      bill['profile_id'] != profile['id'] ||
      bill['branch_id'] != profile['branch_id'] ||
      (config['working_day_enabled'] == true && workingDayId == null) ||
      (bill['working_day_id'] != null &&
          bill['working_day_id'] != workingDayId) ||
      receipt['store_booking_epoch'] != epoch ||
      receipt['booking_id'] is! String) {
    return;
  }
  final profileId = profile['id'] as String;
  final id = bill['id'] as String;
  if (await database.heldBill(profileId, id) != null ||
      await database.hasFinishedBill(profileId, id)) {
    return;
  }
  final tableId = bill['table_id'] as String;
  var additional = bill['additional_table_bill'] == true;
  if (!additional) {
    try {
      await database.assertTableAvailable(profileId, tableId);
    } on PosApiError catch (error) {
      if (error.code != 'TABLE_OCCUPIED') rethrow;
      // An offline order could occupy the table before this draft reaches the host.
      additional = true;
    }
  }
  final payload = editableBillSnapshot(bill, snapshot, operating)
    ..remove('hosted_revision');
  await database.holdBill(
    id: id,
    profileId: profileId,
    tableId: tableId,
    workingDayId: workingDayId,
    allowOccupiedTable: true,
    payload: {
      ...payload,
      'booking_id': receipt['booking_id'],
      'store_booking_draft': true,
      'working_day_id': workingDayId,
      'business_date': operating['business_date'],
      'receipt': {...receipt}..remove('store_booking_epoch'),
      'additional_table_bill': additional,
    },
  );
}
