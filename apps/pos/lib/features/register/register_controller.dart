import '../../core/user_permissions.dart';
import '../../core/device_mode.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../sales/sale/cart_line.dart';
import '../sales/sale/online_sale_commands.dart';
import '../sales/sale/sale_service.dart';
import '../sales/sales_register.dart';
import '../../core/api_endpoint.dart';
import '../../core/business_registers.dart';
import '../../core/online_order_store.dart';
import '../../core/pos_api.dart';
import '../../core/register_history_scope.dart';
import '../../core/pricing.dart';
import '../../core/register_access.dart';
import '../../core/register_authority.dart';
import '../../core/register_therapists.dart';
import '../../core/register_database.dart';
import '../../core/register_directory.dart';
import '../../core/register_network.dart';
import '../../core/register_shift_reports.dart';
import '../../core/telegram_notifications.dart';
import '../../core/telegram_receipts.dart';
import '../../core/telegram_shift_reports.dart';
import '../../global.dart';
import '../notifications/recent_activity.dart';
import '../../helpers/helper.dart' show tableLabel;
import '../sales/sale/sale_sync.dart';
import '../printing/receipt_assets.dart';
import '../printing/kitchen_dispatcher.dart';
import '../printing/kitchen_order_store.dart';
import '../printing/receipt_printer.dart';
import '../shifts/shift_report_printing.dart';

export '../sales/sale/cart_line.dart' show CartLine;

part 'online_sale_methods.dart';

enum RegisterStage {
  loading,
  activation,
  needsPosProfile,
  locked,
  selectProfile,
  ready,
}

class RegisterController extends GetxController
    with WidgetsBindingObserver
    implements SalesRegister {
  RegisterController(
    this.database, {
    RegisterAccess? access,
    this.businessRegisters,
    this.openBusiness,
    this._now = DateTime.now,
  }) : access = access ?? RegisterAccess(database),
       authority = RegisterAuthority(database);

  @override
  final RegisterDatabase database;
  @override
  final RegisterAccess access;
  final RegisterAuthority authority;
  final BusinessRegisters? businessRegisters;
  final Future<RegisterController> Function(
    String key,
    String slug,
    String origin,
  )?
  openBusiness;
  late final _kitchen = KitchenDispatcher(database);
  late final telegramNotifications = TelegramNotifications(database);
  late final network = RegisterNetwork(authority, access, onError: showError);
  final stage = RegisterStage.loading.obs;
  final deviceMode = DeviceMode.pos.obs;
  final recentActivityStore = RecentActivityStore();
  final recentActivityRevision = 0.obs;
  bool get mobileOrderMode => deviceMode.value == DeviceMode.mobileOrder;
  @override
  bool get hasActiveOperator => operator.value?.accessRevoked == false;
  @override
  bool get canAccessSettings =>
      hasActiveOperator && operator.value?.role == 'owner';
  static const _manageRoles = {'owner', 'manager'};

  bool posFeatureEnabled(String feature) {
    final settings = snapshot.value?['context']?['pos_feature_setting'] as Map?;
    return settings?[feature] != false;
  }

  bool get canShowOnlineOrders =>
      posFeatureEnabled('online_order') &&
      snapshot.value != null &&
      config['accept_online_order'] == true;

  Map? get _businessClassification {
    final business = snapshot.value?['context']?['business'];
    return business is Map ? business : null;
  }

  bool get usesRoomLabels =>
      _businessClassification?['business_type'] == 'Spa & Massage';

  bool get canShowTherapists =>
      hasActiveOperator &&
      usesRoomLabels &&
      _businessClassification?['business_type_group'] == 'health_beauty';

  bool get canManageProducts {
    final actor = operator.value;
    if (!posFeatureEnabled('manage') ||
        mobileOrderMode ||
        stage.value != RegisterStage.ready ||
        actor == null ||
        actor.accessRevoked ||
        !_manageRoles.contains(actor.role)) {
      return false;
    }
    // The shared profile can still contain the previous cashier after a PIN switch.
    final profileActor = snapshot.value?['context']?['operator'];
    return profileActor is! Map ||
        profileActor['id'] != actor.id ||
        !profileActor.containsKey('role') ||
        _manageRoles.contains(profileActor['role']);
  }

  Future<void> loadDeviceMode() async {
    deviceMode.value = DeviceMode.parse(
      await access.vault.storage.read(key: DeviceMode.storageKey),
    );
  }

  Future<void> setDeviceMode(DeviceMode mode) async {
    if (!canAccessSettings) throw const FormatException('PERMISSION_DENIED');
    if (busy.value || commandPending.value) {
      throw const FormatException('device_mode_busy');
    }
    await access.vault.storage.write(
      key: DeviceMode.storageKey,
      value: mode.value,
    );
    deviceMode.value = mode;
    if (mobileOrderMode &&
        (tab.value == historyTab ||
            tab.value == shiftTab ||
            tab.value == manageTab)) {
      tab.value = landingTab;
    }
    // Invalidate subscriptions that also serve the pending-order desk.
    snapshot.refresh();
  }

  void requirePosMode() {
    if (mobileOrderMode) throw const FormatException('device_mode_order_only');
  }

  PendingBusiness? pendingBusiness;
  @override
  final busy = false.obs;
  @override
  final online = false.obs;
  @override
  final paired = false.obs;
  final hosting = false.obs;
  @override
  final commandPending = false.obs;
  final storeSyncHead = Rxn<StoreOperatingEvent>();
  final workingDayAndShiftSyncing = false.obs;
  final shiftRefreshRevision = 0.obs;
  @override
  final saleRefreshRevision = 0.obs;
  @override
  final message = RxnString();
  @override
  final installation = Rxn<RegisterInstallation>();
  @override
  final operator = Rxn<RegisterOperator>();
  final staff = <RegisterOperator>[].obs;
  final pinConfigured = false.obs;
  bool offerPinSetup = false;
  @override
  final snapshot = Rxn<Json>();
  static const sellTab = SalesRegister.sellTab,
      historyTab = SalesRegister.historyTab,
      shiftTab = 2,
      tablesTab = SalesRegister.tablesTab,
      profileTab = 4,
      customersTab = 5,
      settingsTab = 6,
      miniAppsTab = 7,
      onlineOrdersTab = 8,
      manageTab = 9,
      bookingsTab = 10,
      therapistsTab = 11;
  @override
  final tab = sellTab.obs;
  @override
  final pending = <(LocalSale, SaleOutboxData)>[].obs;
  @override
  final heldBills = <HeldBill>[].obs;
  final _onlineBills = <String, HeldBill>{};
  final _closedOnlineBills = <String>{};
  List<HeldBill> _localBills = const [];

  // Shared register entry points keep existing shift, access and device flows
  // using the same sales state as the GetX sales feature.
  late final sales = SaleService(this);
  @override
  PosApi get api => _api!;
  void Function()? onOnlineOrdersChanged;
  @override
  void wakeSaleSync() {
    unawaited(_sync?.wake());
    onOnlineOrdersChanged?.call();
  }

  RxList<CartLine> get cart => sales.cart;
  RxnString get tableId => sales.tableId;
  RxnString get tableGroupId => sales.tableGroupId;
  RxnInt get guestCover => sales.guestCover;
  RxnString get customerId => sales.customerId;
  Json get quoteConfig => sales.quoteConfig;
  Json get business => sales.business;
  String get currency => sales.currency;
  String get exchangeRate => sales.exchangeRate;
  List<Json> get quotePaymentTypes => sales.quotePaymentTypes;
  String get tableMode => sales.tableMode;
  bool get cartEditable => sales.cartEditable;
  bool get supportsCartLineEdits => sales.supportsCartLineEdits;
  bool get hasCartDraft => sales.hasCartDraft;
  bool get promptGuestCover => sales.promptGuestCover;
  BillTotals totalOf(CartLine line) => sales.totalOf(line);
  int get cartTotal => sales.cartTotal;
  void selectTable(String? id, {int? cover}) =>
      sales.selectTable(id, cover: cover);
  Future<void> openTable(String id, {int? cover}) =>
      sales.openTable(id, cover: cover);
  bool hasParkedTable(String id) => sales.hasParkedTable(id);
  bool canAssignTable(String id) => sales.canAssignTable(id);
  String tableStatus(Json table) => sales.tableStatus(table);
  void selectCustomer(String? id) => sales.selectCustomer(id);
  Future<void> discardCart() => sales.discardCart();
  bool isHeldTable(String id) => sales.isHeldTable(id);
  Future<bool> holdCart({String tableStatus = 'hold'}) =>
      sales.holdCart(tableStatus: tableStatus);
  Future<bool> openHeldBillFromHistory(HeldBill bill) =>
      sales.openHeldBillFromHistory(bill);
  void resumeBill(HeldBill bill) => sales.resumeBill(bill);
  Future<bool> discardBill(HeldBill bill, {required String reason}) =>
      sales.discardBill(bill, reason: reason);
  void add(CartLine line) {
    sales.add(line);
  }

  void quantity(int index, int amount) => sales.quantity(index, amount);
  CartLine? replaceCartLine(CartLine original, CartLine replacement) =>
      sales.replaceCartLine(original, replacement);
  CartLine? reorderCartLine(CartLine line) => sales.reorderCartLine(line);
  Json? cartCatalogProduct(CartLine line) => sales.cartCatalogProduct(line);
  Future<void> checkout(List<Json> payments) async {
    await sales.checkout(payments);
  }

  bool canReverseSale(LocalSale sale) => sales.canReverseSale(sale);
  Future<void> reverseSale(
    LocalSale sale,
    String reason,
    Json expectedContext,
  ) => sales.reverseSale(sale, reason, expectedContext);

  PosApi? _api;
  SaleSync? _sync;
  StreamSubscription<List<(LocalSale, SaleOutboxData)>>? _sales;
  StreamSubscription<List<HeldBill>>? _heldSales;
  StreamSubscription<Json?>? _profileState;
  String? _watchedProfileId;
  StreamSubscription<StoreOperatingEvent?>? _storeEvents;
  Timer? _refreshTimer;
  Timer? _storeTimer;
  Timer? _signInExpiryTimer;
  DateTime? _signInExpiresAt;
  final DateTime Function() _now;
  @override
  DateTime get currentTime => _now();
  static const _signInLifetime = Duration(hours: 12);
  bool _refreshing = false;
  bool _refreshingOnlineSales = false;
  bool _refreshOnlineSalesAgain = false;
  int _onlineTablesRevision = 0;
  Completer<void>? _refreshFinished;
  int _operatingRevision = 0;

  final _userPermissions = <String, Json>{};

  Future<void> loadUserPermissions(String id) async {
    _userPermissions[id] = await database.operatorPermissions(
      installation.value!.profileId,
      id,
    );
  }

  @override
  Json get context {
    final data = {
      ...jsonObject(snapshot.value!['context']),
      '_device_mode': deviceMode.value.value,
    };
    final actor = jsonObject(data['operator'] ?? const {});
    final current = operator.value;
    if (current == null || actor['id'] == current.id) return data;
    return {
      ...data,
      'operator': {
        'id': current.id,
        'name': current.displayName,
        'role': current.role,
        'permissions':
            _userPermissions[current.id] ?? const <String, dynamic>{},
      },
    };
  }

  @override
  Json get operatingContext =>
      registerOperatingContext(context, DateTime.now());
  @override
  bool get storeOperations =>
      snapshot.value != null && context['store_operations'] == true;
  @override
  bool get storeAuthorityPending =>
      snapshot.value != null && context['store_authority_pending'] == true;
  @override
  bool get directOnlineSales => !paired.value && !storeOperations;
  bool get supportsShiftManagement =>
      (context['capabilities'] as Map?)?['shift_management'] == true;
  bool get supportsStoreShiftManagement =>
      storeOperations &&
      (!paired.value || context['store_shift_management'] == true);
  @override
  Json get config => jsonObject(jsonObject(context['profile'])['config']);
  @override
  List<Json> get products => sales.products;
  @override
  List<Json> get tables {
    final tables = jsonRows(snapshot.value!['tables']);
    if (!posFeatureEnabled('booking')) {
      for (final table in tables) {
        table.remove('booking');
        table.remove('booking_arrival_at');
        table.remove('booking_pax');
        if (table['status'] == 'booked') table['status'] = 'available';
      }
    }
    return tables;
  }

  @override
  List<Json> get customers => jsonRows(snapshot.value!['customers']);
  List<Json> get paymentTypes => jsonRows(context['payment_types']);
  bool allowsAction(String permission) =>
      allowsUserAction(context, operator.value?.role ?? "", permission);

  bool get canEditPosUsername =>
      operator.value != null &&
      (context['capabilities'] as Map?)?['staff_usernames'] == true;
  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    WindowsReceiptPrinter.coordinate = network.withPrinterTurn;
    unawaited(_kitchen.start(showError).catchError((Object e) => showError(e)));
    _storeEvents = database.watchStoreEventHead().listen(
      (event) => storeSyncHead.value = event,
      onError: (Object error) => showError(error),
    );
    _refreshTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (stage.value == RegisterStage.ready && !busy.value) {
        if (!paired.value) {
          unawaited(refreshRegister());
        } else if (context['capabilities']?['exchange_rate_settings'] == true) {
          unawaited(refreshExchangeRate());
        }
      }
    });
    _storeTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (stage.value != RegisterStage.ready || busy.value) return;
      _deliverTelegram();
      if (paired.value) {
        unawaited(refreshRegister());
      } else if (directOnlineSales && commandPending.value) {
        unawaited(refreshRegister());
      } else if (storeOperations && network.host != null) {
        final active = operator.value;
        final setup = installation.value;
        final api = _api;
        if (active != null && setup != null && api != null) {
          network.syncBookingDrafts(api, active.id, setup.profileId);
        }
      }
    });
  }

  Future<void>? _telegramDelivery;
  final _telegramRetryAfter = <String, DateTime>{};

  void _deliverTelegram() {
    final setup = installation.value;
    final active = operator.value;
    final api = _api;
    if (_stopping != null ||
        _telegramDelivery != null ||
        setup == null ||
        active == null ||
        active.accessRevoked ||
        api == null) {
      return;
    }
    final profileId = setup.profileId;
    final retryAt = _telegramRetryAfter[profileId];
    if (retryAt != null && _now().isBefore(retryAt)) return;

    _telegramDelivery = telegramNotifications
        .deliverNext(
          profileId: profileId,
          isCurrent: () =>
              _stopping == null &&
              stage.value == RegisterStage.ready &&
              identical(operator.value, active) &&
              installation.value?.profileId == profileId &&
              installation.value?.businessId == setup.businessId,
          readCredentials: () =>
              _readTelegramCredentials(api, active.id, profileId),
          canRenderReceipt: () => !busy.value,
          readReport: readShiftManagement,
          manager: shiftManager(active.role),
        )
        .then<void>(
          (retry) {
            if (retry == null) {
              _telegramRetryAfter.remove(profileId);
            } else {
              _telegramRetryAfter[profileId] = _now().add(retry);
            }
          },
          onError: (Object _) {
            _telegramRetryAfter[profileId] = _now().add(
              const Duration(seconds: 30),
            );
          },
        )
        .whenComplete(() => _telegramDelivery = null);
  }

  Future<Json> _readTelegramCredentials(
    PosApi api,
    String operatorId,
    String profileId,
  ) => access.withSession(
    api,
    operatorId,
    (token) => api.request(ApiEndpoint.telegramNotifications, token: token),
    profileId: profileId,
  );

  Future<void> sendTelegramTest(
    TelegramCloseEvent event, {
    TelegramSaleDelivery saleDelivery = const TelegramSaleDelivery(),
    TelegramReportDelivery reportDelivery = const TelegramReportDelivery(),
  }) async {
    final setup = installation.value;
    final active = operator.value;
    final api = _api;
    const unavailable = FormatException('telegram_template_unavailable');
    if (_stopping != null ||
        !canAccessSettings ||
        setup == null ||
        active == null ||
        api == null ||
        snapshot.value == null) {
      throw unavailable;
    }
    final settings = PosTelegramSettings.fromContext(context);
    if (!settings.events.contains(event)) throw unavailable;

    await telegramNotifications.sendTest(
      event: event,
      currency: context['business']?['currency'] == 'KHR' ? 'KHR' : 'USD',
      saleDelivery: saleDelivery,
      reportDelivery: reportDelivery,
      context: context,
      apiOrigin: setup.apiOrigin,
      chatId: settings.chatId,
      readCredentials: () =>
          _readTelegramCredentials(api, active.id, setup.profileId),
      isCurrent: () =>
          _stopping == null &&
          canAccessSettings &&
          identical(_api, api) &&
          operator.value?.id == active.id &&
          installation.value == setup,
    );
  }

  @override
  void onReady() {
    super.onReady();
    unawaited(initialLoad);
  }

  late final Future<void> initialLoad = initializeRegister();

  Future<void> initializeRegister() => run(() async {
    await loadDeviceMode();
    installation.value = await database.installation();
    await sales.loadScreenSettings();
    await refreshPinStaff();
    final setup = installation.value;
    if (setup == null) {
      pendingBusiness = await database.readPendingBusiness();
      stage.value = pendingBusiness == null
          ? RegisterStage.activation
          : RegisterStage.needsPosProfile;
    } else {
      await connectToApi(setup.apiOrigin);
      if (!await _restoreSignIn(setup)) stage.value = RegisterStage.locked;
    }
  }, showLoading: false);

  Future<bool> _restoreSignIn(RegisterInstallation setup) async {
    final saved = await access.rememberedSignIn(setup);
    if (saved == null) return false;
    if (!saved.expiresAt.isAfter(_now())) {
      await access.forgetRememberedSignIn();
      message.value = 'register_session_expired';
      return false;
    }
    final actor = await database.operatorById(saved.operatorId);
    final cached = await database.readSnapshot(setup.profileId);
    if (actor == null ||
        actor.accessRevoked ||
        !await access.hasProfileAccess(actor.id) ||
        cached == null) {
      await access.forgetRememberedSignIn();
      return false;
    }
    await loadSignedInOperator(actor, cached);
    _trackSignInExpiry(saved.expiresAt);
    stage.value = RegisterStage.ready;
    unawaited(refreshRegister());
    return true;
  }

  Future<void> loadSignedInOperator(RegisterOperator actor, Json cached) async {
    final hasPin = await access.hasPin(actor.id);
    await loadUserPermissions(actor.id);
    operator.value = actor;
    pinConfigured.value = hasPin;
    offerPinSetup = false;
    applyProfileSnapshot(cached);
    await sales.loadCart(actor);
    tab.value = landingTab;
  }

  Future<void> rememberSignIn({
    DateTime? passwordExpiresAt,
    bool keepExistingDeadline = false,
  }) async {
    final setup = installation.value!;
    final actor = operator.value!;
    var expiresAt = keepExistingDeadline && _signInExpiresAt != null
        ? _signInExpiresAt!
        : _now().add(_signInLifetime);
    if (passwordExpiresAt != null && passwordExpiresAt.isBefore(expiresAt)) {
      expiresAt = passwordExpiresAt;
    }
    _trackSignInExpiry(expiresAt);
    await access.saveRememberedSignIn(setup, actor.id, expiresAt);
  }

  void _trackSignInExpiry(DateTime expiresAt) {
    _signInExpiresAt = expiresAt;
    _scheduleSignInExpiry(expiresAt.difference(_now()));
  }

  void _scheduleSignInExpiry(Duration delay) {
    _signInExpiryTimer?.cancel();
    _signInExpiryTimer = Timer(delay, () => unawaited(checkSignInExpiry()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(checkSignInExpiry());
  }

  Future<void> checkSignInExpiry() async {
    final deadline = _signInExpiresAt;
    if (deadline == null || _stopping != null) return;
    final remaining = deadline.difference(_now());
    if (remaining > Duration.zero || busy.value) {
      _scheduleSignInExpiry(
        remaining > Duration.zero ? remaining : const Duration(seconds: 1),
      );
    } else if (stage.value == RegisterStage.ready) {
      await run(() async {
        try {
          await sales.flushCart();
          await access.forgetRememberedSignIn();
        } finally {
          if (Get.isRegistered<GetMaterialController>()) {
            Get.key.currentState?.popUntil((route) => route.isFirst);
          }
          _clearOperatorSession(message: 'register_session_expired');
        }
      }, showLoading: false);
    }
  }

  Future<void> connectToApi(String origin) async {
    final api = _api ??= PosApi(origin);
    await sales.loadProductFavorites();
    await network.restore(api);
    paired.value = network.isTill;
    hosting.value = network.host != null;
    if (!network.isTill) {
      await _watchLocalProfile(installation.value!.profileId);
      _sync ??= SaleSync(
        database,
        api,
        (id, profileId, operation) =>
            access.withSession(api, id, operation, profileId: profileId),
        onError: showError,
      )..start();
    }
  }

  Future<void> _watchLocalProfile(String profileId) async {
    if (_watchedProfileId != profileId) {
      _watchedProfileId = profileId;
      await _sales?.cancel();
      await _heldSales?.cancel();
      await _profileState?.cancel();
      _sales = null;
      _heldSales = null;
      _profileState = null;
    }
    _sales ??= database.watchSales(profileId: profileId).listen((sales) {
      if (!paired.value && installation.value?.profileId == profileId)
        pending.assignAll(sales);
    }, onError: showError);
    _heldSales ??= database.watchHeldBills(profileId: profileId).listen((
      bills,
    ) {
      if (!paired.value && installation.value?.profileId == profileId) {
        _localBills = bills;
        _publishHeldBills();
      }
    }, onError: showError);
    _profileState ??= database.watchSnapshot(profileId).listen((state) {
      final existing = snapshot.value;
      if (!paired.value &&
          installation.value?.profileId == profileId &&
          state != null &&
          existing != null &&
          (jsonEncode(existing['context']) != jsonEncode(state['context']) ||
              jsonEncode(existing['tables']) != jsonEncode(state['tables']) ||
              jsonEncode(existing['catalog']) != jsonEncode(state['catalog']) ||
              jsonEncode(existing['customers']) !=
                  jsonEncode(state['customers']))) {
        applyProfileSnapshot(state);
      }
    }, onError: showError);
  }

  @override
  void showError(Object error) {
    message.value = switch (error) {
      PosApiError() => error.code,
      FormatException() => error.message,
      _ => 'LOCAL_ERROR',
    };
  }

  @override
  Future<void> run(
    Future<void> Function() action, {
    bool showLoading = true,
  }) async {
    if (busy.value) return;
    busy.value = true;
    message.value = null;
    LoadingHandle? loading;
    try {
      if (showLoading && !app.isLoading) loading = await app.showLoading();
      await action();
    } catch (error) {
      showError(error);
    } finally {
      loading?.close();
      busy.value = false;
    }
  }

  String _usernameCacheKey(String businessId, String id) =>
      'emenu.pos.username.$businessId.$id';

  Future<void> _applyOwnDisplayName(
    String id,
    String profileId,
    Json row,
  ) async {
    final name = row['display_name'];
    if (name is! String ||
        operator.value?.id != id ||
        installation.value?.profileId != profileId ||
        operator.value!.displayName == name) {
      return;
    }
    await database.updateOperatorDisplayName(id, name);
    if (operator.value?.id != id || installation.value?.profileId != profileId)
      return;
    operator.value = operator.value!.copyWith(displayName: name);
    final index = staff.indexWhere((actor) => actor.id == id);
    if (index >= 0) staff[index] = staff[index].copyWith(displayName: name);
  }

  Future<String?> loadOwnUsername() async {
    final setup = installation.value!;
    final id = operator.value!.id;
    final key = _usernameCacheKey(setup.businessId, id);
    try {
      final api = _api!;
      final row = await access.withSession(
        api,
        id,
        (token) => api.request(ApiEndpoint.ownUsername, token: token),
        profileId: setup.profileId,
      );
      if (row['user_id'] != id) {
        throw const FormatException('WRONG_REGISTER_SESSION');
      }
      final username = row['username'] as String?;
      await _applyOwnDisplayName(id, setup.profileId, row);
      await access.vault.write(key: key, value: username ?? '');
      return username;
    } on PosApiError catch (error) {
      if (!error.transient) rethrow;
      final cached = await access.vault.read(key: key);
      if (cached == null) rethrow;
      return cached.isEmpty ? null : cached;
    }
  }

  Future<Json?> saveOwnProfile(
    String expectedOperatorId, {
    String? username,
    String? displayName,
  }) async {
    Json? saved;
    await run(() async {
      final id = operator.value?.id;
      if (id == null || id != expectedOperatorId || !canEditPosUsername) {
        throw const FormatException('PERMISSION_DENIED');
      }
      final api = _api!;
      final setup = installation.value!;
      final commandId = const Uuid().v4();
      final Json result;
      try {
        result = await access.withSession(
          api,
          id,
          (token) => api.request(
            displayName == null
                ? ApiEndpoint.ownUsername
                : ApiEndpoint.ownProfile,
            method: 'PUT',
            token: token,
            commandId: commandId,
            body: {
              if (username != null)
                'username': username.trim().isEmpty ? null : username.trim(),
              if (displayName != null) 'display_name': displayName.trim(),
            },
          ),
          profileId: setup.profileId,
        );
      } on PosApiError catch (error) {
        if (displayName != null && error.status == 404) {
          throw const FormatException('SERVER_UPGRADE_REQUIRED');
        }
        rethrow;
      }
      if (result['user_id'] != id) {
        throw const FormatException('WRONG_REGISTER_SESSION');
      }
      await access.vault.write(
        key: _usernameCacheKey(setup.businessId, id),
        value: result['username'] as String? ?? '',
      );
      await _applyOwnDisplayName(id, setup.profileId, result);
      saved = result;
      message.value = 'profile_changes_saved';
    });
    return saved;
  }

  void applyProfileSnapshot(Json? state) {
    final wasRequired = snapshot.value != null && tableMode == 'required';
    final oldBusiness = snapshot.value?['context']?['business'];
    final profileContext = state?['context'];
    final profileBusiness = profileContext is Map
        ? profileContext['business']
        : null;
    CurrencyFormatting.configure(
      profileBusiness is Map
          ? Map<String, dynamic>.from(profileBusiness)
          : null,
    );
    snapshot.value = state;
    if (stage.value == RegisterStage.ready &&
        oldBusiness is Map &&
        profileBusiness is Map &&
        oldBusiness['id'] != null &&
        oldBusiness['id'] == profileBusiness['id'] &&
        oldBusiness['secondary_exchange_rate'] != null &&
        profileBusiness['secondary_exchange_rate'] != null &&
        (oldBusiness['currency'] != profileBusiness['currency'] ||
            oldBusiness['secondary_exchange_rate'].toString() !=
                profileBusiness['secondary_exchange_rate'].toString())) {
      message.value = 'exchange_rate_updated';
    }
    if (state != null)
      unawaited(
        warmReceiptAssets({
          ...config,
          '_api_origin': installation.value?.apiOrigin,
          '_business_id': installation.value?.businessId,
        }),
      );
    if (state == null || tableMode != 'required') return;
    sales.clearStaleTableSelection(clearEmpty: !wasRequired);
    if (tab.value == sellTab &&
        (sales.needsTableSelection ||
            (!wasRequired && tableId.value != null))) {
      tab.value = tablesTab;
    }
  }

  int get landingTab => tableMode == 'required' ? tablesTab : sellTab;

  bool _canOpenFeatureTab(int destination) => switch (destination) {
    manageTab => canManageProducts,
    bookingsTab => posFeatureEnabled('booking'),
    therapistsTab => canShowTherapists,
    onlineOrdersTab => canShowOnlineOrders,
    _ => true,
  };

  @override
  void selectTab(int destination) {
    if ((destination == settingsTab && !canAccessSettings) ||
        !_canOpenFeatureTab(destination)) {
      message.value = 'PERMISSION_DENIED';
      return;
    }
    if (mobileOrderMode &&
        (destination == historyTab || destination == shiftTab)) {
      message.value = 'device_mode_order_only';
      return;
    }
    if (destination != sellTab && !sales.cancelTableMove()) return;
    tab.value = destination == sellTab && sales.needsTableSelection
        ? tablesTab
        : destination;
  }

  bool get needsWorkingDay =>
      config['working_day_enabled'] == true && context['working_day'] == null;

  bool get needsCashierShift =>
      config['cashier_shift_enabled'] == true &&
      context['cashier_shift'] == null;

  @override
  bool get needsOperatingSetup => needsWorkingDay || needsCashierShift;

  bool get operatingCommandsAvailable =>
      (storeOperations
          ? !paired.value || online.value
          : !paired.value && online.value) &&
      !busy.value &&
      !commandPending.value &&
      !storeAuthorityPending;

  bool get canOpenOperatingSession =>
      !mobileOrderMode &&
      operatingCommandsAvailable &&
      context['read_only'] != true;

  bool get allowsStartingWorkingDay => allowsAction('allow_start_working_day');

  bool get allowsStartingCashierShift =>
      allowsAction('allow_start_cashier_shift');

  String? get shiftOpeningPermissionMessage {
    if (!allowsStartingCashierShift) return 'shift_wait_for_shift_operator';
    if (needsWorkingDay && !allowsStartingWorkingDay) {
      return 'shift_wait_for_day_operator';
    }
    return null;
  }

  Future<bool> openCashierShift(
    Json input, {
    required String businessDate,
  }) async {
    if (busy.value) return false;
    var prepared = false;
    await run(() async {
      requirePosMode();
      await _prepareOperatingAuthority();
      prepared = true;
    }, showLoading: false);
    if (!prepared) return false;
    final operatorId = operator.value?.id;
    final profileId = installation.value?.profileId;
    bool sameRegister() =>
        operatorId != null &&
        operator.value?.id == operatorId &&
        installation.value?.profileId == profileId &&
        snapshot.value != null;

    bool checkOpeningContext() {
      if (!sameRegister() ||
          !canOpenOperatingSession ||
          !needsCashierShift ||
          operatingContext['business_date'] != businessDate) {
        message.value = 'SALE_CONTEXT_CHANGED';
        return false;
      }
      final warning = shiftOpeningPermissionMessage;
      if (warning == null) return true;
      message.value = warning;
      return false;
    }

    if (!checkOpeningContext()) return false;
    if (needsWorkingDay) {
      final opened = await operation(ApiEndpoint.workingDays, {});
      if (!opened && message.value != 'WORKING_DAY_OPEN') return false;
      // Another register may have opened the day, or a refresh may be in flight.
      if (sameRegister() && needsWorkingDay) {
        await _refreshFinished?.future;
        if (sameRegister() && needsWorkingDay) await refreshRegister();
      }
      if (!checkOpeningContext()) return false;
      if (needsWorkingDay) {
        message.value = 'WORKING_DAY_REQUIRED';
        return false;
      }
    }
    return operation(ApiEndpoint.cashierShifts, {
      ...input,
      'day_id': operatingContext['working_day_id'],
    });
  }

  Future<void> refreshPinStaff() async {
    final eligible = <RegisterOperator>[];
    for (final actor in await database.operators()) {
      if (!actor.accessRevoked &&
          await access.hasPin(actor.id) &&
          await access.hasProfileAccess(actor.id)) {
        eligible.add(actor);
      }
    }
    staff.assignAll(eligible);
  }

  Future<bool> configurePin(String pin) async {
    var saved = false;
    await run(() async {
      await access.configurePin(operator.value!.id, pin);
      pinConfigured.value = true;
      await refreshPinStaff();
      saved = true;
    });
    return saved;
  }

  Future<void> lock() => run(() async {
    await sales.flushCart();
    await access.forgetRememberedSignIn();
    _clearOperatorSession();
  });

  void _clearOperatorSession({String? message}) {
    _signInExpiryTimer?.cancel();
    _signInExpiresAt = null;
    sales.clearSession();
    _onlineBills.clear();
    _closedOnlineBills.clear();
    if (!paired.value) _publishHeldBills();
    tab.value = sellTab;
    offerPinSetup = false;
    pinConfigured.value = false;
    tableGroupId.value = null;
    operator.value = null;
    commandPending.value = false;
    this.message.value = message;
    stage.value = RegisterStage.locked;
  }

  Future<void> waitForRegisterRefresh() async {
    await _refreshFinished?.future;
  }

  Future<void> applyOperatorSwitch(
    RegisterOperator next, {
    required int destination,
    required bool keepCart,
  }) async {
    final current = operator.value;
    final setup = installation.value;
    if (stage.value != RegisterStage.ready ||
        current == null ||
        setup == null) {
      throw const FormatException('SIGN_IN_REQUIRED');
    }
    final cached = await database.readSnapshot(setup.profileId);
    if (cached == null) throw const FormatException('SYNC_REQUIRED');
    await loadUserPermissions(next.id);
    final hasPin = await access.hasPin(next.id);

    if (keepCart && next.id != current.id) {
      final parked = await database.parkedTableIds(next.id, setup.profileId);
      await database.handOffCartDraft(current.id, next.id, setup.profileId);
      sales.keepCartAfterOperatorSwitch(parked);
    }
    operator.value = next;
    pinConfigured.value = hasPin;
    offerPinSetup = false;
    if (!keepCart) await sales.loadCart(next);
    applyProfileSnapshot(cached);
    tab.value = _canOpenFeatureTab(destination) ? destination : landingTab;
  }

  /// Fetch the latest quote even when an older notification arrives late.
  @override
  Future<bool> refreshExchangeRate() async {
    final setup = installation.value;
    final active = operator.value;
    if (setup == null || active == null || _api == null) return false;
    bool sameRegister() =>
        !isClosed &&
        stage.value == RegisterStage.ready &&
        installation.value == setup &&
        operator.value?.id == active.id;
    Future<Json> readLatest() => access.withSession(
      api,
      active.id,
      (token) => api.request(ApiEndpoint.exchangeRateSettings, token: token),
      profileId: setup.profileId,
    );
    Completer<void>? refresh;
    try {
      // A till can continue polling its LAN host when the internet is down.
      if (network.isTill) {
        final latest = await readLatest();
        if (!sameRegister() || latest['business_id'] != setup.businessId)
          return false;
        final business = jsonObject(context['business']);
        if (business['currency'] == latest['base_currency'] &&
            business['secondary_exchange_rate'] ==
                latest['secondary_exchange_rate']) {
          return true;
        }
      }
      while (_refreshFinished != null) {
        await _refreshFinished!.future;
      }
      if (!sameRegister()) return false;
      refresh = _refreshFinished = Completer<void>();
      _refreshing = true;
      if (network.isTill) {
        // The host must use the same quote when it accepts this till's bill.
        return await _refreshTillProfile(active, reloadMenu: true);
      }
      final latest = await readLatest();
      if (!sameRegister() || latest['business_id'] != setup.businessId)
        return false;
      final base = latest['base_currency'] as String;
      final rate = latest['secondary_exchange_rate'] as String;
      final business = jsonObject(context['business']);
      if (business['currency'] != base)
        return await _refreshCloudProfile(active);
      return await authority.serialize(() async {
        if (!sameRegister()) return false;
        await database.cacheBusinessExchangeRate(setup.businessId, base, rate);
        final updated = await database.readSnapshot(setup.profileId);
        if (updated == null || !sameRegister()) return false;
        applyProfileSnapshot(updated);
        return true;
      });
    } catch (_) {
      // Offline registers catch up on the next authoritative refresh.
      return false;
    } finally {
      if (refresh != null) {
        _refreshing = false;
        _refreshFinished = null;
        refresh.complete();
      }
    }
  }

  @override
  Future<void> refreshRegister() async {
    final active = operator.value;
    if (_refreshing || active == null || _api == null) return;
    _refreshing = true;
    _refreshFinished = Completer<void>();
    try {
      if (network.isTill) {
        if (!busy.value && commandPending.value) {
          final pending = await database.tillCommand(active.id);
          final resumed = await network.retry(active.id);
          final pendingBody = pending == null
              ? const <String, dynamic>{}
              : jsonObjectFromString(pending.payload);
          final nextTableId = resumed?.nextTableId(pendingBody);
          final reopenedBill = resumed?.reopenedBill(pendingBody);
          if (identical(operator.value, active)) {
            if (reopenedBill != null) {
              sales.applyReopenedBill(
                reopenedBill,
                reason: pendingBody['reason'] as String?,
              );
            } else if (resumed == null ||
                resumed.consumesCart ||
                resumed == RegisterAction.requestTableBills) {
              await sales.loadCart(active);
            }
          }
          if (identical(operator.value, active)) {
            commandPending.value = false;
            if (resumed == RegisterAction.closeDay ||
                resumed == RegisterAction.closeShift) {
              final day = resumed == RegisterAction.closeDay;
              _printClosedReport(
                pendingBody[day ? 'day_id' : 'shift_id'] as String,
                day: day,
              );
            }
            final mergeTarget = pendingBody['merge_target_id'];
            final merged =
                resumed == RegisterAction.hold && mergeTarget is String;
            if (merged && sales.activeBillId == mergeTarget) {
              sales.tableGroupId.value =
                  sales.selectedTable?['group_id'] as String?;
            }
            if (resumed == RegisterAction.hold &&
                reopenedBill == null &&
                !merged &&
                tableMode == 'required' &&
                tab.value == sellTab &&
                nextTableId == null) {
              tab.value = tablesTab;
            }
            message.value = switch (resumed) {
              RegisterAction.requestTableBills => 'BILL_REQUESTED',
              RegisterAction.hold when merged =>
                sales.activeBillId == mergeTarget
                    ? 'BILLS_MERGED'
                    : 'BILL_CHANGED',
              RegisterAction.hold
                  when pendingBody['cancel_print_bill'] == true =>
                'PRINT_BILL_CANCELLED',
              RegisterAction.hold => switch (pendingBody['table_status']) {
                'occupied' => 'ORDER_SAVED',
                'bill_requested' => 'BILL_REQUESTED',
                _ => 'BILL_HELD',
              },
              RegisterAction.checkout => 'SAVED',
              RegisterAction.reverseSale => 'REVERSAL_SAVED',
              _ => message.value,
            };
          }
        }
        await _refreshTillProfile(active);
        return;
      }
      final pendingCommand = await database.tillCommand(active.id);
      if (pendingCommand?.action == OnlineSaleCommands.pendingAction &&
          directOnlineSales &&
          !busy.value) {
        await _recoverOnlineSale(active, pendingCommand!);
      }
      if (pendingCommand?.action == 'cloud_shift' &&
          snapshot.value != null &&
          !storeOperations &&
          jsonObjectFromString(pendingCommand!.payload)['profile_id'] ==
              installation.value?.profileId) {
        await authority.serialize(
          () => _finishCloudShift(pendingCommand, verify: true),
        );
      }
      await _refreshCloudProfile(active);
    } on PosApiError catch (error) {
      online.value = false;
      if (network.isTill && operator.value?.id == active.id) {
        commandPending.value = await database.tillCommand(active.id) != null;
      }
      if (!error.transient) showError(error);
    } catch (error) {
      showError(error);
    } finally {
      _refreshing = false;
      _refreshFinished?.complete();
      _refreshFinished = null;
    }
  }

  @override
  Future<bool> reloadMenu() => _reloadRegister();

  @override
  Future<bool> reloadProfileSection(ProfileReload scope) =>
      _reloadRegister(scope: scope);

  Future<bool> _reloadRegister({ProfileReload? scope}) async {
    var reloaded = false;
    await run(() async {
      // Finish an older poll before fetching the current profile configuration.
      while (_refreshFinished != null) {
        await _refreshFinished!.future;
      }
      final active = operator.value;
      if (active == null || _api == null) {
        throw const FormatException('SIGN_IN_REQUIRED');
      }
      _refreshing = true;
      _refreshFinished = Completer<void>();
      try {
        reloaded = network.isTill
            ? await _refreshTillProfile(
                active,
                reloadMenu: scope == null,
                reload: scope,
              )
            : await _refreshCloudProfile(active, reload: scope);
        if (!reloaded) throw const FormatException('SALE_CONTEXT_CHANGED');
        message.value = switch (scope) {
          ProfileReload.settings => 'register_settings_reloaded',
          ProfileReload.catalog => 'register_catalog_reloaded',
          null => 'MENU_RELOADED',
        };
      } catch (_) {
        online.value = false;
        rethrow;
      } finally {
        _refreshing = false;
        _refreshFinished?.complete();
        _refreshFinished = null;
      }
    });
    return reloaded;
  }

  Future<bool> _refreshTillProfile(
    RegisterOperator active, {
    bool reloadMenu = false,
    ProfileReload? reload,
  }) async {
    final state = await network.state(
      active.id,
      reloadMenu: reloadMenu,
      reload: reload,
    );
    if (operator.value?.id != active.id) return false;
    if (state.snapshot case final data?) {
      if (reload == ProfileReload.catalog) {
        snapshot.value = data;
      } else if (!await _applyRefreshedProfile(active.id, data)) {
        return false;
      }
    }
    if (reload == null) {
      heldBills.assignAll(state.bills);
      pending.assignAll(state.sales);
    }
    online.value = true;
    if (reload != ProfileReload.catalog) shiftRefreshRevision.value++;
    return true;
  }

  Future<bool> _refreshCloudProfile(
    RegisterOperator active, {
    ProfileReload? reload,
  }) async {
    final revision = _operatingRevision;
    final tablesRevision = _onlineTablesRevision;
    final profileId = installation.value!.profileId;
    final api = _api!;
    final data = await access.withSession(
      api,
      active.id,
      (token) => reload == null
          ? access.prepareProfile(api, token)
          : access.prepareProfileReload(api, token, reload),
    );
    if (reload != ProfileReload.catalog) {
      final context = jsonObject(data['context']);
      if (jsonObject(context['profile'])['id'] != profileId ||
          jsonObject(context['operator'])['id'] != active.id) {
        throw const FormatException('WRONG_REGISTER_SESSION');
      }
      await access.adoptDeviceSession(api, active.id, context);
    }
    if (reload == null) network.syncBookingDrafts(api, active.id, profileId);
    return authority.serialize(() async {
      if (_operatingRevision != revision ||
          network.isTill ||
          installation.value?.profileId != profileId ||
          operator.value?.id != active.id) {
        return false;
      }
      if (reload != ProfileReload.catalog &&
          tablesRevision != _onlineTablesRevision &&
          directOnlineSales) {
        data['tables'] = snapshot.value?['tables'] ?? data['tables'];
      }
      final effective = reload == null
          ? await database.saveSnapshot(profileId, data)
          : await database.saveProfileReload(profileId, reload, data);
      if (reload == ProfileReload.catalog) {
        if (operator.value?.id != active.id ||
            installation.value?.profileId != profileId) {
          return false;
        }
        snapshot.value = effective;
      } else if (!await _applyRefreshedProfile(active.id, effective)) {
        return false;
      }
      online.value = true;
      if (storeOperations && registerSupportsTherapists(context)) {
        network.syncTherapistTimings(api, active.id, profileId);
      }
      if (reload != ProfileReload.catalog) shiftRefreshRevision.value++;
      return true;
    });
  }

  Future<bool> _applyRefreshedProfile(String operatorId, Json data) async {
    final context = jsonObject(data['context']);
    final profileId = context['profile']?['id'];
    final current = operator.value;
    if (current == null ||
        current.id != operatorId ||
        installation.value?.profileId != profileId) {
      return false;
    }
    final actor = context['operator'];
    if (actor is Map && actor['id'] == operatorId && actor['role'] is String) {
      final role = actor['role'] as String;
      if (role != current.role) {
        await database.updateOperatorRole(operatorId, role);
        final latest = operator.value;
        if (latest == null ||
            latest.id != operatorId ||
            installation.value?.profileId != profileId) {
          return false;
        }
        operator.value = latest.copyWith(role: role);
        final index = staff.indexWhere((user) => user.id == operatorId);
        if (index >= 0) staff[index] = staff[index].copyWith(role: role);
      }
    }
    applyProfileSnapshot(data);
    if (!_canOpenFeatureTab(tab.value)) tab.value = landingTab;
    return true;
  }

  Future<void> setupOfflineServer() => run(() async {
    _requireOwner();
    final startedHere = network.host == null;
    if (startedHere) await network.enableHost(api);
    hosting.value = true;
    try {
      await _claimOfflineOperations();
    } catch (_) {
      // A pending claim may already have reached the server. Keep its host
      // available for a retry until the assignment is known.
      if (startedHere && await database.storeOperatingState() == null) {
        await network.disableHost();
        hosting.value = false;
      }
      rethrow;
    }
  });

  Future<void> pairStore(String code, String label) => run(() async {
    if (await database.hasPendingOnlineSale()) {
      throw const FormatException('cloud_sale_retry_required');
    }
    _requireOwner();
    if (await database.hasPendingCloudShift()) {
      throw const FormatException('SHIFT_COMMAND_PENDING');
    }
    final actor = operator.value!;
    final token = await access.passwordSessionForOperator(actor.id);
    if (token == null) {
      throw const PosApiError(
        401,
        'SIGN_IN_REQUIRED',
        'Sign in with your password.',
      );
    }
    await authority.serialize(() async {
      await sales.pendingCartWrites;
      await network.pair(
        code: code,
        label: label,
        operatorId: actor.id,
        posToken: token,
      );
      sales.clearLocalCartState();
      paired.value = true;
      online.value = false;
    });
    await _sync?.close();
    _sync = null;
    await refreshRegister();
  });

  Future<void> revokeStoreDevice(String id) => run(() async {
    _requireOwner();
    await network.host!.revoke(id);
  });

  Future<void> enableOfflineOperations() => run(_claimOfflineOperations);

  Future<void> _claimOfflineOperations() async {
    _requireOwner();
    if (await database.hasPendingOnlineSale()) {
      throw const FormatException('cloud_sale_retry_required');
    }
    if (await database.hasPendingCloudShift()) {
      throw const FormatException('SHIFT_COMMAND_PENDING');
    }
    if (network.host == null) throw const FormatException('USE_STORE_REGISTER');
    final api = this.api;
    final actor = operator.value!.id;
    final freshSnapshot = await access.withSession(
      api,
      actor,
      (token) => access.prepareProfile(api, token, enablingStore: true),
    );
    final fresh = jsonObject(freshSnapshot['context']);
    if ((fresh['capabilities'] as Map?)?['store_operations'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the POS Worker.',
      );
    }
    await access.adoptDeviceSession(api, actor, fresh);
    await authority.serialize(() async {
      final profileId = installation.value!.profileId;
      final store = await database.storeOperatingState();
      if (store?.phase == 'active') return;
      if (store?.phase == 'releasing') {
        throw const FormatException('STORE_AUTHORITY_PENDING');
      }
      if ((await database.watchHeldBills().first).isNotEmpty ||
          await database.hasUnsentSales()) {
        throw const FormatException('STORE_SYNC_FIRST');
      }
      _operatingRevision++;
      await database.saveSnapshot(profileId, freshSnapshot);
      await database.prepareStoreClaim(
        jsonObject(fresh['business'])['timezone'] as String,
      );
      applyProfileSnapshot(await database.readSnapshot(profileId));
      final Json authorityResult;
      try {
        authorityResult = await access.withSession(
          api,
          actor,
          (token) => api.request(
            ApiEndpoint.storeAuthority,
            method: 'POST',
            token: token,
            body: {},
          ),
        );
      } on PosApiError catch (error) {
        if (error.code == 'STORE_BRANCH_BUSY' ||
            error.code == 'STORE_OWNER_REQUIRED' ||
            error.code == 'STORE_REGISTER_REQUIRED') {
          await database.releaseStoreAuthority();
          applyProfileSnapshot(
            await database.saveSnapshot(profileId, freshSnapshot),
          );
        }
        if (error.code == 'STORE_REGISTER_REQUIRED') {
          throw const FormatException('STORE_ASSIGNED_ELSEWHERE');
        }
        rethrow;
      }
      if (authorityResult['last_sequence'] != 0) {
        throw const FormatException('RESTORE_STORE_DATA');
      }
      await _completeStoreClaim(
        authorityResult['epoch'] as String,
        authorityResult['timezone'] as String,
      );
      applyProfileSnapshot(await database.readSnapshot(profileId));
    });
  }

  Future<void> _completeStoreClaim(String epoch, String timezone) async {
    await sales.pendingCartWrites;
    await database.transaction(() async {
      await database.clearLocalCartDrafts();
      await database.startStoreAuthority(epoch, timezone);
    });
    sales.clearLocalCartState();
  }

  Future<void> resetOfflineServer() => run(() async {
    _requireOwner();
    if (network.isTill) throw const FormatException('USE_STORE_REGISTER');
    if (await database.hasPendingCloudShift()) {
      throw const FormatException('SHIFT_COMMAND_PENDING');
    }
    final actor = operator.value!.id;
    final profileId = installation.value!.profileId;
    await authority.serialize(() async {
      final store = await database.storeOperatingState();
      if (store == null || store.epoch.isEmpty) {
        // A different device's assignment cannot be released by a local reset.
        // If the cloud still identifies this device as owner, recover it first.
        final result = await access.withSession(
          api,
          actor,
          (token) => api.request(ApiEndpoint.storeAuthority, token: token),
        );
        if (!result.containsKey('authority')) {
          throw const FormatException('SYNC_REQUIRED');
        }
        final assigned = result['authority'];
        if (assigned != null &&
            jsonObject(assigned)['owned_by_device'] != false) {
          throw const FormatException('RESTORE_STORE_DATA');
        }
        if (store?.phase == 'claiming' && assigned == null) {
          throw const FormatException('STORE_AUTHORITY_PENDING');
        }
        if (store != null) {
          _operatingRevision++;
          await database.releaseStoreAuthority();
        }
        if (store != null || assigned != null) {
          final cached = (await database.readSnapshot(profileId))!;
          applyProfileSnapshot(
            await database.saveSnapshot(profileId, {
              ...cached,
              'context': {
                ...jsonObject(cached['context']),
                if (assigned != null) 'store_authority_required': true,
              },
            }),
          );
        }
        return;
      }
      if (await database.nextStoreEvent() != null ||
          hasCartDraft ||
          await database.hasLocalDrafts() ||
          await database.hasUnsentSales() ||
          (await database.watchHeldBills().first).isNotEmpty ||
          await database.storeHasOpenActivity(store)) {
        throw const FormatException('STORE_SYNC_FIRST');
      }
      _operatingRevision++;
      await database.setStorePhase('releasing');
      applyProfileSnapshot(await database.readSnapshot(profileId));
      try {
        await access.withSession(
          api,
          actor,
          (token) => api.request(
            ApiEndpoint.storeAuthority,
            method: 'DELETE',
            token: token,
            body: {'epoch': store.epoch, 'last_sequence': store.sequence},
          ),
        );
      } on PosApiError catch (error) {
        if (error.code == 'STORE_BRANCH_BUSY') {
          await database.setStorePhase('active');
          applyProfileSnapshot(await database.readSnapshot(profileId));
        }
        rethrow;
      }
      await database.releaseStoreAuthority();
      applyProfileSnapshot(await database.readSnapshot(profileId));
    });
    await network.disableHost();
    hosting.value = false;
    await refreshRegister();
  });

  Future<void> sendPendingBills({String? shiftId, String? billId}) async {
    final profile = installation.value!.profileId;
    if (network.isTill) {
      await network.shiftManagement(operator.value!.id, {
        'kind': 'retry_pending_bills',
        'shift_id': ?shiftId,
        'bill_id': ?billId,
      });
    } else {
      await database.retryPendingBills(
        profile,
        shiftId: shiftId,
        billId: billId,
      );
      await _sync?.wake();
    }
  }

  Future<List<Json>> readTablesForSyncReview(
    String actorId,
    String profileId,
  ) => access.withSession(
    api,
    actorId,
    (token) => api.pages(ApiEndpoint.tables, 'tables', token),
    profileId: profileId,
  );

  Future<void> retryStoreSync() => run(() async {
    await database.retryStoreEvent();
    unawaited(_sync?.wake());
  });

  Future<void> syncWorkingDayAndShift() async {
    final worker = _sync;
    final actor = operator.value?.id;
    if (worker == null ||
        actor == null ||
        network.isTill ||
        !storeOperations ||
        workingDayAndShiftSyncing.value ||
        busy.value) {
      return;
    }
    workingDayAndShiftSyncing.value = true;
    message.value = null;
    try {
      final result = await worker.syncWorkingDayAndShift();
      if (operator.value?.id == actor &&
          result != WorkingDayAndShiftSyncResult.cancelled) {
        message.value = result == WorkingDayAndShiftSyncResult.synced
            ? 'shift_day_sync_complete'
            : 'shift_day_sync_up_to_date';
      }
    } catch (error) {
      if (operator.value?.id == actor) showError(error);
    } finally {
      workingDayAndShiftSyncing.value = false;
    }
  }

  Future<String?> resetLocalTransactions(
    LocalResetPreview preview,
    String confirmation,
    RegisterInstallation setup,
    String ownerId,
  ) async {
    String? backupPath;
    await run(() async {
      bool stillOwner() =>
          canAccessSettings &&
          operator.value?.id == ownerId &&
          installation.value == setup &&
          !network.isTill &&
          !paired.value;
      if (!stillOwner()) throw const FormatException('OWNER_REQUIRED');
      if (confirmation != setup.businessSlug)
        throw const FormatException('local_reset_changed');
      final worker = _sync;
      if (worker == null || commandPending.value)
        throw const FormatException('local_reset_in_progress');
      await worker.withUploadsPaused(
        () => authority.serialize(() async {
          await sales.flushCart();
          if (!stillOwner()) throw const FormatException('OWNER_REQUIRED');
          await access.withSession(api, ownerId, (token) async {
            final cloud = await api.request(ApiEndpoint.context, token: token);
            if (cloud['operator']?['role'] != 'owner' ||
                cloud['operator']?['id'] != ownerId ||
                cloud['business']?['id'] != setup.businessId ||
                cloud['profile']?['id'] != setup.profileId ||
                cloud['profile']?['branch_id'] != setup.branchId) {
              throw const FormatException('OWNER_REQUIRED');
            }
            final info = await api.request(
              ApiEndpoint.storeAuthority,
              token: token,
            );
            if (!info.containsKey('authority') ||
                !cloud.containsKey('store_authority_required') ||
                (info['authority'] != null) !=
                    cloud['store_authority_required']) {
              throw const FormatException('local_reset_authority');
            }
            final assignment = info['authority'] as Json?;
            if (assignment != null ||
                await database.storeOperatingState() != null) {
              // Context only reports the selected profile's drawer. A store journal
              // also serves other profiles in this branch.
              for (final (path, collection) in [
                (ApiEndpoint.workingDays, 'working_days'),
                (ApiEndpoint.cashierShifts, 'cashier_shifts'),
              ]) {
                for (var page = 1; ; page++) {
                  final reply = await api.request(
                    path,
                    token: token,
                    query: {
                      'scope': 'branch',
                      'page': '$page',
                      'page_size': '100',
                    },
                  );
                  if (reply[collection] is! List ||
                      reply['has_more'] is! bool) {
                    throw const FormatException('local_reset_authority');
                  }
                  if (jsonRows(reply[collection])
                      .any((row) => row['closed_at'] == null)) {
                    throw const FormatException('local_reset_cloud_open');
                  }
                  if (reply['has_more'] == false) break;
                }
              }
            }
            final tables = await api.pages(ApiEndpoint.tables, 'tables', token);
            final cached = await database.profileSnapshot(setup.profileId);
            if (cached == null) throw const FormatException('SYNC_REQUIRED');
            final backup = File(
              '${(await registerSupportDirectory()).path}/transaction-backups/${const Uuid().v4()}.sqlite',
            );
            await database.resetLocalTransactions(
              ownerId: ownerId,
              businessId: setup.businessId,
              profileId: setup.profileId,
              expected: preview,
              assignment: assignment,
              backup: backup,
              stillOwner: stillOwner,
              cloudSnapshot: {
                ...jsonObjectFromString(cached.payload),
                'context': cloud,
                'tables': tables,
              },
            );
            backupPath = backup.path;
          }, profileId: setup.profileId);
          _operatingRevision++;
          sales.clearSession();
          applyProfileSnapshot(await database.readSnapshot(setup.profileId));
          shiftRefreshRevision.value++;
        }),
      );
    });
    return backupPath;
  }

  bool canApproveStoreSync(StoreOperatingEvent event) =>
      hosting.value &&
      operator.value?.role == 'owner' &&
      (context['capabilities'] as Map?)?['store_recovery'] == true &&
      event.canApproveRecovery;

  Future<void> approveStoreSync(StoreOperatingEvent event, String reason) =>
      run(() async {
        if (!canApproveStoreSync(event)) {
          throw const FormatException('STORE_RECOVERY_CHANGED');
        }
        await database.approveStoreRecovery(
          event.commandId,
          operator.value!.id,
          reason,
        );
        unawaited(_sync?.wake());
      });

  void _requireOwner() {
    if (operator.value?.role != 'owner') {
      throw const PosApiError(
        403,
        'OWNER_REQUIRED',
        'Sign in as the business owner.',
      );
    }
  }

  Future<bool> operation(String path, Json body) async {
    var saved = false;
    await run(() async {
      requirePosMode();
      await _prepareOperatingAuthority();
      if (storeAuthorityPending) {
        throw const FormatException('STORE_AUTHORITY_PENDING');
      }
      if (storeOperations) {
        final parts = path.split('/');
        final (action, payload) = switch (parts) {
          ['', 'working-days'] => (RegisterAction.openDay, body),
          ['', 'working-days', final id, 'close'] => (
            RegisterAction.closeDay,
            {...body, 'day_id': id},
          ),
          ['', 'cashier-shifts'] => (RegisterAction.openShift, body),
          ['', 'cashier-shifts', final id, 'close'] => (
            RegisterAction.closeShift,
            {...body, 'shift_id': id},
          ),
          ['', 'cashier-shifts', final id, 'reopen'] => (
            RegisterAction.reopenShift,
            {...body, 'shift_id': id},
          ),
          ['', 'cashier-shifts', final id, 'cash-floats'] => (
            RegisterAction.cashMovement,
            {...body, 'shift_id': id},
          ),
          _ => throw RegisterAuthority.invalidCommand,
        };
        await sendCommand(action, payload);
        saved = true;
        if (action == RegisterAction.closeDay ||
            action == RegisterAction.closeShift) {
          _printClosedReport(parts[2], day: action == RegisterAction.closeDay);
        }
        await refreshAfterStoreOperation();
        shiftRefreshRevision.value++;
        unawaited(_sync?.wake());
        return;
      }
      if (network.isTill) throw const FormatException('USE_STORE_REGISTER');
      final operatorId = operator.value!.id;
      await authority.serialize(() async {
        final parts = path.split('/');
        final day = parts[1] == 'working-days';
        final closing = parts.length == 4 && parts.last == 'close';
        final profile = installation.value!.profileId;
        if (closing) {
          final id = parts[2];
          final key = day ? 'working_day_id' : 'shift_id';
          if (await database.hasUnsyncedSales(profile, key, id)) {
            throw FormatException(
              day ? 'UNSYNCED_DAY_SALES' : 'UNSYNCED_SHIFT_SALES',
            );
          }
          if (day && await database.hasHeldBillsOnDay(id, profileId: profile)) {
            throw const FormatException('WORKING_DAY_HAS_ACTIVITY');
          }
        }
        if (await database.tillCommand(operatorId) != null) {
          throw const FormatException('SHIFT_COMMAND_PENDING');
        }
        final serverBody = {...body}..remove('day_id');
        final command = TillCommand(
          operatorId: operatorId,
          commandId: const Uuid().v4(),
          action: 'cloud_shift',
          payload: jsonEncode({
            'path': path,
            'body': serverBody,
            'profile_id': profile,
          }),
        );
        await database.into(database.tillCommands).insert(command);
        await _finishCloudShift(command);
        saved = true;
      });
      await refreshRegister();
    });
    return saved;
  }

  /// Route using persisted store ownership, not a possibly stale cloud snapshot.
  /// Recovery is only safe before the designated device has uploaded any events.
  Future<void> _prepareOperatingAuthority() async {
    if (network.isTill) return;
    final setup = installation.value;
    final actor = operator.value;
    if (setup == null || actor == null)
      throw const FormatException('SIGN_IN_REQUIRED');
    await authority.serialize(() async {
      var store = await database.storeOperatingState();
      if (store == null || (store.phase == 'claiming' && store.epoch.isEmpty)) {
        final required = context['store_authority_required'] == true;
        final host = (await database.networkSettings())?.mode == 'host';
        final capable =
            (context['capabilities'] as Map?)?['store_operations'] == true;
        if (!host) {
          if (required) throw const FormatException('STORE_REGISTER_REQUIRED');
          return;
        }
        if (capable || required || store != null) {
          final result = await access.withSession(
            api,
            actor.id,
            (token) => api.request(ApiEndpoint.storeAuthority, token: token),
          );
          if (operator.value?.id != actor.id ||
              installation.value?.profileId != setup.profileId) {
            throw const FormatException('SALE_CONTEXT_CHANGED');
          }
          final remote = result['authority'];
          if (remote != null) {
            final assignment = jsonObject(remote);
            if (assignment['owned_by_device'] != true) {
              throw const FormatException('STORE_ASSIGNED_ELSEWHERE');
            }
            if (assignment['last_sequence'] != 0) {
              throw const FormatException('RESTORE_STORE_DATA');
            }
            final epoch = assignment['epoch'];
            final timezone = assignment['timezone'];
            if (epoch is! String ||
                epoch.isEmpty ||
                timezone is! String ||
                timezone.isEmpty) {
              throw const FormatException('STORE_AUTHORITY_PENDING');
            }
            final events =
                await (database.select(database.storeOperatingEvents)
                      ..where((row) => row.epoch.equals(epoch))
                      ..limit(1))
                    .get();
            if (events.isNotEmpty)
              throw const FormatException('RESTORE_STORE_DATA');
            if ((store == null && hasCartDraft) ||
                (await database.watchHeldBills().first).isNotEmpty ||
                await database.hasUnsentSales()) {
              throw const FormatException('STORE_SYNC_FIRST');
            }
            if (await database.hasPendingCloudShift()) {
              throw const FormatException('SHIFT_COMMAND_PENDING');
            }
            _operatingRevision++;
            if (store == null) {
              await database.startStoreAuthority(epoch, timezone);
            } else {
              await _completeStoreClaim(epoch, timezone);
            }
            store = await database.storeOperatingState();
          }
        }
      }
      if (store != null) {
        final cached = await database.readSnapshot(setup.profileId);
        if (cached == null) throw const FormatException('SYNC_REQUIRED');
        applyProfileSnapshot(cached);
      }
    });
  }

  Future<void> _finishCloudShift(
    TillCommand command, {
    bool verify = false,
  }) async {
    final payload = jsonObjectFromString(command.payload);
    final path = payload['path'] as String;
    final profileId = payload['profile_id'] as String;
    final api = _api!;
    final operatorId = command.operatorId;
    commandPending.value = true;
    try {
      final result = await access.withSession(api, operatorId, (token) async {
        if (verify && supportsShiftManagement) {
          try {
            final status = await api.request(
              ApiEndpoint.commandStatusFor(command.commandId),
              token: token,
            );
            return jsonObject(status['result']);
          } on PosApiError catch (error) {
            if (error.status != 404) rethrow;
          }
        }
        return api.request(
          path,
          method: 'POST',
          token: token,
          commandId: command.commandId,
          body: jsonObject(payload['body']),
        );
      });
      final parts = path.split('/');
      final closing = parts.last == 'close';
      final day = parts[1] == 'working-days';
      final previousContext = context;
      final key = day ? 'working_day' : 'cashier_shift';
      final next = parts.length == 2 || closing || parts.last == 'reopen'
          ? {
              ...snapshot.value!,
              'context': {...previousContext, key: closing ? null : result},
            }
          : null;
      await database.transaction(() async {
        if (next != null) {
          _operatingRevision++;
          await database.saveSnapshot(profileId, next);
        }
        if (closing) {
          await telegramNotifications.enqueue(
            profileId: profileId,
            commandId: command.commandId,
            event: day
                ? TelegramCloseEvent.working
                : TelegramCloseEvent.cashier,
            context: previousContext,
            result: result,
          );
        }
        await database.removeTillCommand(command.commandId);
      });
      if (next != null && operator.value?.id == operatorId) {
        applyProfileSnapshot(next);
      }
      if (closing &&
          operator.value?.id == operatorId &&
          installation.value?.profileId == profileId) {
        _printClosedReport(parts[2], day: day);
      }
    } on PosApiError catch (error) {
      if (!error.transient && !const {401, 403, 408}.contains(error.status)) {
        await database.removeTillCommand(command.commandId);
      }
      rethrow;
    } finally {
      if (operator.value?.id == operatorId) {
        commandPending.value = await database.tillCommand(operatorId) != null;
      }
    }
  }

  ShiftReportPrinting get reportPrinting => ShiftReportPrinting.instance;

  void _printClosedReport(String id, {required bool day}) {
    final setup = installation.value;
    final actor = operator.value;
    if (setup == null || actor == null) return;
    unawaited(
      reportPrinting
          .printAfterClose(
            database: database,
            installation: setup,
            id: id,
            day: day,
            context: context,
            manager: const {'owner', 'manager'}.contains(actor.role),
            readReport: ({required includeBills, required includeProducts}) {
              if (installation.value != setup ||
                  operator.value?.id != actor.id) {
                throw const FormatException('SIGN_IN_REQUIRED');
              }
              return readShiftManagement({
                'kind': day ? 'day' : 'summary',
                'id': id,
                'historical': true,
                if (includeBills) 'include_bills': true,
                if (includeProducts) 'include_products': true,
              });
            },
          )
          .catchError((Object error) {
            if (isClosed) return;
            final detail = error is FormatException ? error.message.tr : '';
            message.value = [
              'report_auto_print_failed'.tr,
              if (detail.isNotEmpty) detail,
            ].join(' ');
          }),
    );
  }

  Future<List<Json>> readShiftCashMovements(String shiftId) async {
    requirePosMode();
    return access.withSession(
      _api!,
      operator.value!.id,
      (token) => _api!.pages(
        ApiEndpoint.cashierShiftCashFloatsFor(shiftId),
        'cash_floats',
        token,
      ),
    );
  }

  Future<Json> readShiftManagement(Json input) async {
    requirePosMode();
    final current = operator.value!;
    final profileId = installation.value!.profileId;
    final kind = input['kind'];
    if (storeOperations) {
      try {
        final local = network.isTill
            ? await network.shiftManagement(current.id, input)
            : await RegisterShiftReports(database)
                  .read(profileId, current.role, input);
        if ((kind != 'history' && kind != 'day_history') ||
            !supportsShiftManagement ||
            (!paired.value && !online.value)) {
          return local;
        }
        try {
          final cloud = await _readCloudShift(
            current.id,
            input,
          ).timeout(const Duration(seconds: 2));
          final activeShifts = (local['active_shift_ids'] as List? ?? [])
              .toSet();
          final collection = kind == 'day_history'
              ? 'working_days'
              : 'cashier_shifts';
          return {
            collection: [
              ...{
                for (final row in [
                  ...jsonRows(cloud[collection]),
                  ...jsonRows(local[collection]),
                ])
                  if (!activeShifts.contains(row['id'])) row['id']: row,
              }.values,
            ],
            for (final key in ['operators', 'registers'])
              key: [
                ...{
                  for (final row in [
                    ...jsonRows(cloud[key]),
                    ...jsonRows(local[key]),
                  ])
                    row['id']: row,
                }.values,
              ],
            'has_more': cloud['has_more'] == true || local['has_more'] == true,
          };
        } on PosApiError {
          return local;
        } on TimeoutException {
          return local;
        }
      } on PosApiError catch (error) {
        if ((kind != 'summary' && kind != 'day') ||
            input['historical'] != true ||
            error.status != 404 ||
            !supportsShiftManagement) {
          rethrow;
        }
        return _readCloudShift(current.id, input);
      }
    }
    return _readCloudShift(current.id, input);
  }

  @override
  Future<Json> readLocalTherapists() async {
    requirePosMode();
    final profile = installation.value!.profileId;
    if (network.isTill) return network.therapists(operator.value!.id);
    final api = _api;
    final actor = operator.value;
    if (storeOperations && api != null && actor != null) {
      network.syncTherapistTimings(api, actor.id, profile);
    }
    return readRegisterTherapistBoard(database, profile, currentTime, branchWide: storeOperations);
  }

  Future<Json> _readCloudShift(String operatorId, Json input) async {
    final id = input['id'] as String?;
    final kind = input['kind'];
    final path = switch (kind) {
      'preview' || 'review' => ApiEndpoint.cashierShiftReconciliationFor(id!),
      'summary' => ApiEndpoint.cashierShiftSummaryFor(id!),
      'day' => ApiEndpoint.workingDaySummaryFor(id!),
      'day_history' => ApiEndpoint.workingDays,
      'history' => ApiEndpoint.cashierShifts,
      _ => throw const FormatException('SHIFT_DETAILS_UNAVAILABLE'),
    };
    final report = await access.withSession(
      _api!,
      operatorId,
      (token) => _api!.request(
        path,
        method: kind == 'review' ? 'POST' : 'GET',
        token: token,
        body: kind == 'review' ? jsonObject(input['count']) : null,
        query: {
          if (kind == 'history' || kind == 'day_history') 'closed': 'true',
          for (final key in [
            'scope',
            'include_bills',
            'include_products',
            'business_date',
            'profile_id',
            'opened_by',
            'page',
          ])
            if (input[key] != null) key: input[key].toString(),
        },
      ),
    );
    if (id != null &&
        report['bill_rows'] is List &&
        !paired.value &&
        !storeOperations) {
      final discarded = await RegisterShiftReports(database)
          .voidBillRows(id, day: kind == 'day');
      // Held bills can be voided on this register before they ever reach Control.
      report['bill_rows'] = {
        for (final bill in [...discarded, ...jsonRows(report['bill_rows'])])
          bill['id']: bill,
      }.values.toList();
    }
    return report;
  }

  Future<Json?> shiftPreview(String shiftId) async {
    requirePosMode();
    if (storeOperations) {
      final shift = context['cashier_shift'] as Map?;
      if (shift?['id'] != shiftId) {
        message.value = 'SALE_CONTEXT_CHANGED';
        return null;
      }
      if (!supportsStoreShiftManagement) return jsonObject(shift);
      if (paired.value && context['store_close_shift_breakdown'] != true) {
        return cashierShiftMetadata(
          jsonObject(shift),
          shiftManager(operator.value?.role ?? ''),
        );
      }
      Json? preview;
      await run(() async {
        preview = await readShiftManagement({'kind': 'preview', 'id': shiftId});
      });
      return preview;
    }
    Json? preview;
    await run(() async {
      if (network.isTill) throw const FormatException('USE_STORE_REGISTER');
      final api = _api!;
      preview = await access.withSession(
        api,
        operator.value!.id,
        (token) => api.request(
          ApiEndpoint.cashierShiftReconciliationFor(shiftId),
          token: token,
        ),
      );
    });
    return preview;
  }

  bool hasUnsentSales(String contextKey, String id) {
    for (final (sale, job) in pending) {
      if (job.status == 'synced') continue;
      final request = jsonObject(jsonDecode(sale.request));
      final draft = jsonObject(request['draft']);
      if (jsonObject(draft['expected_context'])[contextKey] == id) return true;
    }
    return false;
  }

  @override
  Future<void> refreshAfterStoreOperation() async {
    if (network.isTill) {
      await refreshRegister();
    } else {
      applyProfileSnapshot(
        await database.readSnapshot(installation.value!.profileId),
      );
    }
  }

  @override
  Future<List<HeldBill>> readPendingBills(
    String profileId,
    String operatorId,
    Set<String> ids,
  ) async {
    if (!network.isTill) {
      final local = await database.pendingBillsById(profileId, ids);
      if (!directOnlineSales) return local;
      final localOnly = local.where((bill) {
        final saved = jsonObjectFromString(bill.payload);
        return saved['hosted_revision'] == null &&
            !OnlineSaleCommands.openStatuses.contains(saved['status']);
      }).toList();
      final remoteIds = ids.difference(
        localOnly.map((bill) => bill.id).toSet(),
      );
      if (remoteIds.isEmpty) return localOnly;
      return [
        ...localOnly,
        ...await _readOnlineBills(operatorId, profileId, remoteIds),
      ];
    }
    final result = await network.salesHistory(
      operatorId,
      heldIds: ids.toList(),
    );
    if (result['held'] is! List) throw const FormatException('SYNC_REQUIRED');
    return jsonRows(result['held'])
        .where((row) => ids.contains(row['id']))
        .map(HeldBill.fromJson)
        .where((bill) => bill.profileId == profileId)
        .toList();
  }

  Future<Json> readWorkingDayBill(
    String dayId,
    String billId, {
    String? profileId,
  }) async {
    requirePosMode();
    final actor = operator.value;
    final setup = installation.value;
    if (actor == null || setup == null || !shiftManager(actor.role)) {
      throw const FormatException('PERMISSION_DENIED');
    }
    bool sameDay() =>
        identical(operator.value, actor) &&
        installation.value == setup &&
        (context['working_day'] as Map?)?['id'] == dayId;
    if (!sameDay()) throw const FormatException('SALE_CONTEXT_CHANGED');
    final target = profileId ?? setup.profileId;
    final store = storeOperations;
    final Json detail;
    if (store && network.isTill && target != setup.profileId) {
      detail = await readShiftManagement({
        'kind': 'day_bill',
        'id': dayId,
        'bill_id': billId,
        'profile_id': target,
      });
    } else {
      final held = network.isTill
          ? (await readPendingBills(target, actor.id, {billId})).firstOrNull
          : await database.heldBill(target, billId);
      if (!sameDay()) throw const FormatException('SALE_CONTEXT_CHANGED');
      if (held != null && held.workingDayId == dayId) {
        detail = shiftDayBillDetail(held);
      } else if (store) {
        throw const FormatException('pending_bill_no_longer_open');
      } else {
        detail = target == setup.profileId
            ? await readSalesHistory(actor.id, saleId: billId)
            : await _readWorkingDayBillOnRegister(actor.id, target, billId);
      }
    }
    if (!sameDay()) throw const FormatException('SALE_CONTEXT_CHANGED');
    if (detail['id'] != billId ||
        detail['profile_id'] != target ||
        detail['working_day_id'] != dayId ||
        !const {
          'open',
          'submitted',
          'bill_requested',
        }.contains(detail['status'])) {
      throw const FormatException('pending_bill_no_longer_open');
    }
    return detail;
  }

  Future<Json> _readWorkingDayBillOnRegister(
    String operatorId,
    String profileId,
    String billId,
  ) async {
    final api = this.api;
    final path = ApiEndpoint.saleById(billId);
    try {
      return await access.withSession(
        api,
        operatorId,
        (token) => api.request(path, token: token),
        profileId: profileId,
      );
    } on PosApiError catch (error) {
      if (error.code != 'SIGN_IN_REQUIRED') rethrow;
    }
    final passwordSession = await access.passwordSessionForOperator(operatorId);
    if (passwordSession == null) {
      throw const FormatException('shift_day_bill_other_register');
    }
    final session = await api.startSession(passwordSession, profileId);
    final token = session['token'] as String;
    try {
      return await api.request(path, token: token);
    } finally {
      unawaited(
        api
            .request(ApiEndpoint.currentSession, method: 'DELETE', token: token)
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }

  @override
  Future<Json> readSalesHistory(
    String operatorId, {
    int? serverPage,
    String? saleId,
  }) async {
    final setup = installation.value;
    final till = network.isTill;
    final result = till
        ? await network.salesHistory(
            operatorId,
            serverPage: serverPage,
            saleId: saleId,
          )
        : await access.withSession(
            api,
            operatorId,
            (token) => saleId == null
                ? api.activeSalesPage(token, serverPage!)
                : api.request(ApiEndpoint.saleById(saleId), token: token),
            profileId: setup?.profileId,
          );
    // A successful bill read can precede the next background connection poll.
    if (saleId != null &&
        result['id'] == saleId &&
        setup != null &&
        result['business_id'] == setup.businessId &&
        result['profile_id'] == setup.profileId &&
        installation.value?.businessId == setup.businessId &&
        installation.value?.profileId == setup.profileId &&
        operator.value?.id == operatorId &&
        network.isTill == till) {
      online.value = true;
    }
    return result;
  }

  @override
  Future<Json> readFilteredSalesHistory(
    String operatorId,
    HistorySelection? selection, {
    int? serverPage,
    List<String>? ids,
  }) => network.isTill
      ? network.salesHistory(
          operatorId,
          serverPage: serverPage,
          selection: selection,
          historyIds: ids,
        )
      : access.withSession(
          api,
          operatorId,
          (token) => api.activeSalesPage(
            token,
            serverPage!,
            filters: {
              ...historyParameters(selection),
              if (ids != null) 'history_ids': ids.join(','),
            },
          ),
          profileId: installation.value?.profileId,
        );

  Future<Json> requestCustomers(Json input) => _requestCustomers(input);

  Future<Json> requestCloudCustomers(Json input) =>
      _requestCustomers(input, directCloud: true);

  Future<Json> _requestCustomers(Json input, {bool directCloud = false}) async {
    final active = operator.value;
    final setup = installation.value;
    final api = _api;
    if (active == null || setup == null || api == null) {
      throw const FormatException('SIGN_IN_REQUIRED');
    }
    final operation = input['operation'];
    final writes =
        operation == 'create' || operation == 'update' || operation == 'delete';
    if (writes) await _refreshFinished?.future;
    if (!identical(operator.value, active) ||
        installation.value?.profileId != setup.profileId) {
      throw const FormatException('SIGN_IN_REQUIRED');
    }
    final result = await network.customerDirectory(
      api,
      active.id,
      setup.profileId,
      input,
      directCloud: directCloud,
    );
    if (writes &&
        identical(operator.value, active) &&
        installation.value?.profileId == setup.profileId) {
      final cached = await database.readSnapshot(setup.profileId);
      if (cached != null && identical(operator.value, active)) {
        applyProfileSnapshot(cached);
      }
    }
    return result;
  }

  @override
  Future<Json> sendCommand(RegisterAction action, Json body) async {
    if (action != RegisterAction.hold &&
        action != RegisterAction.requestTableBills) {
      requirePosMode();
    }
    final operatorId = operator.value!.id;
    late final Json result;
    if (network.isTill) {
      try {
        result = await network.submit(operatorId, action, body);
      } finally {
        commandPending.value = await database.tillCommand(operatorId) != null;
      }
    } else if (directOnlineSales &&
        const {
          RegisterAction.hold,
          RegisterAction.checkout,
          RegisterAction.discard,
          RegisterAction.requestTableBills,
        }.contains(action)) {
      result = await _sendOnlineSale(operatorId, action, body);
    } else {
      result = await authority.execute(
        commandId: const Uuid().v4(),
        operatorId: operatorId,
        action: action,
        body: body,
        consumeLocalCart: true,
      );
    }
    await _recordRecentActivity(action, body, result, operatorId);
    return result;
  }

  Future<void> _recordRecentActivity(
    RegisterAction action,
    Json body,
    Json result,
    String operatorId,
  ) async {
    final requestBill =
        body['request_bill'] == true ||
        body['table_status'] == 'bill_requested' ||
        body['request_print'] == true ||
        body['requested_template_name'] != null;
    final type = switch (action) {
      RegisterAction.checkout => RecentActivityType.closeBill,
      RegisterAction.hold when body['submit_order'] == true =>
        RecentActivityType.forOrderSubmission(
          existingBillId:
              body['bill_id'] as String? ?? body['merge_target_id'] as String?,
          requestBill: requestBill,
        ),
      _ => null,
    };
    if (type == null) return;
    final setup = installation.value;
    final actor = operator.value;
    if (setup == null || actor?.id != operatorId) return;

    try {
      final resultSale = switch (result) {
        {'hosted_sale': final Map sale} => jsonObject(sale),
        {'closed_bill': final Map sale} => jsonObject(sale),
        {'sale': final Map sale} => jsonObject(sale),
        {'open_bills': final List bills} when bills.isNotEmpty => jsonObject(
          bills.first,
        ),
        {'requested_bills': final List bills} when bills.isNotEmpty =>
          jsonObject(bills.first),
        _ => <String, dynamic>{},
      };
      final saleId =
          resultSale['id'] as String? ??
          result['bill_id'] as String? ??
          body['bill_id'] as String?;
      if (saleId == null) {
        throw const FormatException('Recent activity sale number unavailable');
      }
      final tableId =
          resultSale['table_id'] as String? ?? body['table_id'] as String?;
      final saleNumber =
          resultSale['document_number'] as String? ??
          resultSale['number'] as String? ??
          sales.activeDocumentNumber ??
          saleId;
      await recordRecentActivity(
        type,
        operatorId: operatorId,
        saleId: saleId,
        saleNumber: saleNumber,
        tableId: tableId,
      );
    } catch (_) {
      showError(
        const FormatException('notification_recent_activity_save_failed'),
      );
    }
  }

  @override
  Future<void> recordRecentActivity(
    RecentActivityType type, {
    required String operatorId,
    required String saleId,
    String? saleNumber,
    String? tableId,
  }) async {
    final setup = installation.value;
    final actor = operator.value;
    if (setup == null || actor == null || actor.id != operatorId) return;
    try {
      final table = tables.where((row) => row['id'] == tableId).firstOrNull;
      await recentActivityStore.add(
        RecentActivity(
          type: type,
          businessId: setup.businessId,
          profileId: setup.profileId,
          saleId: saleId,
          saleNumber: saleNumber ?? saleId,
          table: table == null ? null : tableLabel(table),
          operatorId: operatorId,
          operatorName: actor.displayName,
        ),
      );
      if (operator.value?.id == operatorId &&
          installation.value?.businessId == setup.businessId &&
          installation.value?.profileId == setup.profileId) {
        recentActivityRevision.value++;
      }
    } catch (_) {
      showError(
        const FormatException('notification_recent_activity_save_failed'),
      );
    }
  }

  @override
  void onClose() {
    unawaited(stop());
    super.onClose();
  }

  Future<void>? _stopping;
  Future<void> Function()? stopCustomerDisplay;
  Future<void> stop() => _stopping ??= _stop();

  Future<void> _stop() async {
    WidgetsBinding.instance.removeObserver(this);
    _signInExpiryTimer?.cancel();
    await stopCustomerDisplay?.call();
    _refreshTimer?.cancel();
    _storeTimer?.cancel();
    await Future.wait([
      _kitchen.close(),
      if (_sales != null) _sales!.cancel(),
      if (_heldSales != null) _heldSales!.cancel(),
      if (_profileState != null) _profileState!.cancel(),
      if (_storeEvents != null) _storeEvents!.cancel(),
      if (_refreshFinished != null) _refreshFinished!.future,
      ?_telegramDelivery,
    ]);
    await _disconnect();
    if (WindowsReceiptPrinter.coordinate == network.withPrinterTurn) {
      WindowsReceiptPrinter.coordinate = null;
    }
  }

  Future<void> _disconnect() async {
    await network.close();
    await _sync?.close();
    _api?.close();
  }
}
