import 'dart:convert';

import 'package:flutter/widgets.dart' show BuildContext;
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../core/api_endpoint.dart';
import '../../../core/bill_information.dart';
import '../../../core/catalog_prices.dart';
import '../../../core/closed_bill_correction.dart';
import '../../../core/device_mode.dart';
import '../../../core/register_operating.dart' show registerLocalDate;
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../../../core/sale_types.dart';
import '../../../core/register_authority.dart';
import '../../../core/register_database.dart';
import '../../../core/user_permissions.dart';
import '../../../helpers/helper.dart' show tableLabel;
import '../sales_register.dart';
import '../../bookings/booking_model.dart';
import '../../customer_display/customer_display_models.dart';
import 'cart_action.dart';
import 'cart_line.dart';
import 'employee_commission.dart';
import 'editable_bill_snapshot.dart';
import 'catalog_navigation.dart';
import 'customer/customer_directory.dart';
import '../../printing/printer_mapping_store.dart';
import 'sale_screen_settings.dart';
import 'widgets/unsaved_items_dialog.dart';
import '../../printing/receipt_data.dart';
import '../../printing/receipt_printing.dart';
import '../../printing/receipt_template.dart';
import '../../printing/receipt_template_picker.dart';
import '../../printing/templates/pos_receipt.dart';
import '../../printing/kitchen_order_store.dart';
import '../../notifications/recent_activity.dart';

part 'draft_methods.dart';
part 'stale_draft_methods.dart';
part 'held_bill_methods.dart';
part 'server_bill_checkout.dart';
part 'reversal_methods.dart';
part 'bill_information_methods.dart';
part '../table/table_methods.dart';

class SaleService extends GetxService {
  SaleService(
    this.register, {
    PrintReceipts? printReceipts,
    Future<bool> Function(Json)? openDrawer,
    SaleScreenDeviceSettings? deviceSettings,
  }) : _openDrawer =
           openDrawer ?? ReceiptPrinting.instance.openCashDrawer,
       _deviceSettings = deviceSettings ?? const SaleScreenDeviceSettings() {
    this.printReceipts = printReceipts ?? _printReceipts;
  }

  late final PrintReceipts printReceipts;
  final Future<bool> Function(Json) _openDrawer;
  final SaleScreenDeviceSettings _deviceSettings;

  Future<void> openCashDrawer() async {
    if (mobileOrderMode) throw const FormatException('device_mode_order_only');
    bool sent;
    try {
      sent = await _openDrawer(_printerConfig(config));
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('cash_drawer_failed');
    }
    if (!sent) throw const FormatException('cash_drawer_unassigned');
  }
  Future<void> Function(List<CartLine>)? verifyOnlineOrders;

  bool _choosingRequestTemplate = false;

  String? get requestedTemplateName {
    final bill = activeHeldBill;
    return bill == null ? null : jsonObjectFromString(bill.payload)['requested_template_name'] as String?;
  }

  Future<bool> _chooseRequestTemplate(Json printContext) async {
    final profileConfig = printContext['profile']['config'] as Map;
    final templates = PosReceiptSettings.templates(jsonObject(profileConfig));
    if (templates.length == 1) return true;
    if (_choosingRequestTemplate) return false;
    final actor = operator.value?.id;
    final profile = installation.value?.profileId;
    final generation = billGeneration;
    final active = _activeBill.value;
    _choosingRequestTemplate = true;
    try {
      final selected = await chooseReceiptTemplate(Get.overlayContext!, templates);
      if (selected == null || actor != operator.value?.id ||
          profile != installation.value?.profileId || generation != billGeneration ||
          active?.id != _activeBill.value?.id || active?.revision != _activeBill.value?.revision) {
        return false;
      }
      profileConfig['pos_receipt'] = selected.toJson();
      return true;
    } finally {
      _choosingRequestTemplate = false;
    }
  }

  Future<void> _recordPrinted(ReceiptData data, int copies) async {
    // Held invoices have no LocalSale row; paid reprints keep the existing audit.
    if (data.status == 'paid') {
      await database.recordReceiptPrint(data.id,
        (data.value['operator'] as Map?)?['id'] as String? ?? data.sale['settled_by'] as String,
        copies);
    }
  }

  Json _printerConfig(Json settings) => {
    ...settings,
    '_api_origin': installation.value?.apiOrigin,
    '_business_id': installation.value?.businessId,
    '_printer_scope': installation.value == null ? null : PrinterMappingStore.scope(
      installation.value!.apiOrigin, installation.value!.businessId, installation.value!.profileId),
    '_printer_directory': context['printers'],
  };

  Future<void> _printReceipts(List<ReceiptData> bills, Json config, ReceiptPrintEvent event) =>
    ReceiptPrinting.instance.printBatch(bills, _printerConfig(config), event, onPrinted: _recordPrinted);

  Future<void> _printRequested(Json? result, Json printContext) async {
    if (result == null) return;
    final actorId = operator.value?.id;
    late final List<HeldBill> bills;
    try {
      final snapshots = jsonRows(result['requested_bills']);
      if (snapshots.isEmpty) throw const FormatException('receipt_snapshot_unavailable');
      bills = snapshots.map(HeldBill.fromJson).toList();
    } catch (error) {
      register.showError(error);
      return;
    }

    if (actorId != null) {
      for (final bill in bills) {
        try {
          final saved = jsonObjectFromString(bill.payload);
          await register.recordRecentActivity(
            RecentActivityType.requestBill,
            operatorId: actorId,
            saleId: bill.id,
            saleNumber: saved['document_number'] as String?,
            tableId: bill.tableId,
          );
        } catch (error) {
          register.showError(error);
        }
      }
    }

    try {
      await printReceipts([
        for (final bill in bills)
          ReceiptData.requested(bill, printContext, operatorName: operator.value?.displayName),
      ], jsonObject((printContext['profile'] as Map?)?['config']), ReceiptPrintEvent.requestBill);
    } catch (error) {
      register.showError(error);
    }
  }

  Future<void> printRecoveredOnlineSale(Json result, Json request) async {
    if (result['hosted_sale'] case final Map sale) {
      customerDisplayCompleted.value = CustomerCheckoutCompleted(jsonObject(sale));
      customerDisplayPayment.value = null;
      if (request['print_receipt'] == true) {
        await printHostedPaidSale(jsonObject(sale),
          receiptTemplate: request['local_receipt_template'] as Json?, automatic: true);
      }
    } else if (result['request_print'] == true) {
      await _printRequested(result, context);
    }
  }

  Future<void> printCompletedSale(LocalSale sale, {Json? printContext, Json? receiptTemplate, bool automatic = false}) async {
    final snapshot = printContext ?? context;
    try {
      final data = ReceiptData.completed(sale, snapshot);
      final settings = jsonObject((snapshot['profile'] as Map?)?['config']);
      if (receiptTemplate != null) settings['pos_receipt'] = receiptTemplate;
      if (automatic) {
        await printReceipts([data], settings, ReceiptPrintEvent.closeSale);
      } else {
        await ReceiptPrinting.instance.reprint(data, _printerConfig(settings), ReceiptPrintEvent.closeSale, onPrinted: _recordPrinted);
      }
    } catch (error) {
      register.showError(error);
    }
  }

  Future<void> printHostedPaidSale(Json sale, {Json? printContext, Json? receiptTemplate, bool automatic = false}) async {
    final actor = operator.value;
    final setup = installation.value;
    if (actor == null ||
        actor.accessRevoked ||
        setup == null ||
        mobileOrderMode ||
        sale['business_id'] != setup.businessId ||
        sale['profile_id'] != setup.profileId ||
        sale['status'] != 'paid') {
      return;
    }
    try {
      final printing = printContext ?? context;
      final data = ReceiptData.serverPaid(sale, printing);
      final settings = jsonObject(printing['profile']['config']);
      if (receiptTemplate != null) settings['pos_receipt'] = receiptTemplate;
      data.validateEvent(ReceiptPrintEvent.closeSale);
      if (automatic) {
        await printReceipts([data], settings, ReceiptPrintEvent.closeSale);
        return;
      }
      await ReceiptPrinting.instance.reprint(
        data,
        _printerConfig(settings),
        ReceiptPrintEvent.closeSale,
        onPrinted: (receipt, copies) =>
            database.recordReceiptPrint(receipt.id, actor.id, copies),
      );
    } catch (error) {
      register.showError(error);
    }
  }

  final SalesRegister register;
  bool get mobileOrderMode =>
      register.snapshot.value != null && isMobileOrderContext(context);
  final cart = <CartLine>[].obs;
  final customerDisplayPayment = Rxn<CustomerPaymentPreview>();
  final customerDisplayCompleted = Rxn<CustomerCheckoutCompleted>();
  /// Quote inputs are observed together so taxes and discounts update displays.
  List<RxInterface> get customerDisplayInputs => [
    cart, _billDiscount, _quoteContext, _selectedTaxRule, _activeBill,
    tableId, customerDisplayPayment,
  ];
  final _lastAdded = Rxn<CartLine>();
  CartLine? get lastAddedLine => _lastAdded.value;
  final voidedLines = <CartLine>[].obs;
  final screenSettings = const SaleScreenSettings().obs;
  final showTableStatusLegend = true.obs;
  final showCreateOrderFab = true.obs;
  final tableId = RxnString();
  final tableGroupId = RxnString();
  final guestCover = RxnInt();
  final _saleType = RxnString();
  final _deliveryCompany = RxnString();
  ProfileSaleTypes get saleTypes => ProfileSaleTypes(register.snapshot.value == null ? const {} : context);
  String? get saleType => _saleType.value ?? saleTypes.defaultType;
  // A default type alone must not bypass the table plan at login.
  bool get needsTableSelection => tableMode == 'required' &&
      tableId.value == null && !saleTypes.allowsCounterSale(_saleType.value);

  bool get requiresBillTable => saleTypes.requiresTableForBill(
    _activeBill.value != null && _saleType.value == null ? null : saleType,
    tableMode,
  );

  bool get missingRequiredTable =>
      requiresBillTable && (tableMode == 'disabled' || tableId.value == null);

  Future<bool> startCounterOrder(String code, {String? company}) async {
    if (operator.value == null || busy.value || commandPending.value ||
        !saleTypes.allowsCounterSale(code) || !saleTypes.allows(code) ||
        (code == 'delivery' && !saleTypes.companies.any((r) => r['id'] == company))) {
      return false;
    }
    final actor = operator.value;
    final profile = installation.value?.profileId;
    if (activeBillId != null && !hasUnsavedBillChanges) {
      if (!await discardCart()) return false;
    } else if (activeBillId == null && tableId.value != null && !hasTableMove) {
      if (!await _parkTableDraft(tableId.value!)) return false;
    } else if (hasCartDraft && !emptyCounterSelection) {
      message.value = 'FINISH_CURRENT_ORDER';
      selectTab(SaleService.sellTab);
      return false;
    }
    if (!identical(operator.value, actor) || installation.value?.profileId != profile) return false;
    if (!setSaleType(code, company)) return false;
    message.value = null;
    selectTab(SaleService.sellTab);
    return true;
  }

  String? get deliveryCompany =>
      saleType == 'delivery' ? _deliveryCompany.value ?? saleTypes.defaultCompany : null;
  Json get _cartSaleFields {
    // Older saved bills may already have a server-assigned type. An omitted
    // selection lets the server keep it on the next submit or payment.
    if (_activeBill.value != null && _saleType.value == null) return {};
    return {
      'sale_type': ?saleType,
      if (saleType == 'delivery') 'delivery_company': deliveryCompany,
    };
  }
  bool canSeatSaleAtTable(Json table) {
    final id = table['id'] as String;
    if (activeHeldBill?.tableId == id) return true;
    return !hasParkedTable(id) &&
        const {'vacant', 'booked'}.contains(tableStatus(table));
  }

  bool setSaleType(
    String code,
    String? company, {
    String? requiredTableId,
    int? cover,
  }) {
    if (!cartEditable || !saleTypes.allows(code)) return false;
    if (code == 'delivery' && !saleTypes.companies.any((r) => r['id'] == company)) return false;
    if (saleTypes.requiresTable(code)) {
      if (tableMode == 'disabled') return false;
      if (tableId.value == null &&
          (requiredTableId == null || !_assignSaleTable(requiredTableId, cover))) {
        return false;
      }
    } else if (code != saleType) {
      if (!cancelTableMove()) return false;
      if (tableId.value != null && (!promptGuestCover || !supportsBillInformation)) {
        guestCover.value = null;
      }
      tableId.value = null;
      _additionalTableBill.value = false;
    }
    _saleType.value = code;
    _deliveryCompany.value = code == 'delivery' ? company : null;
    _saveCart();
    return true;
  }

  bool assignRequiredTable(String id, int? cover) {
    if (!missingRequiredTable || !_assignSaleTable(id, cover)) return false;
    _saveCart();
    return true;
  }

  bool _assignSaleTable(String id, int? cover) {
    if (!cartEditable || tableMode == 'disabled') return false;
    final table = tables.where((row) => row['id'] == id).firstOrNull;
    if (table == null || !canSeatSaleAtTable(table)) {
      message.value = table == null ? 'SELECTION_CHANGED' : 'TABLE_OCCUPIED';
      return false;
    }
    if (!cancelTableMove()) return false;
    _additionalTableBill.value = false;
    guestCover.value = cover;
    tableId.value = id;
    return true;
  }
  final selectedPostingDate = RxnString();
  int billGeneration = 0;
  Map<String, num>? _savedLineQuantities;
  final customerId = RxnString();
  final saleNote = RxnString();
  final _billDiscount = Rxn<BillDiscount>();
  final _parkedTableIds = <String>{}.obs;
  final _activeBill = Rxn<({String id, int revision})>();
  final _additionalTableBill = false.obs;
  final _tableMove = Rxn<({String? from, bool additional})>();
  final _quoteContext = Rxn<Json>();
  final _selectedCatalogMenu = RxnString();
  final _selectedPriceListRule = RxnString();
  final _selectedTaxRule = Rxn<Json>();
  final _favoriteProductIds = <String>{}.obs;
  Future<void> _cartWrites = Future.value();
  bool _cartSaveFailed = false;

  static const sellTab = SalesRegister.sellTab;
  static const tablesTab = SalesRegister.tablesTab;
  RegisterDatabase get database => register.database;
  Rxn<RegisterInstallation> get installation => register.installation;
  Rxn<RegisterOperator> get operator => register.operator;
  RxBool get busy => register.busy;
  RxBool get commandPending => register.commandPending;
  RxBool get paired => register.paired;
  RxBool get online => register.online;
  RxnString get message => register.message;
  RxInt get tab => register.tab;
  RxList<HeldBill> get heldBills => register.heldBills;
  RxList<(LocalSale, SaleOutboxData)> get pending => register.pending;
  Json get context => register.context;
  Json get config => register.config;
  List<Json> get products =>
      _pricedProducts(catalogNavigation.scopedProducts(_sellableProducts));

  List<Json> get _sellableProducts => jsonRows(catalog['products']).where((
    product,
  ) {
    // Older cached catalogs omit flags that default to enabled on the server.
    final allowSale = product.containsKey('allow_sale')
        ? product['allow_sale']
        : true;
    final isActive = product.containsKey('is_active')
        ? product['is_active']
        : true;
    return (allowSale == true || allowSale == 1) &&
        (isActive == true || isActive == 1);
  }).toList();

  List<Json> get tables => register.tables;
  List<Json> get customers => register.customers;
  CustomerDirectory get customerDirectory => CustomerDirectory(customers);
  String? get defaultCustomerId =>
      quoteConfig['default_customer_id'] as String?;
  String? get effectiveCustomerId => customerId.value ?? defaultCustomerId;
  Json? get selectedCustomer => customerDirectory.byId(effectiveCustomerId);
  bool get hasCustomCustomer =>
      customerId.value != null && customerId.value != defaultCustomerId;
  bool get storeOperations => register.storeOperations;
  bool get storeAuthorityPending => register.storeAuthorityPending;
  void selectTab(int destination) => register.selectTab(destination);

  /// The shell presents saved bills before navigating to the product catalog.
  void Function()? onOpenBillCart;
  void Function()? onOpenTableSale;
  void showTableSale() {
    final open = onOpenTableSale;
    if (open != null) {
      open();
    } else {
      selectTab(SaleService.sellTab);
    }
  }
  void showOpenedBill() {
    final open = onOpenBillCart;
    if (open != null) {
      open();
    } else {
      selectTab(SaleService.sellTab);
    }
  }

  Json get _quoted => _quoteContext.value ?? context;
  Json get quoteConfig {
    final base = _baseQuoteConfig;
    final selected = _selectedTaxRule.value;
    if (billRequested || selected == null) return base;
    return {
      ...base,
      'sale_tax_rule': taxRules
          .where((rule) => rule['id'] == selected['id'])
          .firstOrNull ?? selected,
    };
  }
  Json get _baseQuoteConfig => _quoteContext.value == null
      ? config
      : billRequested
      ? jsonObject(jsonObject(_quoted['profile'])['config'])
      : withCurrentTaxSettings(
          jsonObject(jsonObject(_quoted['profile'])['config']),
          config,
        );

  Json get business => jsonObject(_quoted['business']);
  String get currency => business['currency'] as String;
  String get exchangeRate => business['secondary_exchange_rate'].toString();
  // Tender availability follows the current profile, even for an older bill.
  // Pricing and exchange rates continue to use its saved quote.
  List<Json> get quotePaymentTypes =>
      jsonRows(context['payment_types'] ?? _quoted['payment_types']);
  String get tableMode => config['table_mode'] as String? ?? 'disabled';
  Json get operatingContext => register.operatingContext;
  BillTotals totalOf(CartLine line) => line.totals(quoteConfig);
  BillDiscount? get billDiscount => _billDiscount.value;
  int get billDiscountBase => cart.where((line) => line.eligibleForBillDiscount)
      .fold(0, (sum, line) => sum + previewTotalOf(line).subtotal);
  int get cartTotal =>
      CartLine.billTotals(cart, quoteConfig, billDiscount).totals.total;

  BillTotals previewTotalOf(CartLine line) => _previewWithConfig(line, quoteConfig);

  BillTotals _previewWithConfig(CartLine line, Json config) {
    try {
      return line.totals(config);
    } on DiscountExceedsSubtotal {
      final subtotal = line.withQuantity(line.quantity, discount: 0).totals(config).subtotal;
      return line.withQuantity(line.quantity, discount: subtotal).totals(config);
    }
  }

  ({BillTotals totals, int billDiscount}) get cartPreview {
    final config = quoteConfig;
    return CartLine.billTotals(
      cart, config, billDiscount,
      previews: [for (final line in cart) _previewWithConfig(line, config)],
    );
  }
  int get cartPreviewTotal => cartPreview.totals.total;
  bool get needsDiscountReview =>
      cart.any((line) => line.discount > 0 && previewTotalOf(line).discount != line.discount);

  Json get catalog => jsonObject(register.snapshot.value?['catalog'] ?? {});
  List<Json> get priceListRules => jsonRows(catalog['price_lists']);
  List<Json> get taxRules => jsonRows(config['tax_rules']);
  bool get canChangeTaxRule =>
      cartEditable && taxRules.isNotEmpty &&
      allowsAction('allow_change_tax_rule');
  String? get selectedTaxRuleId => defaultTaxRule(quoteConfig)?['id'] as String?;

  void selectTaxRule(String id) {
    if (!canChangeTaxRule) return;
    final rule = taxRules.where((rule) => rule['id'] == id).firstOrNull;
    if (rule == null) return;
    _selectedTaxRule.value = Map<String, dynamic>.from(rule);
    _saveCart();
  }

  bool get canSwitchPriceListRule =>
      cartEditable &&
      (!paired.value || context['store_price_list_rules'] == true) &&
      priceListRules.isNotEmpty;

  String? get selectedPriceListRule {
    final id = _selectedPriceListRule.value;
    return id != null && hasCatalogPriceList(catalog, id) ? id : null;
  }

  String? get defaultPriceListRuleName {
    final id = catalog['price_list_id'] ?? _catalogConfig['default_price_list_id'];
    return priceListRules.where((rule) => rule['id'] == id).firstOrNull?['name'] as String?;
  }

  void selectPriceListRule(String? id) {
    if (!canSwitchPriceListRule) return;
    if (id != null && !hasCatalogPriceList(catalog, id)) {
      message.value = 'PRICE_LIST_UNAVAILABLE';
      return;
    }
    _selectedPriceListRule.value = id;
    _saveCart();
  }

  List<Json> _pricedProducts(Iterable<Json> products) {
    final id = selectedPriceListRule;
    if (id == null) return products.toList();
    final snapshot = catalog;
    return [for (final product in products) catalogProductAtPriceList(snapshot, product, id)];
  }
  List<Json> get catalogNodes => catalogNavigation.nodes;
  Json get _catalogConfig {
    final context = jsonObject(register.snapshot.value?['context'] ?? {});
    final profile = jsonObject(context['profile'] ?? {});
    final config = jsonObject(profile['config'] ?? {});
    final products = catalog;
    if (!products.containsKey('default_menu_id')) return config;
    return {
      ...config,
      'catalog_mode': products['mode'],
      'selected_ids': products['selected_ids'],
      'default_menu_id': products['default_menu_id'],
    };
  }

  bool get restrictToDefaultMenu =>
      (catalog['mode'] == 'menu' || _catalogConfig['catalog_mode'] == 'menu') &&
      (_catalogConfig['catalog_mode'] == 'menu' ||
          jsonRows(catalog['nodes']).isNotEmpty);
  String? get _defaultMenuId => _catalogConfig['default_menu_id'] as String?;

  List<Json> get availableCatalogMenus {
    if (!restrictToDefaultMenu) return const [];
    final selectedIds = _catalogConfig['selected_ids'] as List?;
    return [
      for (final node in jsonRows(catalog['nodes']))
        if (node['parent_id'] == null &&
            (selectedIds == null || selectedIds.contains(node['id'])))
          node,
    ];
  }

  bool get canSwitchCatalogMenu => availableCatalogMenus.length > 1;

  String? get rootMenuId {
    final selected = _selectedCatalogMenu.value;
    if (selected != null &&
        availableCatalogMenus.any((menu) => menu['id'] == selected)) {
      return selected;
    }
    return _defaultMenuId;
  }

  bool selectCatalogMenu(String id) {
    if (!availableCatalogMenus.any((menu) => menu['id'] == id)) return false;
    _selectedCatalogMenu.value = id == _defaultMenuId ? null : id;
    return true;
  }

  CatalogNavigation get catalogNavigation {
    final snapshot = catalog;
    return CatalogNavigation(
      snapshot,
      rootId: rootMenuId,
      restrictToRoot: restrictToDefaultMenu,
      folderSort: screenSettings.value.sorting.folders(
        snapshot['mode'] as String? ?? 'category',
      ),
      folderLanguage: Get.locale?.languageCode ?? 'km',
    );
  }

  String? get catalogMenuIssue => !restrictToDefaultMenu
      ? null
      : rootMenuId == null || rootMenuId!.isEmpty
      ? 'DEFAULT_MENU_REQUIRED'
      : !catalogNavigation.byId.containsKey(rootMenuId)
      ? 'DEFAULT_MENU_UNAVAILABLE'
      : null;

  Future<bool> reloadMenu() => register.reloadMenu();

  Set<String> get favoriteProductIds => _favoriteProductIds.value;

  Future<void> loadProductFavorites() async {
    final businessId = installation.value?.businessId;
    if (businessId == null) return;
    final ids = await database.readProductFavorites(businessId);
    if (installation.value?.businessId == businessId) {
      _favoriteProductIds.assignAll(ids);
    }
  }

  Future<void> toggleProductFavorite(String productId) async {
    final businessId = installation.value?.businessId;
    if (businessId == null) return;
    try {
      final favorite = await database.toggleProductFavorite(
        businessId,
        productId,
      );
      if (installation.value?.businessId != businessId) return;
      if (favorite) {
        _favoriteProductIds.add(productId);
      } else {
        _favoriteProductIds.remove(productId);
      }
    } catch (error) {
      register.showError(error);
    }
  }

  static const maxDockPins = 10;
  final pinnedDockActions = <String>[].obs;
  bool _savingDockPins = false;

  Future<void> toggleDockPin(String action) async {
    if (_savingDockPins) return;
    final next = pinnedDockActions.toList();
    if (!next.remove(action)) {
      if (next.length >= maxDockPins) return;
      next.add(action);
    }
    _savingDockPins = true;
    try {
      await database.savePinnedDockActions(next);
      pinnedDockActions.assignAll(next);
    } catch (error) {
      register.showError(error);
    } finally {
      _savingDockPins = false;
    }
  }

  Future<void> loadScreenSettings() async {
    final preferences = await database.readUiPreferences();
    final confirmSubmitOrder =
        await _deviceSettings.readConfirmSubmitOrder();
    final showStatusLegend =
        await _deviceSettings.readShowTableStatusLegend();
    final showOrderFab = await _deviceSettings.readShowCreateOrderFab();
    screenSettings.value = SaleScreenSettings.fromJson(
      preferences,
      confirmSubmitOrder: confirmSubmitOrder,
      autoAssignEmployee: await _deviceSettings.readAutoAssignEmployee(),
    );
    showTableStatusLegend.value = showStatusLegend;
    showCreateOrderFab.value = showOrderFab;
    final pins = preferences?['pinned_dock_actions'] as List? ?? const [];
    pinnedDockActions.assignAll(
      pins.whereType<String>().where((id) => id != 'receipt_printer').toSet().take(maxDockPins),
    );
  }

  Future<void> setShowTableStatusLegend(bool value) async {
    try {
      await _deviceSettings.saveShowTableStatusLegend(value);
      showTableStatusLegend.value = value;
    } catch (error) {
      register.showError(error);
    }
  }

  Future<void> setShowCreateOrderFab(bool value) async {
    try {
      await _deviceSettings.saveShowCreateOrderFab(value);
      showCreateOrderFab.value = value;
    } catch (error) {
      register.showError(error);
    }
  }

  Future<bool> saveScreenSettings(SaleScreenSettings settings) async {
    if (!register.hasActiveOperator) {
      message.value = 'PERMISSION_DENIED';
      return false;
    }
    var saved = false;
    await register.run(() async {
      if (!settings.validOrderWidth) {
        throw const FormatException('INVALID_ORDER_WIDTH');
      }
      if (!settings.validCatalogWidth) {
        throw const FormatException('INVALID_CATALOG_WIDTH');
      }
      await database.saveUiPreferences(
        settings.layout.key,
        settings.orderProductListWidth,
        cartPosition: settings.cartPosition.name,
        catalogWidth: settings.catalogWidth,
        productLanguage: settings.productLanguage.name,
        catalogSorting: settings.sorting.encode(),
        productPriceColor: settings.productPriceColor,
        showSubmittedDeletions: settings.showSubmittedDeletions,
        showProductImages: settings.showProductImages,
        productPriceSize: settings.productPriceSize,
        productNameSize: settings.productNameSize,
      );
      await _deviceSettings.saveConfirmSubmitOrder(
        settings.confirmSubmitOrder,
      );
      await _deviceSettings.saveAutoAssignEmployee(settings.autoAssignEmployee);
      screenSettings.value = settings;
      saved = true;
    });
    return saved;
  }

  List<Json> filterProducts({
    required String term,
    String? section,
    bool favoritesOnly = false,
    bool openProductsOnly = false,
    bool sortForDisplay = false,
  }) {
    final navigation = catalogNavigation;
    final sectionIds = !favoritesOnly && term.isEmpty && section != null
        ? navigation.sectionIds(section)
        : null;
    final source = _sellableProducts;
    final favorites = favoritesOnly ? favoriteProductIds : null;
    final candidates = favorites != null
        ? source.where((product) => favorites.contains(product['id']))
        : sectionIds == null
        ? navigation.scopedProducts(source)
        : source;
    final seen = <String>{};
    final filtered = _pricedProducts(candidates.where((product) {
      if (openProductsOnly && product['is_open_product'] != true) return false;
      final matches = term.isEmpty
          ? sectionIds == null ||
                navigation.assignments(product).any(sectionIds.contains)
          : ['name', 'name_en', 'name_km', 'name_zh', 'code'].any(
              (key) =>
                  product[key]?.toString().toLowerCase().contains(term) ??
                  false,
            );
      return matches && seen.add(product['id'] as String);
    }));
    if (sortForDisplay) {
      final settings = screenSettings.value;
      navigation.sortProducts(
        filtered,
        settings.sorting.products,
        settings.languageCode(Get.locale?.languageCode ?? 'km'),
        sectionId: term.isEmpty && !favoritesOnly ? section : null,
      );
    }
    return filtered;
  }

  Json? productByCode(String input, {bool favoritesOnly = false}) {
    final code = input.trim().toLowerCase();
    if (code.isEmpty) return null;
    final candidates = favoritesOnly
        ? filterProducts(term: code, favoritesOnly: true)
        : products;
    final matches = candidates.where(
      (row) => row['code']?.toString().toLowerCase() == code,
    );
    return matches.length == 1 ? matches.single : null;
  }

  CartLine withOptions(CartLine original, CartLine next) => next
      .withQuantity(original.quantity, order: {
        ...original.order,
        'service_duration_min': original.portion?['id'] == next.portion?['id']
            ? original.serviceDurationMinutes
            : next.serviceDurationMinutes,
      },
        commissions: original.commissions)
      .withLineEdits({
        ...original.lineEdits,
        if (original.isOpenProduct) ...next.lineEdits,
        if (!original.isOpenProduct && next.portion?['id'] != original.portion?['id'])
          'base_price_override_minor': null,
      });

  CartLine restorePrice(CartLine line) => line.withLineEdits({
    ...line.lineEdits,
    'is_free': false,
    'free_reason': null,
  });

  bool validLineAmount(CartLine line, String key, String input) {
    final amount = parseAmount(input, currency);
    if (amount == null) return false;
    try {
      totalOf(line.withLineEdits({...line.lineEdits, key: amount}));
      return true;
    } on FormatException {
      return false;
    }
  }

  Future<void> recordReceiptPrint(
    LocalSale sale,
    String operatorId,
    int copies,
  ) => database.recordReceiptPrint(sale.id, operatorId, copies);

  bool get canProcessPayment =>
      operator.value != null && allowsAction('allow_process_payment');

  bool get canStartPayment =>
      cart.isNotEmpty && !busy.value && canProcessPayment;

  String? get paymentBlocker {
    if (mobileOrderMode) return 'device_mode_order_only';
    if (cart.any((line) => !line.submitted && line.order['online_order'] != null)) return 'online_submit_first';
    if (commandPending.value) return 'STORE_COMMAND_PENDING';
    if (!canProcessPayment) return 'PERMISSION_DENIED';
    if (hasTableMove) return 'SUBMIT_TABLE_CHANGE_FIRST';
    if (needsDiscountReview) return 'cart_tax_discount_review';
    if (register.needsOperatingSetup) {
      return config['working_day_enabled'] == true &&
              context['working_day'] == null
          ? 'WORKING_DAY_REQUIRED'
          : 'CASHIER_SHIFT_REQUIRED';
    }
    if (needsTableSelection || missingRequiredTable) {
      return 'TABLE_REQUIRED';
    }
    if (storeAuthorityPending) return 'STORE_AUTHORITY_PENDING';
    if (paired.value && !online.value) return 'STORE_UNREACHABLE';
    if (register.directOnlineSales && !online.value) return 'server_bill_online_required';
    return null;
  }

  bool get canStartSubmit =>
      (cart.isNotEmpty ||
          (_activeBill.value != null && voidedLines.isNotEmpty)) &&
      canOpenSaleCommand &&
      !needsDiscountReview &&
      !needsTableSelection &&
      !missingRequiredTable &&
      !storeAuthorityPending &&
      ((!paired.value && !register.directOnlineSales) || online.value);

  bool get canSubmit => canStartSubmit && !register.needsOperatingSetup;

  bool get canSubmitAndNew =>
      canSubmit &&
      !billRequested &&
      (tableMode == 'disabled' ||
          tableId.value == null ||
          supportsAdditionalTableBills);

  bool get supportsAdditionalTableBills =>
      (context['capabilities'] as Map?)?['additional_table_bills'] == true &&
      (!paired.value || context['store_additional_table_bills'] == true);

  bool get isStartingAdditionalTableBill =>
      _activeBill.value == null && _additionalTableBill.value;

  void clearSession() {
    clearLocalCartState();
    _selectedCatalogMenu.value = null;
    tableGroupId.value = null;
  }

  Future<void> get pendingCartWrites => _cartWrites;

  void clearLocalCartState() {
    clearCart();
    _parkedTableIds.clear();
    _cartSaveFailed = false;
    if (message.value == 'CART_SAVE_FAILED') message.value = null;
  }

  void clearCart({bool keepTable = false}) {
    customerDisplayPayment.value = null;
    _saleType.value = null;
    _deliveryCompany.value = null;
    _lastAdded.value = null;
    cart.clear();
    voidedLines.clear();
    if (!keepTable) tableId.value = null;
    _additionalTableBill.value = keepTable && tableId.value != null;
    _tableMove.value = null;
    guestCover.value = null;
    selectedPostingDate.value = null;
    billGeneration++;
    customerId.value = null;
    saleNote.value = null;
    _billDiscount.value = null;
    _activeBill.value = null;
    _savedLineQuantities = null;
    _quoteContext.value = null;
    _selectedPriceListRule.value = null;
    _selectedTaxRule.value = null;
  }

  bool get billRequested => activeSaleStatus == "bill_requested";
  bool get canReprintSubmittedKOT {
    if (activeBillId == null) return false;
    final kotIds = {
      for (final printer in jsonRows(context['printers']))
        if (printer['printer_type'] == 'KOT Printer') printer['id'] as String?,
    };
    return cart.any((line) =>
        line.submitted &&
        !line.voided &&
        line.product['allow_send_to_kitchen'] == true &&
        jsonRows(line.product['printers']).any(
          (printer) => kotIds.contains(printer['id']),
        ));
  }

  Future<bool> reprintSubmittedKOT(Map<String, List<CartLine>> routes) async {
    if (routes.isEmpty || activeBillId == null || operator.value == null) return false;
    final actor = operator.value!;
    final billId = activeBillId!;
    final bill = activeHeldBill;
    if (bill == null) return false;
    final payload = jsonObjectFromString(bill.payload);
    final tableCode = payload['table_code'] as String? ?? tableId.value;
    final tableName = payload['table_label'] as String?;
    var sent = false;
    await register.run(() async {
      await KitchenOrderStore(database).reprint(
        context: {...context, 'station_name': await database.stationName()},
        billId: billId,
        table: tableName ?? tableCode,
        saleNumber: activeDocumentNumber,
        submitter: actor.displayName,
        date: DateTime.now(),
        routes: routes,
      );
      sent = routes.isNotEmpty;
    });
    return sent;
  }
  bool allowsAction(String key) => allowsUserAction(context, operator.value?.role ?? "", key);
  bool get canOpenSaleCommand =>
      !commandPending.value && !busy.value && (!billRequested || hasTableMove);
  bool get cartEditable =>
      !commandPending.value && !busy.value && !billRequested;

  bool get canEditEmployeeAssignments => !commandPending.value && !busy.value;

  bool get supportsCartLineEdits =>
      (context['capabilities'] as Map?)?['cart_line_edits'] == true &&
      (!paired.value || context['store_cart_line_edits'] == true);

  bool get supportsFreeItemReasons =>
      supportsCartLineEdits &&
      (!paired.value || context['store_free_item_reasons'] == true);

  bool get supportsItemDiscountDetails =>
      !paired.value || context['store_item_discount_details'] == true;

  bool get supportsBillDiscount =>
      (context['capabilities'] as Map?)?['bill_discount'] == true &&
      (!paired.value || context['store_bill_discount'] == true);

  bool get supportsSaleTips =>
      (context['capabilities'] as Map?)?['sale_tips'] == true &&
      (!paired.value || context['store_sale_tips'] == true);

  bool get currencyRoundingEnabled =>
      config['currency_rounding_enabled'] == true &&
      (context['capabilities'] as Map?)?['currency_rounding'] == true &&
      (!paired.value || context['store_currency_rounding'] == true);

  int paymentRounding(List<Json> payments, {int tip = 0}) =>
      currencyRoundingEnabled ? currencyRoundingAdjustment(
        entries: payments, paymentTypes: quotePaymentTypes, primary: currency,
        rate: exchangeRate, total: cartPreviewTotal + tip) : 0;

  bool get canEditBillDiscount =>
      cartEditable && supportsBillDiscount &&
      (billDiscount != null || billDiscountBase > 0);

  bool setBillDiscount(BillDiscount? discount) {
    if (!canEditBillDiscount || !allowsAction('allow_discount_on_bill')) return false;
    if (discount != null) {
      final subtotal = billDiscountBase;
      if (subtotal == 0 || (discount.amount ?? 0) > subtotal) {
        message.value = 'INVALID_BILL_DISCOUNT';
        return false;
      }
    }
    _billDiscount.value = discount;
    _saveCart();
    return true;
  }

  bool get supportsSaleNotes =>
      !paired.value || context['store_sale_notes'] == true;

  bool checkProductEdit(CartLine line, CartProductEdit edit) {
    final permission = switch (edit) {
      CartProductEdit.price => "allow_change_product_price",
      CartProductEdit.free => "allow_free_item",
      CartProductEdit.discount => "allow_discount_on_item",
    };
    if (!allowsAction(permission)) { message.value = "PERMISSION_DENIED"; return false; }
    final current = (catalog['products'] as List?)
        ?.whereType<Map>()
        .where((product) => product['id'] == line.product['id'])
        .firstOrNull;
    final allowed = current?[edit.option] ?? line.product[edit.option];
    if (allowed != false) return true;
    message.value = edit.warning;
    return false;
  }

  bool get emptyCounterSelection => saleTypes.allowsCounterSale(_saleType.value) &&
      activeBillId == null && tableId.value == null && cart.isEmpty && voidedLines.isEmpty &&
      !hasTableMove && customerId.value == null && saleNote.value == null &&
      guestCover.value == null && selectedPostingDate.value == null &&
      _selectedTaxRule.value == null && _selectedPriceListRule.value == null;

  bool get hasCartDraft => cart.isNotEmpty || _hasBillDetails;

  bool get _hasBillDetails =>
      _saleType.value != null ||
      _selectedTaxRule.value != null ||
      _activeBill.value != null ||
      tableId.value != null ||
      guestCover.value != null ||
      selectedPostingDate.value != null ||
      saleNote.value != null ||
      customerId.value != null;

  bool setSaleNote(String note) {
    if (!cartEditable || !supportsSaleNotes || note.length > 500) return false;
    saleNote.value = note.isEmpty ? null : note;
    _saveCart();
    return true;
  }

  void selectCustomer(String? id) {
    if (!cartEditable) return;
    customerId.value = id;
    _saveCart();
  }

  bool get hasNewOrderItems {
    final newLines = cart.where((line) => !line.submitted);
    if (newLines.isEmpty) return false;
    final bill = _activeBill.value;
    if (bill == null) return true;
    final held = heldBills.where((entry) => entry.id == bill.id).firstOrNull;
    final quantities = {
      if (held != null)
        for (final line in CartLine.billLines(
          jsonObject(jsonDecode(held.payload)),
        ))
          line.order['line_key']: line.quantity,
    };
    return newLines.any(
      (line) => line.quantity > (quantities[line.order['line_key']] ?? 0),
    );
  }

  Future<bool> discardCart({bool showLoading = true}) async {
    var discarded = false;
    await register.run(() async {
      if (commandPending.value) {
        throw const FormatException('STORE_COMMAND_PENDING');
      }
      await _cartWrites;
      final actor = operator.value;
      final setup = installation.value;
      if (actor != null && setup != null) {
        await database.removeCartDraft(actor.id, setup.profileId);
      }
      clearCart();
      if (tableMode == 'required') tab.value = tablesTab;
      _cartSaveFailed = false;
      discarded = true;
    }, showLoading: showLoading);
    return discarded;
  }

  CartLine? add(CartLine line) {
    if (!cartEditable) return null;
    try {
      if (cart.isEmpty && _activeBill.value == null) {
        final current = context;
        _quoteContext.value = {
          'profile': current['profile'],
          'business': current['business'],
          'payment_types': current['payment_types'],
        };
      }
      totalOf(line);
      final modifierIds = line.modifiers.map((item) => item['id']).toSet();
      final index = cart.indexWhere(
        (saved) =>
            line.canMerge &&
            saved.canMerge &&
            saved.product['id'] == line.product['id'] &&
            saved.portion?['id'] == line.portion?['id'] &&
            saved.serviceDurationMinutes == line.serviceDurationMinutes &&
            saved.priceListId == line.priceListId &&
            saved.unit == line.unit &&
            saved.quantity + line.quantity <= 999 &&
            saved.modifiers.length == line.modifiers.length &&
            saved.modifiers.every((item) => modifierIds.contains(item['id'])),
      );
      if (index >= 0) {
        final updated = cart[index].withQuantity(
          normalizedQuantity(cart[index].quantity + line.quantity),
        );
        totalOf(updated);
        cart[index] = updated;
        _lastAdded.value = updated;
        _saveCart();
        return updated;
      }
      if (cart.length >= 60) throw const FormatException('CART_LIMIT');
      final added = _newOrderLine(line);
      cart.add(added);
      _lastAdded.value = added;
      _saveCart();
      return added;
    } catch (error) {
      if (cart.isEmpty && _activeBill.value == null) _quoteContext.value = null;
      register.showError(error);
      return null;
    }
  }

  Future<void> addOnlineOrderItems(List<CartLine> items) async {
    if (!cartEditable || items.isEmpty || cart.length + items.length > 60) {
      throw const FormatException('Cannot add these online items to the current bill.');
    }
    final ids = items.map((item) => (
      item.order['online_order']?['id'], item.order['online_order_product_id'],
    )).toSet();
    if (ids.length != items.length || cart.any((line) => ids.contains((
        line.order['online_order']?['id'], line.order['online_order_product_id'],
    )))) {
      throw const FormatException('This online item is already in the current bill.');
    }
    for (final item in items) { totalOf(item); }
    if (cart.isEmpty && _activeBill.value == null) {
      final current = context;
      _quoteContext.value = {
        'profile': current['profile'], 'business': current['business'],
        'payment_types': current['payment_types'],
      };
    }
    cart.addAll(items.map(_newOrderLine));
    _lastAdded.value = cart.last;
    await flushCart(persistCurrent: true);
  }

  CartLine _newOrderLine(CartLine line) {
    final pending = cart.where((item) => item.canEditQuantity).firstOrNull;
    return line.withQuantity(
      line.quantity,
      order: {
        ...line.order,
        'service_duration_min': ?line.serviceDurationMinutes,
        'status': 'new',
        'ordered_at':
            pending?.order['ordered_at'] ??
            DateTime.now().toUtc().toIso8601String(),
        'ordered_by_name': operator.value?.displayName,
      },
    );
  }

  ({CartLine? remaining, CartLine removed}) _splitLine(CartLine line, num count) {
    final keep = normalizedQuantity(line.quantity - count);
    // Inclusive tax can round differently after a line is split.
    final share = (line.discount * count / line.quantity).round();
    int discountFor(num qty, int requested) => requested == 0
        ? 0
        : requested
              .clamp(0, totalOf(line.withQuantity(qty, discount: 0)).subtotal)
              .toInt();
    final removedDiscount = discountFor(count, share);
    return (
      remaining: keep == 0
          ? null
          : line.withQuantity(
              keep,
              discount: discountFor(keep, line.discount - removedDiscount),
            ),
      removed: line.withQuantity(count, discount: removedDiscount),
    );
  }

  CartLine _voidPortion(
    CartLine portion, {
    required bool partial,
    required String reason,
  }) => portion.withQuantity(
    portion.quantity,
    order: {
      ...portion.order,
      'status': 'void',
      'source_line_key': portion.order['line_key'],
      if (partial) 'line_key': const Uuid().v4(),
      'void_reason': reason,
    },
  );

  Future<CartLine?> markItemFree(
    CartLine line,
    num count,
    String reason, {
    required bool remember,
  }) async {
    final text = reason.trim();
    if (!cartEditable ||
        !supportsFreeItemReasons ||
        line.isFree ||
        line.voided ||
        !validSaleQuantity(count) ||
        count > line.quantity ||
        text.isEmpty ||
        text.length > 250) {
      return null;
    }

    CartLine? result;
    await register.run(() async {
      final index = cart.indexOf(line);
      if (index < 0 || commandPending.value) return;
      if (!checkProductEdit(line, CartProductEdit.free)) return;
      final split = _splitLine(line, count);
      final remaining = split.remaining;
      if (remaining != null && cart.length >= 60) {
        throw const FormatException('CART_LIMIT');
      }
      final free = _newOrderLine(split.removed.withLineEdits({
        ...split.removed.withDiscount().lineEdits,
        'is_free': true,
        'free_reason': text,
      }));
      totalOf(free);
      if (remaining != null) totalOf(remaining);

      final items = cart.toList()..replaceRange(index, index + 1, [
        if (remaining != null) remaining,
        free,
      ]);
      final voids = [
        ...voidedLines,
        if (line.submitted)
          _voidPortion(split.removed, partial: remaining != null, reason: text),
      ];
      final writeDraft = _draftWriter(items, voids);
      await _cartWrites;
      await database.transaction(() async {
        if (remember) await database.rememberFreeItemReason(text);
        await writeDraft();
      });
      cart.assignAll(items);
      if (identical(_lastAdded.value, line)) _lastAdded.value = remaining ?? free;
      voidedLines.assignAll(voids);
      _cartSaveFailed = false;
      result = free;
    });
    return result;
  }

  Future<CartLine?> deleteQuantity(
    CartLine line,
    num count,
    String reason,
    bool remember,
  ) async {
    CartLine? remaining;
    if (!cartEditable || reason.trim().isEmpty || reason.length > 250)
      return null;
    await register.run(() async {
      final index = cart.indexOf(line);
      if (index < 0 ||
          !validSaleQuantity(count) ||
          count > line.quantity ||
          commandPending.value)
        return;
      final split = _splitLine(line, count);
      final kept = split.remaining;
      final nextCart = cart.toList();
      final nextVoids = voidedLines.toList();
      if (kept == null) {
        nextCart.removeAt(index);
      } else {
        totalOf(kept);
        nextCart[index] = kept;
      }
      if (line.submitted) {
        final removed = _voidPortion(
          split.removed,
          partial: kept != null,
          reason: reason.trim(),
        );
        totalOf(removed);
        nextVoids.add(removed);
      }
      final writeDraft = _draftWriter(nextCart, nextVoids);
      await _cartWrites;
      await database.transaction(() async {
        await database.recordItemDeletion(
          product: line.product['id'] as String,
          quantity: count,
          reason: reason.trim(),
          remember: remember,
          operatorId: operator.value?.id,
          billId: _activeBill.value?.id,
        );
        await writeDraft();
      });
      cart.assignAll(nextCart);
      if (identical(_lastAdded.value, line)) _lastAdded.value = kept;
      voidedLines.assignAll(nextVoids);
      if (cart.isEmpty && _activeBill.value == null) {
        _quoteContext.value = null;
        _billDiscount.value = null;
      }
      _cartSaveFailed = false;
      remaining = kept;
    });
    return remaining;
  }

  void quantity(int index, int amount) {
    if (!cartEditable || index < 0 || index >= cart.length) return;
    if (amount <= 0) {
      final removed = cart.removeAt(index);
      if (identical(_lastAdded.value, removed)) _lastAdded.value = null;
      if (cart.isEmpty && _activeBill.value == null) _billDiscount.value = null;
      if (removed.submitted) {
        voidedLines.add(
          removed.withQuantity(
            removed.quantity,
            order: {...removed.order, 'status': 'void'},
          ),
        );
      }
      if (cart.isEmpty && _activeBill.value == null) _quoteContext.value = null;
      _saveCart();
    } else if (cart[index].canEditQuantity && amount <= 999) {
      replaceCartLine(cart[index], cart[index].withQuantity(amount));
    }
  }

  CartLine? replaceCartLine(CartLine original, CartLine replacement) {
    if (!cartEditable) return null;
    return _replaceCartLine(original, replacement);
  }

  CartLine? replaceEmployeeAssignments(
    CartLine original,
    List<EmployeeCommission> assignments,
  ) {
    if (!canEditEmployeeAssignments || original.voided) return null;
    return _replaceCartLine(original, original.withCommissions(assignments));
  }

  CartLine? _replaceCartLine(CartLine original, CartLine replacement) {
    final index = cart.indexOf(original);
    if (index < 0) return null;
    if (!original.canEditQuantity && replacement.quantity != original.quantity) {
      return null;
    }
    if (original.order['online_order'] != null) {
      replacement = replacement.withQuantity(replacement.quantity, order: {
        ...replacement.order,
        'online_order': original.order['online_order'],
        'online_order_product_id': original.order['online_order_product_id'],
      });
    }
    try {
      if (replacement.hasLineEdits && !supportsCartLineEdits) {
        throw const FormatException('CART_LINE_UPGRADE_REQUIRED');
      }
      totalOf(replacement);
      cart[index] = replacement;
      if (identical(_lastAdded.value, original)) _lastAdded.value = replacement;
      _saveCart();
      return replacement;
    } catch (error) {
      register.showError(error);
      return null;
    }
  }

  CartLine? reorderCartLine(CartLine line) {
    if (!cartEditable || line.voided || !cart.contains(line)) return null;
    if (line.canEditQuantity) {
      final quantity = normalizedQuantity(line.quantity + 1);
      if (!validSaleQuantity(quantity)) return null;
      final added = replaceCartLine(line, line.withQuantity(quantity));
      if (added != null) _lastAdded.value = added;
      return added;
    }
    try {
      final product = cartCatalogProduct(line);
      if (product == null) return null;
      return add(
        CartLine.fromCatalog(product, {
          'portion_id': line.portion?['id'],
          'quantity': 1,
        }, line.modifiers.map((row) => row['id'] as String).toSet()),
      );
    } catch (error) {
      register.showError(error);
      return null;
    }
  }

  Json? cartCatalogProduct(CartLine line) {
    final product = products
        .where((row) => row['id'] == line.product['id'])
        .firstOrNull;
    if (product == null) register.showError(CartLine.unavailable);
    return product;
  }

  Future<Json?> checkout(
    List<Json> payments, {
    String? assignedCustomerId,
    int tip = 0,
    bool closeSaleOnSuccess = false,
    bool printReceipt = true,
    Json? receiptTemplate,
    void Function()? onCompleted,
  }) async {
    Json? completed;
    final drawerConfig = _printerConfig(config);
    final printContext = jsonObject(jsonDecode(jsonEncode(context)));
    // Older cached payment types only carry the kind.
    final cashPaymentTypeIds = {
      for (final type in quotePaymentTypes)
        if (type['payment_type_group'] == 'Cash' ||
            (type['payment_type_group'] == null && type['kind'] == 'cash'))
          type['id'],
    };
    await register.run(() async {
      requireUserAction(context, operator.value!.role, 'allow_process_payment');
      if (cart.any((line) => line.needsEmployee)) {
        throw const FormatException('EMPLOYEE_ASSIGNMENT_REQUIRED');
      }
      if (tip != 0 && !supportsSaleTips) {
        throw const FormatException('SERVER_UPGRADE_REQUIRED');
      }
      await flushCart();
      final tableSale = tableMode != 'disabled' && tableId.value != null;
      final rounding = paymentRounding(payments, tip: tip);
      completed = await register.sendCommand(RegisterAction.checkout, {
        ..._cartCommand(),
        if (register.directOnlineSales && activeBillId != null)
          'cart_unchanged': !hasUnsavedBillChanges,
        if (register.directOnlineSales) ...{
          'print_receipt': printReceipt,
          'local_receipt_template': ?receiptTemplate,
        },
        if (assignedCustomerId != null) 'customer_id': assignedCustomerId,
        'payments': payments,
        if (rounding != 0) 'currency_rounding_minor': rounding,
        if (rounding != 0) 'currency_rounding_rule': currencyRoundingRule,
        if (tip != 0) 'tip_minor': tip,
      });
      final sale = completed?['hosted_sale'] ?? completed?['sale'];
      if (sale is Map) {
        customerDisplayCompleted.value = CustomerCheckoutCompleted(jsonObject(sale));
      }
      customerDisplayPayment.value = null;
      clearCart();
      if (tableMode == 'required' || (closeSaleOnSuccess && tableSale)) {
        tab.value = tablesTab;
      } else if (closeSaleOnSuccess) {
        tab.value = SalesRegister.sellTab;
      }
      message.value = 'SAVED';
      if (storeOperations || paired.value) {
        await register.refreshAfterStoreOperation();
      }
      register.wakeSaleSync();
    });
    if (completed != null) {
      // Close the paid cart before waiting for the drawer and receipt printer.
      onCompleted?.call();
      final hostedSale = completed!['hosted_sale'];
      final hostedPayments = hostedSale is Map ? hostedSale['payments'] : null;
      final settledPayments = hostedPayments is List
          ? jsonRows(hostedPayments)
          : payments;
      final hasCashTender = settledPayments.any((payment) {
        final amount = payment['amount_minor'];
        if ((payment['entry_type'] ?? 'tender') != 'tender' ||
            amount is! int ||
            amount <= 0) {
          return false;
        }
        final group = hostedPayments is List
            ? payment['payment_type_group']
            : null;
        return group == null
            ? cashPaymentTypeIds.contains(payment['payment_type_id'])
            : group == 'Cash';
      });
      if (hasCashTender) {
        try {
          await _openDrawer(drawerConfig);
        } catch (error) {
          register.showError(error is FormatException ? error :
              const FormatException('cash_drawer_checkout_failed'));
        }
      }
    }
    if (completed != null && printReceipt) {
      final hosted = completed!['hosted_sale'];
      final snapshot = completed!['sale'];
      if (hosted is Map) {
        await printHostedPaidSale(jsonObject(hosted), printContext: printContext, receiptTemplate: receiptTemplate, automatic: true);
      } else if (snapshot is Map) {
        await printCompletedSale(LocalSale.fromJson(jsonObject(snapshot)), printContext: printContext, receiptTemplate: receiptTemplate, automatic: true);
      } else {
        message.value = 'receipt_snapshot_unavailable';
      }
    }
    return completed;
  }

  Json _cartCommand() => {
    ..._cartSaleFields,
    if (supportsCartLineEdits) 'cart_line_edits_version': 1,
    'bill_id': _activeBill.value?.id,
    'bill_revision': _activeBill.value?.revision,
    'price_list_rule_id': selectedPriceListRule,
    if (_selectedTaxRule.value != null) 'tax_rule_id': selectedTaxRuleId,
    'table_id': tableMode == 'disabled' ? null : tableId.value,
    if ((_tableMove.value?.additional ?? _additionalTableBill.value) &&
        tableMode != 'disabled')
      'additional_table_bill': true,
    if (hasTableMove) 'move_table': true,
    if (promptGuestCover || (tableMode != 'disabled' && tableId.value != null))
      'guest_cover': guestCover.value,
    if (!requiresCashierShift && selectedPostingDate.value != null)
      'posting_date': selectedPostingDate.value,
    'customer_id': customerId.value,
    if (supportsSaleNotes) 'note': saleNote.value,
    if (supportsBillDiscount) 'bill_discount': billDiscountJson(billDiscount),
    'currency': currency,
    'exchange_rate': exchangeRate,
    'total_minor': cartTotal,
    'quote': cart.map((line) => line.quote(quoteConfig)).toList(),
    if (voidedLines.isNotEmpty)
      'voided_lines': voidedLines
          .where((line) => line.order['void_reason'] != null)
          .map((line) => line.request)
          .toList(),
    'expected_context': operatingContext,
  };
}
