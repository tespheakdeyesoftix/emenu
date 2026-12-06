import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../core/online_order_store.dart';
import '../../core/pos_api.dart';
import '../../core/register_operating.dart';
import '../register/register_controller.dart';
import 'online_order_api.dart';
import 'online_order_model.dart';
import 'online_order_sound.dart';

class OnlineOrderService extends GetxService with WidgetsBindingObserver {
  static const notificationDuration = Duration(seconds: 10);
  OnlineOrderService(this.register, {this.apiFactory});
  final RegisterController register;
  final OnlineOrderApi Function(RegisterController)? apiFactory;
  final orders = <OnlineOrder>[].obs;
  final localReviews = <Json>[].obs;
  final loading = false.obs, live = false.obs;
  final connectionUnavailable = false.obs;
  final error = RxnString(), syncError = RxnString();
  final notification = Rxn<OnlineOrder>();
  final date = ''.obs;
  OnlineOrderApi? _api;
  WebSocket? _socket;
  Timer? _poll, _dismiss;
  Worker? _scopeWorker;
  String? _scope;
  int _generation = 0;
  Future<void>? _refreshing;
  bool _refreshAgain = false,
      _syncing = false,
      _connecting = false,
      _initial = true;
  final _seen = <String>{};
  OnlineOrderStore get store => OnlineOrderStore(register.database);
  List<OnlineOrder> get awaitingReview {
    final reviewed = {
      for (final review in localReviews)
        if (review['state'] != 'staged') review['order_id'],
    };
    return orders
        .where((o) => o.submitted && !reviewed.contains(o.id))
        .toList();
  }

  int get unaccepted => awaitingReview.length;
  Json? review(String id) =>
      localReviews.where((r) => r['order_id'] == id).firstOrNull;
  String get workingDate {
    final context = register.context;
    final day = context['working_day'] as Map?;
    return day?['business_date'] as String? ??
        registerLocalDate(context, DateTime.now());
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    register.onOnlineOrdersChanged = () => unawaited(refresh());
    register.sales.verifyOnlineOrders = (lines) async {
      final ids = lines
          .where((line) => !line.submitted && line.order['online_order'] is Map)
          .map((line) => line.order['online_order']['id'] as String)
          .toSet();
      for (final id in ids) {
        final order = await detail(id);
        final pending = lines.where(
          (line) => !line.submitted && line.order['online_order']?['id'] == id,
        );
        final valid = pending.every((line) {
          final source = jsonObject(line.order['online_order']);
          final previous = source['previous_decisions'];
          if (previous == null) return order.submitted;
          final baseline = {
            for (final row in jsonRows(previous)) row['id']: row['status'],
          };
          return order.status == 'accepted' &&
              baseline.length == order.products.length &&
              order.products.every(
                (item) => baseline[item['id']] == item['status'],
              ) &&
              order.products.any(
                (item) =>
                    item['id'] == line.order['online_order_product_id'] &&
                    item['status'] == 'rejected',
              );
        });
        if (!valid) {
          throw const FormatException(
            'An online order was already reviewed. Refresh online orders before submitting.',
          );
        }
        if (order.tableId != register.sales.tableId.value) {
          throw const FormatException(
            'Keep this online order on its original table until it is submitted.',
          );
        }
      }
    };
    _scopeWorker = everAll([
      register.installation,
      register.snapshot,
      register.operator,
    ], (_) => unawaited(_checkScope()));
    unawaited(_checkScope());
    _poll = Timer.periodic(const Duration(seconds: 15), (_) async {
      await _checkScope();
      if (_api == null) return;
      unawaited(_connect());
      await refresh();
    });
  }

  Future<void> _checkScope() async {
    final setup = register.installation.value;
    if (setup == null || register.operator.value == null) {
      _scope = null;
      _api = null;
      _generation++;
      unawaited(_socket?.close());
      _socket = null;
      return;
    }
    String nextDate;
    try {
      nextDate = workingDate;
    } catch (_) {
      return;
    }
    final next = '${setup.apiOrigin}|${setup.businessId}';
    final onlineOrdersEnabled = register.posFeatureEnabled('online_order');
    final scope =
        '$next|${setup.branchId}|${setup.profileId}|${register.operator.value!.id}|$nextDate|$onlineOrdersEnabled';
    if (_scope == scope && _api != null) return;
    _scope = scope;
    final generation = ++_generation;
    _api = null;
    unawaited(_socket?.close());
    _socket = null;
    live.value = false;
    connectionUnavailable.value = false;
    _refreshing = null;
    _refreshAgain = false;
    _syncing = false;
    _connecting = false;
    loading.value = false;
    error.value = null;
    syncError.value = null;
    orders.clear();
    localReviews.clear();
    _seen.clear();
    _initial = true;
    notification.value = null;
    date.value = nextDate;
    try {
      final actor = register.operator.value!;
      _api =
          apiFactory?.call(register) ??
          OnlineOrderApi(
            register.api,
            withSession: <T>(Future<T> Function(String) action) =>
                register.access.withSession(
                  register.api,
                  actor.id,
                  action,
                  profileId: setup.profileId,
                ),
          );
      unawaited(_connect());
      await refresh();
    } catch (e) {
      if (!isClosed && generation == _generation) error.value = '$e';
    }
  }

  Future<void> _connect() async {
    final api = _api;
    if (api == null || _socket != null || _connecting || isClosed) return;
    _connecting = true;
    final generation = _generation;
    try {
      final socket = await api.connect();
      if (generation != _generation || isClosed) {
        await socket.close();
        return;
      }
      _socket = socket;
      socket.pingInterval = const Duration(seconds: 20);
      live.value = true;
      void disconnected() {
        if (generation != _generation || isClosed) return;
        _socket = null;
        live.value = false;
      }

      socket.listen(
        (raw) {
          if (generation != _generation || isClosed) return;
          try {
            final event = jsonObject(jsonDecode(raw as String));
            if (event['type'] == 'exchange_rate.changed') {
              unawaited(register.refreshExchangeRate());
              return;
            }
            if (event['type'] == 'sale.changed') {
              final setup = register.installation.value;
              if (event['profile_id'] == setup?.profileId &&
                  event['branch_id'] == setup?.branchId) {
                unawaited(register.refreshOnlineSales());
              }
              return;
            }
            if (event['type'] != 'order.submitted' ||
                !register.posFeatureEnabled('online_order')) {
              return;
            }
            final row = jsonObject(event['order']);
            if ((row['posting_date'] as String? ?? '').compareTo(date.value) <
                    0 ||
                row['branch_id'] != register.installation.value?.branchId) {
              return;
            }
            final order = OnlineOrder({...row, 'status': 'submitted'});
            if (!_seen.contains(order.id)) orders.insert(0, order);
            _announce(order);
            unawaited(refresh());
          } catch (_) {
            /* Ignore unsupported event frames. */
          }
        },
        onDone: disconnected,
        onError: (Object _) => disconnected(),
        cancelOnError: true,
      );
      // Reconcile orders placed between starting the HTTP read and subscribing.
      unawaited(refresh());
      unawaited(register.refreshOnlineSales());
    } catch (_) {
      if (generation == _generation && !isClosed) live.value = false;
      // HTTP polling remains available when a proxy cannot upgrade WebSockets.
    } finally {
      if (generation == _generation) _connecting = false;
    }
  }

  void _announce(OnlineOrder order) {
    if (!_seen.add(order.id)) return;
    notification.value = order;
    if (register.canShowOnlineOrders) {
      unawaited(OnlineOrderSound.play());
    }
    _dismiss?.cancel();
    _dismiss = Timer(notificationDuration, () => notification.value = null);
  }

  Future<void> refresh() {
    if (!register.posFeatureEnabled('online_order')) return Future.value();
    final running = _refreshing;
    if (running != null) {
      _refreshAgain = true;
      return running;
    }
    final generation = _generation;
    Future<void> read() async {
      do {
        _refreshAgain = false;
        await _readOrders();
      } while (_refreshAgain && generation == _generation && !isClosed);
    }

    return _refreshing = read().whenComplete(() {
      if (generation == _generation) _refreshing = null;
    });
  }

  Future<void> _readOrders() async {
    final api = _api;
    final setup = register.installation.value;
    if (api == null || setup == null || isClosed) return;
    loading.value = true;
    final generation = _generation;
    try {
      await syncReviews();
      if (generation != _generation || isClosed) return;
      final lists = await Future.wait([
        api.list(date: date.value, branchId: setup.branchId),
        if (register.canShowOnlineOrders)
          api.list(
            date: date.value,
            branchId: setup.branchId,
            earlierPending: true,
          ),
      ]);
      final rows = lists.expand((list) => list).toList();
      final reviews = await store.records(
        setup.businessId,
        orderIds: rows.map((o) => o.id).toSet(),
      );
      if (generation != _generation || isClosed) return;
      localReviews.assignAll(reviews);
      for (final row in rows) {
        if (_initial || !row.submitted || row.date.compareTo(date.value) < 0) {
          _seen.add(row.id);
        } else {
          _announce(row);
        }
      }
      _initial = false;
      rows.sort(
        (a, b) =>
            '${b.data['submitted_at']}'.compareTo('${a.data['submitted_at']}'),
      );
      orders.assignAll(rows);
      final alert = notification.value;
      if (alert != null &&
          !_refreshAgain &&
          !awaitingReview.any((order) => order.id == alert.id)) {
        _dismiss?.cancel();
        notification.value = null;
      }
      connectionUnavailable.value = false;
      error.value = null;
    } catch (e) {
      if (generation == _generation && !isClosed) {
        connectionUnavailable.value =
            e is PosApiError && e.code == OnlineOrderApi.internetRequiredCode;
        error.value = '$e';
      }
    } finally {
      if (generation == _generation && !isClosed) {
        loading.value = false;
      }
    }
  }

  Future<void> syncReviews() async {
    final api = _api;
    final setup = register.installation.value;
    if (api == null ||
        setup == null ||
        _syncing ||
        isClosed ||
        !register.posFeatureEnabled('online_order')) {
      return;
    }
    _syncing = true;
    final generation = _generation;
    try {
      final rows = await store.records(setup.businessId, state: 'pending');
      String? failure;
      for (final row in rows.where((r) => r['state'] == 'pending')) {
        if (generation != _generation || isClosed) return;
        try {
          await api.update(row['order_id'] as String, {
            for (final entry in jsonObject(row['review']).entries)
              if (!entry.key.startsWith('_')) entry.key: entry.value,
          });
          await store.acknowledge(setup.businessId, row['order_id'] as String);
        } catch (e) {
          failure = '$e';
        }
      }
      final latest = await store.records(
        setup.businessId,
        orderIds: orders.map((o) => o.id).toSet(),
      );
      if (generation == _generation && !isClosed) {
        localReviews.assignAll(latest);
        syncError.value = failure;
      }
    } catch (e) {
      if (generation == _generation && !isClosed) syncError.value = '$e';
    } finally {
      if (generation == _generation) _syncing = false;
    }
  }

  Future<OnlineOrder> detail(String id) async {
    if (!register.posFeatureEnabled('online_order')) {
      throw const FormatException('POS_FEATURE_DISABLED');
    }
    final api = _api;
    if (api == null) {
      throw const FormatException('Sign in to load online orders.');
    }
    final OnlineOrder result;
    try {
      result = await api.detail(id);
      if (api == _api && !isClosed) connectionUnavailable.value = false;
    } on PosApiError catch (e) {
      if (api == _api &&
          !isClosed &&
          e.code == OnlineOrderApi.internetRequiredCode) {
        connectionUnavailable.value = true;
        error.value = '$e';
      }
      rethrow;
    }
    if (api != _api ||
        result.date.isEmpty ||
        (result.date.compareTo(date.value) < 0 &&
            !(result.submitted &&
                register.canShowOnlineOrders)) ||
        result.data['branch_id'] != register.installation.value?.branchId) {
      throw const FormatException(
        'This order is before the current POS working date or belongs to another branch.',
      );
    }
    return result;
  }

  Future<void> cancel(OnlineOrder order) async {
    final setup = register.installation.value!;
    final records = await store.records(setup.businessId, orderIds: {order.id});
    if (records.any((r) => r['order_id'] == order.id) ||
        register.sales.cart.any(
          (line) => line.order['online_order']?['id'] == order.id,
        )) {
      throw const FormatException(
        'This order is in POS. Remove its unsubmitted items from the bill before rejecting it.',
      );
    }
    final current = await detail(order.id);
    if (!current.submitted) {
      throw const FormatException('This order has already been reviewed.');
    }
    await _api!.update(order.id, {'status': 'cancelled'});
    await refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_connect());
      unawaited(refresh());
    }
  }

  @override
  void onClose() {
    register.onOnlineOrdersChanged = null;
    register.sales.verifyOnlineOrders = null;
    ++_generation;
    _poll?.cancel();
    _dismiss?.cancel();
    _scopeWorker?.dispose();
    unawaited(_socket?.close());
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }
}
