import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../shared/detail_dialog.dart';
import 'package:get/get.dart';

import '../../shared/seating_labels.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../shared/dialog_action_bar.dart';
import '../../core/pos_api.dart';
import '../../core/api_endpoint.dart';
import '../../core/bill_information.dart';
import '../../shared/forms/posting_date_picker.dart';
import '../../shared/note_dialog_widget.dart';
import '../../core/pricing.dart';
import '../../core/register_database.dart' show HeldBill;
import '../../core/register_therapists.dart'
    show cachedEmployeeAssignment, registerSupportsTherapists;
import '../../global.dart';
import '../../helpers/helper.dart';
import '../bookings/booking_controller.dart';
import '../bookings/booking_model.dart';
import '../bookings/widgets/booking_detail_widget.dart';
import '../bookings/widgets/booking_tile.dart';
import '../customers/customer_controller.dart';
import '../../ui/shared_widgets.dart';
import 'sale/cart_line.dart';
import 'sale/employee_commission.dart';
import 'sale/split_bill.dart';
import 'sale/sale_service.dart';
import '../sale_list/widgets/sale_detail_dialog_widget.dart';
import 'sale/sale_history_entry.dart' show SaleHistoryEntry, SaleHistoryStatus;
import 'sale/cart_action.dart';
import 'sale/catalog_navigation.dart';
import 'sale/sale_screen_settings.dart';
import 'sale/widgets/sale_screen_setting_dialog_widget.dart';
import 'sale/widgets/confirm_exit_sale_dialog_widget.dart';
import 'sale/widgets/quick_pay_dialog.dart';
import 'sale/widgets/payment_dialog.dart';
import '../printing/templates/pos_receipt.dart';
import '../printing/receipt_template_picker.dart';
import 'sale/widgets/void_bill_note.dart';
import 'sale/widgets/split_bill_dialog_widget.dart';
import 'sale/widgets/delete_cart_item_dialog.dart';
import 'sale/widgets/assign_employee_dialog.dart';
import 'sale/widgets/change_price_dialog.dart';
import 'sale/widgets/change_tax_rule_dialog_widget.dart';
import 'sale/widgets/change_sale_type_dialog_widget.dart';
import 'sale/widgets/select_delivery_company_dialog_widget.dart';
import 'sale/widgets/free_item_dialog.dart';
import 'sale/widgets/item_discount_dialog.dart';
import 'sale/widgets/product_options_dialog.dart';
import 'sale/widgets/open_product_dialog_widget.dart';
import 'sale/widgets/select_customer_dialog_widget.dart';
import 'sale/widgets/scan_memeber_card_dialog_widget.dart';
import 'sale/widgets/switch_menu_dialog_widget.dart';
import 'sale/widgets/switch_price_list_dialog_widget.dart';
import 'sale/widgets/reprint_kot_dialog.dart';
import 'sale/widgets/select_table_number_widget.dart';
import 'sales_register.dart';
import 'table/widgets/table_bills_dialog.dart';
import 'table/order_desk_history.dart';

part 'methods.dart';
part 'table/methods.dart';
part 'sale/customer/customer_methods.dart';
part 'sale/bill_information_controller_methods.dart';

enum OrderDeskTab { tables, pending, delivery }

class SaleController extends GetxController {
  SaleController(this.service, {this.onOpenOperatingSetup});

  final SaleService service;
  final Future<void> Function(BuildContext)? onOpenOperatingSetup;
  final productCardLayout = ProductCardLayout.imageTop.obs;
  final favoritesOnly = false.obs;
  final search = TextEditingController();
  final catalogScroll = ScrollController(keepScrollOffset: false);
  final term = ''.obs;
  final section = RxnString();
  final selectedLine = Rxn<CartLine>();
  final _employeePhotos = <(String, String, String, String), Future<Uint8List?>>{};
  final tablePickerVersion = 0.obs;
  final openingTable = false.obs;
  bool _requestedBillPromptOpen = false;
  final orderDeskTab = OrderDeskTab.tables.obs;
  final pendingBillCards = false.obs;
  final tablePlanGrid = false.obs;
  final deliveryBillCards = RxnBool();
  final expandedSections = <String>{}.obs;
  Timer? _searchDebounce;
  Worker? _navigation;
  Worker? _catalogUpdates;
  Worker? _profileUpdates;
  String? _lastDefaultSection;
  bool _confirmingSubmit = false;
  bool _confirmingOperatingSetup = false;

  CatalogNavigation get catalogNavigation => service.catalogNavigation;
  SaleScreenSettings get screenSettings => service.screenSettings.value;
  RxBool get showTableStatusLegend => service.showTableStatusLegend;
  RxBool get showCreateOrderFab => service.showCreateOrderFab;
  List<Json> get sectionPath {
    final navigation = catalogNavigation;
    return navigation
        .pathTo(section.value)
        .where(
          (node) =>
              !navigation.restrictToRoot || node['id'] != navigation.rootId,
        )
        .toList();
  }

  List<Json> get visibleFolders => term.value.isEmpty
      ? catalogNavigation.childrenOf(section.value)
      : const [];

  String? get defaultSection {
    final id = service.rootMenuId;
    return service.restrictToDefaultMenu &&
            catalogNavigation.byId.containsKey(id)
        ? id
        : null;
  }

  bool get canGoUp =>
      favoritesOnly.value ||
      (section.value != null &&
          (!service.restrictToDefaultMenu || section.value != defaultSection));

  void openSection(String? id) {
    if (service.restrictToDefaultMenu) id ??= defaultSection;
    if (id != null && !catalogNavigation.byId.containsKey(id)) return;
    if (id == section.value && !favoritesOnly.value && term.value.isEmpty) {
      scrollCatalogToTop();
      return;
    }
    favoritesOnly.value = false;
    clearSearch();
    section.value = id;
    expandedSections.addAll(sectionPath.map((node) => node['id'] as String));
  }

  void scrollCatalogToTop() {
    if (!catalogScroll.hasClients) return;
    catalogScroll.animateTo(
      catalogScroll.position.minScrollExtent,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void toggleSection(String id) {
    if (!expandedSections.remove(id)) expandedSections.add(id);
  }

  void goUp() {
    if (!canGoUp) return;
    final id = section.value;
    openSection(
      id == null || id == defaultSection ? null : catalogNavigation.parentOf(id),
    );
  }

  Future<void> reloadMenu() async {
    if (service.busy.value) return;
    if (await service.reloadMenu() && !isClosed) resetCatalog();
  }

  Future<void> reloadProfileSection(ProfileReload scope) async {
    if (service.busy.value) return;
    final reloaded = await service.register.reloadProfileSection(scope);
    if (reloaded && !isClosed && scope == ProfileReload.catalog) resetCatalog();
  }

  Future<void> switchMenu(BuildContext context) async {
    final menus = service.availableCatalogMenus;
    if (menus.length < 2) return;
    final profileId = service.installation.value?.profileId;
    final menuId = await showDialog<String>(
      context: context,
      builder: (_) => SwitchMenuDialogWidget(
        menus: menus,
        currentMenuId: service.rootMenuId,
      ),
    );
    if (!context.mounted ||
        isClosed ||
        profileId != service.installation.value?.profileId ||
        menuId == null) {
      return;
    }
    if (menuId == service.rootMenuId) {
      favoritesOnly.value = false;
    } else if (service.selectCatalogMenu(menuId)) {
      favoritesOnly.value = false;
      resetCatalog();
    }
  }

  Future<void> openScreenSettings() async {
    if (!service.register.hasActiveOperator) {
      service.message.value = 'PERMISSION_DENIED';
      return;
    }
    if (service.busy.value) return;
    service.message.value = null;
    final context = Get.context;
    if (context == null) return;
    await showResponsiveDialog<void>(
      context: context,
      builder: (_) => SaleScreenSettingDialogWidget(
        initialSettings: screenSettings,
        catalogMode: catalogNavigation.mode,
        save: service.saveScreenSettings,
        message: service.message,
      ),
      barrierDismissible: false,
    );
  }

  Future<void> changeTaxRule(BuildContext context) async {
    if (!service.canChangeTaxRule) return;
    final profileId = service.installation.value?.profileId;
    final generation = service.billGeneration;
    final id = await showDialog<String>(
      context: context,
      builder: (_) => ChangeTaxRuleDialogWidget(
        rules: service.taxRules,
        selectedId: service.selectedTaxRuleId,
      ),
    );
    if (!context.mounted || isClosed || id == null ||
        generation != service.billGeneration ||
        profileId != service.installation.value?.profileId) {
      return;
    }
    service.selectTaxRule(id);
  }

  Future<void> switchPriceList(BuildContext context) async {
    if (!service.canSwitchPriceListRule) return;
    final profileId = service.installation.value?.profileId;
    final generation = service.billGeneration;
    final id = await showDialog<String>(
      context: context,
      builder: (_) => SwitchPriceListDialogWidget(
        rules: service.priceListRules,
        selectedId: service.selectedPriceListRule,
        defaultName: service.defaultPriceListRuleName,
      ),
    );
    if (!context.mounted || isClosed || id == null ||
        generation != service.billGeneration ||
        profileId != service.installation.value?.profileId) {
      return;
    }
    service.selectPriceListRule(id.isEmpty ? null : id);
  }

  Future<void> reprintKOT(BuildContext context) async {
    if (!service.canReprintSubmittedKOT) return;
    await showReprintKOTDialog(context, service);
  }

  bool get showTablePlan =>
      service.tableMode != 'disabled' &&
      (service.tab.value == SalesRegister.tablesTab ||
          service.needsTableSelection);

  List<Json> get visibleProducts => service.filterProducts(
    sortForDisplay: true,
    term: term.value,
    section: section.value,
    favoritesOnly: favoritesOnly.value,
  );

  @override
  void onInit() {
    super.onInit();
    resetCatalog();
    var profileId = service.installation.value?.profileId;
    _profileUpdates = ever(service.installation, (setup) {
      if (profileId == setup?.profileId) return;
      profileId = setup?.profileId;
      orderDeskTab.value = OrderDeskTab.tables;
      favoritesOnly.value = false;
      selectedLine.value = null;
      resetCatalog();
    });
    _catalogUpdates = ever(service.register.snapshot, (_) {
      final navigation = catalogNavigation;
      expandedSections.removeWhere((id) => !navigation.byId.containsKey(id));
      final rootChanged = _lastDefaultSection != defaultSection;
      _lastDefaultSection = defaultSection;
      if (rootChanged ||
          (service.restrictToDefaultMenu && section.value == null) ||
          (section.value != null &&
              !navigation.byId.containsKey(section.value))) {
        openSection(defaultSection);
      }
    });
    _navigation = ever(service.tab, (_) {
      resetCatalog();
      selectedLine.value = null;
    });
  }

  void searchChanged(String input) {
    _searchDebounce?.cancel();
    final next = input.trim().toLowerCase();
    if (next == term.value) return;
    _searchDebounce = Timer(const Duration(milliseconds: 700), () {
      term.value = next;
    });
  }

  Json? searchSubmitted(String input) {
    final product = service.productByCode(
      input,
      favoritesOnly: favoritesOnly.value,
    );
    if (product != null) clearSearch();
    return product;
  }

  void clearSearch() {
    _searchDebounce?.cancel();
    search.clear();
    term.value = '';
  }

  void resetCatalog() {
    clearSearch();
    section.value = defaultSection;
    _lastDefaultSection = defaultSection;
    expandedSections.clear();
    expandedSections.addAll(sectionPath.map((node) => node['id'] as String));
  }

  void replaceLine(CartLine original, CartLine next) {
    final wasSelected = identical(original, selectedLine.value);
    final saved = service.replaceCartLine(original, next);
    if (saved != null && wasSelected) selectedLine.value = saved;
  }

  void selectLine(CartLine line) {
    selectedLine.value = identical(selectedLine.value, line) ? null : line;
  }

  void reorderLine(CartLine line) {
    final updated = service.reorderCartLine(line);
    if (updated != null && line.canEditQuantity) selectedLine.value = updated;
  }

  @override
  void onClose() {
    _catalogUpdates?.dispose();
    _profileUpdates?.dispose();
    _navigation?.dispose();
    _searchDebounce?.cancel();
    search.dispose();
    catalogScroll.dispose();
    super.onClose();
  }
}
