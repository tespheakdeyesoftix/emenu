import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../manage_catalog_tree_controller.dart';

class ManageCategoryController extends ManageCatalogTreeController {
  ManageCategoryController(super.service) : super(menus: false);

  final supportsEdits = RxnBool();
  final readOnly = false.obs;
  List<Json> revenueGroups = [];
  List<Json> productCodeSeries = [];

  bool get canEdit =>
      service.allowed &&
      supportsEdits.value == true &&
      !readOnly.value &&
      (service.register.snapshot.value?['context'] as Map?)?['read_only'] !=
          true;

  @override
  Future<Json> fetchTree() => service.categoryManagement();

  @override
  void applyOptions(Json response) {
    revenueGroups = jsonRows(response['revenue_groups']);
    productCodeSeries = jsonRows(response['product_code_series']);
    readOnly.value = response['read_only'] == true;
    supportsEdits.value = response['category_management'] == true;
  }

  Future<void> reloadAfterEdit() async {
    if (isClosed || !service.allowed) return;
    await load();
    if (!isClosed && service.allowed) await service.register.reloadMenu();
  }
}
