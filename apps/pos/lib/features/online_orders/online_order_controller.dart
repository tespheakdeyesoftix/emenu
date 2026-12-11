import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/seating_labels.dart';

import '../../shared/detail_dialog.dart' show usesFullScreenDetail;
import '../../shared/dialog_action_bar.dart';
import '../../core/pos_api.dart';
import '../register/register_controller.dart';
import '../sales/sale/sale_service.dart';
import '../sales/table/widgets/table_bills_dialog.dart';
import 'online_order_service.dart';
import 'online_order_model.dart';
import 'online_order_mapping.dart';
import 'widgets/online_order_detail_dialog_widget.dart';

part 'online_order_method.dart';

enum OnlineOrderDetailResult { close, review, sell, bill }

class OnlineOrderController extends GetxController {
  OnlineOrderController(this.service);
  final OnlineOrderService service;
  bool _viewingDetail = false;
  final tableFilter = ''.obs, statusFilter = 'submitted'.obs;
  final tableView = false.obs, busy = false.obs;
  List<OnlineOrder> get filtered => service.orders
      .where(
        (order) =>
            (statusFilter.value.isEmpty ||
                order.status == statusFilter.value) &&
            ('${order.table} ${order.data['table_label'] ?? ''}'
                .toLowerCase()
                .contains(tableFilter.value.trim().toLowerCase())),
      )
      .toList();
}
