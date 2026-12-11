import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../shared/seating_labels.dart';
import 'booking_model.dart';
import 'booking_service.dart';

typedef BookingSeatingIssue = ({
  String message,
  bool reloadBooking,
  bool blocked,
});

class BookingController extends GetxController {
  BookingController(this.service, {this.openCheckedInOrder, this.useRoomLabels});
  final BookingService service;
  final bool Function()? useRoomLabels;

  String _seatingText(String key, [Map<String, String>? params]) {
    final label = seatingLabelKey(key, useRooms: useRoomLabels?.call() ?? false);
    return params == null ? label.tr : label.trParams(params);
  }
  final Future<bool> Function(
    String id,
    bool storeHandoff,
    bool Function() current,
  )?
  openCheckedInOrder;
  final searchInput = TextEditingController();
  final cards = false.obs;
  final items = <Booking>[].obs;
  final today = ''.obs;
  final arrivalCount = 0.obs;
  final loading = false.obs, loadingMore = false.obs, hasMore = false.obs;
  final error = RxnString(), detailError = RxnString();
  final detail = Rxn<Booking>();
  final apiUnavailable = false.obs;
  String query = '';
  int _listRequest = 0, _detailRequest = 0, _page = 0;
  int _apiRequest = 0, _lastApiResult = 0;
  Timer? _debounce, _midnight, _badgeTimer;
  Worker? _badgeScope;
  int _badgeRequest = 0;
  int _view = 0;

  void watchArrivals<T>(RxInterface<T> scope) {
    _badgeScope = ever(scope, (_) {
      arrivalCount.value = 0;
      unawaited(refreshArrivalCount());
    });
    _badgeTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) => unawaited(refreshArrivalCount()),
    );
    unawaited(refreshArrivalCount());
  }

  Future<void> refreshArrivalCount() async {
    final request = ++_badgeRequest;
    try {
      final count = await service.arrivalCount();
      if (!isClosed && request == _badgeRequest) arrivalCount.value = count;
    } catch (_) {
      if (!isClosed && request == _badgeRequest) arrivalCount.value = 0;
    }
  }

  int enter() {
    _view++;
    _midnight?.cancel();
    _debounce?.cancel();
    searchInput.clear();
    query = '';
    resetDetail();
    unawaited(reload());
    return _view;
  }

  void leave(int view) {
    if (view != _view) return;
    _debounce?.cancel();
    _midnight?.cancel();
    _listRequest++;
    _detailRequest++;
  }

  void search(String value) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 700),
      () => submitSearch(value),
    );
  }

  void submitSearch(String value) {
    _debounce?.cancel();
    final next = value.trim();
    if (query == next) return;
    query = next;
    unawaited(reload());
  }

  Future<void> reload() => _load(1);
  Future<void> more() async {
    if (hasMore.value && !loading.value && !loadingMore.value) {
      await _load(_page + 1);
    }
  }

  Future<void> _load(int page) async {
    final request = ++_listRequest;
    error.value = null;
    loading.value = page == 1;
    loadingMore.value = page > 1;
    if (page == 1) {
      items.clear();
      hasMore.value = false;
    }
    try {
      final result = await _withApi(
        () => service.arrivals(page: page, search: query),
      );
      if (isClosed || request != _listRequest) return;
      if (page > 1 && result.today != today.value) {
        await reload();
        return;
      }
      today.value = result.today;
      _midnight?.cancel();
      _midnight = Timer(Duration(seconds: result.rolloverSeconds), reload);
      final known = items.map((b) => b.id).toSet();
      items.addAll(result.bookings.where((b) => known.add(b.id)));
      _page = page;
      hasMore.value = result.hasMore;
    } catch (e) {
      if (!isClosed && request == _listRequest) {
        if (_apiUnreachable(e)) {
          items.clear();
          hasMore.value = false;
        }
        error.value = _message(e);
      }
    } finally {
      if (!isClosed && request == _listRequest) {
        loading.value = false;
        loadingMore.value = false;
      }
    }
  }

  void resetDetail() {
    _detailRequest++;
    detail.value = null;
    detailError.value = null;
  }

  Future<void> loadDetail(String id) async {
    resetDetail();
    final request = _detailRequest;
    try {
      final result = await _withApi(() => service.detail(id));
      if (!isClosed && request == _detailRequest) detail.value = result;
    } catch (e) {
      if (!isClosed && request == _detailRequest) {
        detailError.value = _message(e);
      }
    }
  }

  Future<List<BookingTableOption>> loadSeating(Booking booking) =>
      _withApi(() => service.seating(booking));

  Future<BookingCheckInReview> reviewCheckIn(Booking booking) =>
      _withApi(() => service.reviewCheckIn(booking));

  Future<Booking> checkIn(
    Booking booking,
    String commandId,
    Json choices,
  ) async {
    final checkedIn = await _updateBooking(
      () => service.checkIn(booking, commandId, choices),
    );
    if (_badgeTimer != null) unawaited(refreshArrivalCount());
    return checkedIn;
  }

  Future<Booking> saveSeating(
    Booking booking,
    String? main,
    List<String> extras,
  ) => _updateBooking(() => service.saveSeating(booking, main, extras));

  Future<Booking> _updateBooking(Future<Booking> Function() save) async {
    final request = _detailRequest;
    final result = await _withApi(save);
    if (!isClosed && request == _detailRequest) {
      detail.value = result;
      final index = items.indexWhere((item) => item.id == result.id);
      if (index >= 0) items[index] = result;
    }
    return result;
  }

  String checkInError(Object error) {
    if (_apiUnreachable(error)) return 'bk_online_required'.tr;
    if (error is! PosApiError) return 'bk_checkin_error'.tr;
    return switch (error.code) {
      'BOOKING_CHANGED' || 'BOOKING_CHECKIN_STATUS' => 'bk_checkin_changed'.tr,
      'BOOKING_TABLE_OCCUPIED' => _seatingText('bk_checkin_table_changed'),
      'BOOKING_CHECKIN_TABLE' => _seatingText('bk_checkin_assign_primary'),
      'BOOKING_CUSTOMER_CHANGED' => 'bk_checkin_customer_changed'.tr,
      'BOOKING_NEW_CUSTOMER_MATCH' => 'bk_checkin_new_customer_match'.tr,
      'BOOKING_PRICES_CHANGED' => 'bk_checkin_price_changed'.tr,
      'BOOKING_CHECKIN_STORE' => 'bk_checkin_store'.tr,
      'WORKING_DAY_REQUIRED' || 'CASHIER_SHIFT_REQUIRED' => error.code.tr,
      _ when error.status == 401 => 'bk_sign_in'.tr,
      _ => error.message,
    };
  }

  Future<T> _withApi<T>(Future<T> Function() operation) async {
    final request = ++_apiRequest;
    void updateConnection(bool unavailable) {
      if (isClosed || request < _lastApiResult) return;
      _lastApiResult = request;
      apiUnavailable.value = unavailable;
    }

    try {
      final result = await operation();
      updateConnection(false);
      return result;
    } on PosApiError catch (error) {
      updateConnection(_apiUnreachable(error));
      rethrow;
    }
  }

  bool _apiUnreachable(Object error) =>
      error is PosApiError && const {0, 502, 503, 504}.contains(error.status);

  String? seatingRestrictionMessage(String? code) => switch (code) {
    'BOOKING_READ_ONLY' => 'bk_seating_read_only'.tr,
    'BOOKING_CHECKIN_PENDING' => 'bk_seating_checkin_pending'.tr,
    'BOOKING_SEATING_CLOSED' => _seatingText('bk_seating_status'),
    'BOOKING_TABLE_SERVICE_DISABLED' => _seatingText('bk_seating_table_service'),
    _ => null,
  };

  BookingSeatingIssue seatingError(Object error) {
    if (_apiUnreachable(error)) {
      return (
        message: 'bk_online_required'.tr,
        reloadBooking: false,
        blocked: true,
      );
    }
    if (error is! PosApiError) {
      return (
        message: 'bk_seating_error'.tr,
        reloadBooking: false,
        blocked: false,
      );
    }
    final code = error.code;
    final restriction =
        seatingRestrictionMessage(code) ??
        switch (error.status) {
          401 => 'bk_sign_in'.tr,
          403 => _seatingText('bk_seating_locked'),
          _ => null,
        };
    if (restriction != null) {
      return (message: restriction, reloadBooking: false, blocked: true);
    }
    if (code == 'BOOKING_CHANGED' || error.message == 'Reload this booking') {
      return (
        message: _seatingText('bk_seating_changed'),
        reloadBooking: true,
        blocked: false,
      );
    }
    final occupied = RegExp(r'^Table (.+) is occupied in POS\.$')
        .firstMatch(error.message)
        ?.group(1);
    final booked = RegExp(r'^Table (.+) is already booked\.$')
        .firstMatch(error.message)
        ?.group(1);
    final message = switch (code) {
      _ when occupied != null => _seatingText('bk_seating_occupied_table', {
        'table': occupied,
      }),
      _ when booked != null => _seatingText('bk_seating_booked_table', {
        'table': booked,
      }),
      'BOOKING_TABLE_OCCUPIED' => _seatingText('bk_occupied_error'),
      'BOOKING_TABLE_UNAVAILABLE' => _seatingText('bk_seating_table_unavailable'),
      _ when error.status == 409 => _seatingText('bk_seating_conflict'),
      _ => 'bk_seating_error'.tr,
    };
    return (message: message, reloadBooking: false, blocked: false);
  }

  String _message(Object e) => switch (e) {
    _ when _apiUnreachable(e) => 'bk_online_required'.tr,
    PosApiError(status: 403, message: 'Bookings unavailable for this branch') =>
      'bk_unavailable'.tr,
    PosApiError(status: 401) => 'bk_sign_in'.tr,
    PosApiError(status: 404, message: 'Booking not found') => 'bk_gone'.tr,
    _ => 'bk_load_error'.tr,
  };

  @override
  void onClose() {
    _badgeScope?.dispose();
    _badgeTimer?.cancel();
    _debounce?.cancel();
    _midnight?.cancel();
    searchInput.dispose();
    super.onClose();
  }
}
