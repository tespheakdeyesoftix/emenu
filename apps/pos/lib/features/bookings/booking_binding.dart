import 'dart:async';

import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../register/register_controller.dart';
import '../sales/sale/sale_service.dart';
import 'booking_controller.dart';
import 'booking_service.dart';

class BookingBinding extends Bindings {
  BookingBinding(this.register);
  final RegisterController register;

  @override
  void dependencies() {
    if (Get.isRegistered<BookingController>()) return;
    Future<Json> request(
      String path, {
      Map<String, String>? query,
      String? commandId,
      Json? body,
    }) async {
      if (!register.posFeatureEnabled('booking')) {
        throw PosApiError(403, 'POS_FEATURE_DISABLED', 'POS_FEATURE_DISABLED'.tr);
      }
      final operatorId = register.operator.value?.id;
      final setup = register.installation.value;
      if (setup == null || operatorId == null) {
        throw const PosApiError(
          401,
          'SESSION_EXPIRED',
          'Sign in to view bookings.',
        );
      }
      final api = register.api;
      return register.access.withSession(
        api,
        operatorId,
        (token) => api.request(
          path,
          token: token,
          query: query,
          method: body == null ? 'GET' : 'POST',
          body: body,
          commandId: commandId,
        ),
        profileId: setup.profileId,
      );
    }

    final service = BookingService(
      (path, query) => request(path, query: query),
      write: (path, commandId, body) =>
          request(path, commandId: commandId, body: body),
      isTableHeld: (tableId) => register.heldBills.any(
        (bill) =>
            bill.profileId == register.installation.value?.profileId &&
            bill.tableId == tableId,
      ),
      onBookingChanged: () => unawaited(_refreshTables()),
    );
    final controller = Get.put(
      BookingController(
        service,
        openCheckedInOrder: _openCheckedInOrder,
        useRoomLabels: () => register.usesRoomLabels,
      ),
      permanent: true,
    );
    controller.watchArrivals(register.installation);
  }

  Future<void> _refreshTables() async {
    await register.waitForRegisterRefresh();
    await register.refreshRegister();
  }

  Future<bool> _openCheckedInOrder(
    String id,
    bool storeHandoff,
    bool Function() stillViewing,
  ) async {
    final actor = register.operator.value;
    final setup = register.installation.value;
    if (actor == null || setup == null) return false;
    final sales = register.sales;
    bool current() =>
        stillViewing() &&
        register.operator.value?.id == actor.id &&
        register.installation.value?.profileId == setup.profileId;

    if (storeHandoff || register.storeOperations) {
      if (!register.network.isTill && register.network.host == null) {
        throw const FormatException('STORE_REGISTER_REQUIRED');
      }
      // The store may still be receiving the new hold from the booking API.
      for (var attempt = 0; attempt < 7 && current(); attempt++) {
        final bills = await register.readPendingBills(
          setup.profileId,
          actor.id,
          {id},
        );
        if (!current()) return false;
        if (bills.any((bill) => bill.id == id)) {
          return await sales.openPendingOrder(id, refresh: true) &&
              sales.activeBillId == id;
        }
        if (attempt < 6) await Future<void>.delayed(const Duration(seconds: 2));
      }
      if (current()) throw const FormatException('bk_checkin_order_waiting');
      return false;
    }

    if (!current()) return false;
    if (sales.heldBills.any(
      (bill) => bill.id == id && bill.profileId == setup.profileId,
    )) {
      return await sales.openPendingOrder(id, refresh: true) &&
          sales.activeBillId == id;
    }
    final bill = await register.readSalesHistory(actor.id, saleId: id);
    return current() &&
        await sales.resumeHostedBill(bill, id, actor.id) &&
        sales.activeBillId == id;
  }
}
