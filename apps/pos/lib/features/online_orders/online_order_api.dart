import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/api_endpoint.dart';
import 'online_order_model.dart';

typedef OnlineOrderSession = Future<T> Function<T>(
  Future<T> Function(String token) action,
);

/// Uses the same renewable operator/device session as the rest of native POS.
class OnlineOrderApi {
  OnlineOrderApi(this.api, {required this.withSession});
  final PosApi api;
  final OnlineOrderSession withSession;
  static const path = ApiEndpoint.onlineOrders;
  static const internetRequiredCode = 'online_internet_required';
  PosApiError get _internetRequired =>
      PosApiError(0, internetRequiredCode, internetRequiredCode.tr);
  Future<Json> _request(
    String method,
    String path, {
    Json? body,
    Map<String, String>? query,
  }) async {
    // Verify access to the actual online-order server. A till can still be
    // connected to its local store while its internet connection is down.
    try {
      return await withSession(
        (token) => api.request(
          path,
          method: method,
          body: body,
          query: query,
          token: token,
        ),
      );
    } on PosApiError catch (error) {
      if (error.status == 0) throw _internetRequired;
      rethrow;
    } on SocketException {
      throw _internetRequired;
    } on TimeoutException {
      throw _internetRequired;
    }
  }

  Future<List<OnlineOrder>> list({
    required String date,
    required String branchId,
    bool earlierPending = false,
  }) async {
    final result = <String, OnlineOrder>{};
    for (var page = 1; ; page++) {
      final response = await _request(
        'GET',
        path,
        query: {
          if (earlierPending)
            'status': 'submitted'
          else
            'posting_date_from': date,
          'branch_id': branchId,
          'page': '$page',
          'page_size': '100',
        },
      );
      for (final row in jsonRows(response['orders'])) {
        final order = OnlineOrder(row);
        if (row['branch_id'] != branchId || order.date.isEmpty) continue;
        final earlier = order.date.compareTo(date) < 0;
        if (earlierPending ? earlier && order.submitted : !earlier) {
          result[order.id] = order;
        }
      }
      if (response['has_more'] != true) break;
      if (page >= 1000) {
        throw const FormatException(
          'Too many online orders. Narrow the business scope.',
        );
      }
    }
    return result.values.toList();
  }

  Future<OnlineOrder> detail(String id) async => OnlineOrder.detail(
    await _request('GET', '$path/${Uri.encodeComponent(id)}'),
  );
  Future<void> update(String id, Json review) async {
    await _request('PATCH', '$path/${Uri.encodeComponent(id)}', body: review);
  }

  Future<WebSocket> connect() => withSession((token) async {
    try {
      return await WebSocket.connect(
        api.origin
            .replace(
              scheme: api.origin.scheme == 'https' ? 'wss' : 'ws',
              path: '${ApiEndpoint.prefix}${ApiEndpoint.onlineOrderEvents}',
            )
            .toString(),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
    } on WebSocketException catch (error) {
      if (error.message.contains('401')) {
        throw const PosApiError(
          401,
          'SESSION_EXPIRED',
          'Sign in to refresh online orders.',
        );
      }
      rethrow;
    }
  });
}
