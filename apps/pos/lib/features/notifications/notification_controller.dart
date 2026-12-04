import 'dart:async';

import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import '../bookings/booking_controller.dart';
import '../online_orders/online_order_model.dart';
import '../online_orders/online_order_service.dart';
import '../register/register_controller.dart';

class NotificationController extends GetxController {
  NotificationController(this.register, this.onlineOrders, this.bookings);
  final RegisterController register;
  final OnlineOrderService onlineOrders;
  final BookingController bookings;
  final jobs = <Json>[].obs;
  final loading = false.obs, unavailable = false.obs;
  final actionError = RxnString();
  StreamSubscription<List<Json>>? _watch;
  Worker? _scopeWorker;
  Timer? _poll;
  (String, String, bool)? _scope;
  int _generation = 0;
  bool _reading = false;

  List<OnlineOrder> get orders =>
      register.canShowOnlineOrders ? onlineOrders.awaitingReview : const [];

  int get unsyncedCount => jobs.map((job) => job['bill_id']).toSet().length;
  int get failedCount => jobs
      .where((job) => job['status'] == 'attention' || job['last_error'] != null)
      .map((job) => job['bill_id'])
      .toSet()
      .length;
  int get arrivalCount =>
      register.posFeatureEnabled('booking') ? bookings.arrivalCount.value : 0;
  int get count => orders.length + unsyncedCount + arrivalCount;

  Future<void> refreshNotifications() => Future.wait<void>([
    refreshQueue(),
    if (register.canShowOnlineOrders) onlineOrders.refresh(),
    if (register.posFeatureEnabled('booking')) bookings.refreshArrivalCount(),
  ]);

  @override
  void onInit() {
    super.onInit();
    _scopeWorker = everAll(
      [
        register.installation,
        register.operator,
        register.paired,
        register.online,
        register.shiftRefreshRevision,
      ],
      (_) {
        _bind();
        if (_scope?.$3 == true) unawaited(refreshQueue());
      },
    );
    _bind();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_scope?.$3 == true) unawaited(refreshQueue());
    });
  }

  void _bind() {
    final profile = register.installation.value?.profileId;
    final actor = register.operator.value?.id;
    final scope = profile == null || actor == null
        ? null
        : (profile, actor, register.paired.value);
    if (_scope == scope) return;
    _scope = scope;
    final generation = ++_generation;
    unawaited(_watch?.cancel());
    _watch = null;
    _reading = false;
    jobs.clear();
    actionError.value = null;
    unavailable.value = false;
    loading.value = scope != null;
    if (scope == null) return;
    if (scope.$3) {
      unawaited(refreshQueue());
    } else {
      _watch = register.database
          .pendingBillJobs(scope.$1)
          .watch()
          .listen(
            (rows) {
              if (isClosed || generation != _generation) return;
              jobs.assignAll(rows);
              loading.value = unavailable.value = false;
            },
            onError: (Object _) {
              if (isClosed || generation != _generation) return;
              unavailable.value = true;
              loading.value = false;
            },
          );
    }
  }

  Future<void> refreshQueue() async {
    final scope = _scope;
    if (scope == null || _reading || isClosed) return;
    final generation = _generation;
    _reading = true;
    try {
      final List<Json> rows;
      if (scope.$3) {
        if (register.context['store_bill_sync_queue'] != true) {
          throw const FormatException('SERVER_UPGRADE_REQUIRED');
        }
        final result = await register.network
            .shiftManagement(scope.$2, {'kind': 'pending_bills'})
            .timeout(const Duration(seconds: 6));
        rows = jsonRows(result['jobs']);
      } else {
        rows = await register.database.pendingBillJobs(scope.$1).get();
      }
      if (isClosed || generation != _generation) return;
      jobs.assignAll(rows);
      unavailable.value = false;
    } catch (_) {
      if (!isClosed && generation == _generation) unavailable.value = true;
    } finally {
      if (!isClosed && generation == _generation) {
        _reading = false;
        loading.value = false;
      }
    }
  }

  Future<void> send(String? shiftId, String? billId) async {
    final generation = _generation;
    actionError.value = null;
    try {
      await register.sendPendingBills(shiftId: shiftId, billId: billId);
      if (!isClosed && generation == _generation) await refreshQueue();
    } catch (error) {
      if (!isClosed && generation == _generation) actionError.value = '$error';
    }
  }

  @override
  void onClose() {
    ++_generation;
    _scopeWorker?.dispose();
    _poll?.cancel();
    unawaited(_watch?.cancel());
    super.onClose();
  }
}
