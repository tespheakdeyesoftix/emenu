import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/register_history_scope.dart';
import '../../core/register_access.dart';
import '../../core/register_authority.dart';
import '../../core/register_database.dart';
import '../notifications/recent_activity.dart';

/// Register infrastructure used by sales, shared by standalone and paired tills.
abstract interface class SalesRegister {
  static const sellTab = 0, historyTab = 1, tablesTab = 3;

  RegisterDatabase get database;
  RegisterAccess get access;
  PosApi get api;
  Rxn<RegisterInstallation> get installation;
  Rxn<RegisterOperator> get operator;
  Rxn<Json> get snapshot;
  RxBool get busy;
  RxBool get commandPending;
  RxBool get paired;
  RxBool get online;
  RxnString get message;
  RxInt get tab;
  RxList<HeldBill> get heldBills;
  RxList<(LocalSale, SaleOutboxData)> get pending;
  Json get context;
  Json get config;
  Json get operatingContext;
  DateTime get currentTime;
  Future<Json> readLocalTherapists();
  List<Json> get products;
  List<Json> get tables;
  List<Json> get customers;
  bool get storeOperations;
  bool get storeAuthorityPending;
  bool get directOnlineSales;
  RxInt get saleRefreshRevision;
  bool get hasActiveOperator;
  bool get canAccessSettings;
  bool get needsOperatingSetup;

  Future<List<HeldBill>> readPendingBills(
    String profileId,
    String operatorId,
    Set<String> ids,
  );
  Future<Json> readSalesHistory(
    String operatorId, {
    int? serverPage,
    String? saleId,
  });
  Future<Json> readFilteredSalesHistory(
    String operatorId,
    HistorySelection? selection, {
    int? serverPage,
    List<String>? ids,
  });
  Future<void> run(Future<void> Function() action, {bool showLoading = true});
  Future<bool> reloadMenu();
  Future<bool> reloadProfileSection(ProfileReload scope);
  Future<Json> sendCommand(RegisterAction action, Json body);
  Future<void> refreshAfterStoreOperation();
  Future<void> refreshRegister();
  Future<bool> refreshExchangeRate();
  void wakeSaleSync();
  Future<void> recordRecentActivity(
    RecentActivityType type, {
    required String operatorId,
    required String saleId,
    String? saleNumber,
    String? tableId,
  });
  void showError(Object error);
  void selectTab(int destination);
}
