import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';

import '../features/mini_apps/mini_apps_screen.dart';
import '../features/bookings/booking_binding.dart';
import '../features/bookings/booking_controller.dart';
import '../features/bookings/booking_screen.dart';
import '../features/therapist/therapist_binding.dart';
import '../features/therapist/therapist_screen.dart';
import '../features/manages/manage_sreen.dart';
import '../features/customer_display/customer_display_binding.dart';
import '../features/customer_display/customer_display_controller.dart';
import '../features/notifications/notification_controller.dart';
import '../features/notifications/notification_screen.dart';
import '../features/online_orders/online_order_binding.dart';
import '../features/online_orders/online_order_controller.dart';
import '../features/online_orders/online_order_service.dart';
import '../features/online_orders/online_order_screen.dart';
import '../features/online_orders/widgets/online_order_notification.dart';
import '../features/online_orders/widgets/online_order_app_bar.dart';
import '../features/sales/table/order_desk.dart';
import '../auths/login_binding.dart';
import '../auths/login_screen.dart';
import '../auths/login_service.dart';
import '../auths/widgets/login_status.dart';
import '../auths/widgets/switch_user_dialog_widget.dart';
import '../auths/widgets/profile_switch_button.dart';
import '../core/pos_api.dart';
import '../features/customers/customer_binding.dart';
import '../features/customers/customer_controller.dart';
import '../features/customers/customer_screen.dart';
import '../features/settings/setting_binding.dart';
import '../features/settings/setting_controller.dart';
import '../features/settings/setting_services.dart';
import '../features/settings/setting_screen.dart';
import '../features/settings/theme_settings.dart';
import '../features/register/register_controller.dart';
import '../features/sales/sale_binding.dart';
import '../features/table_plan/table_plan_binding.dart';
import '../features/sales/sale_controller.dart';
import '../features/sales/sale_screen.dart';
import '../features/sales/sale/qr_sell_view.dart';
import '../features/sales/sale/cart_action.dart';
import '../features/sales/sale/widgets/sale_cart_screen.dart';
import '../features/sales/sale/sell_view.dart';
import '../features/sales/sale/widgets/sale_screen_settings_menu.dart';
import '../features/sales/table/order_desk_history.dart';
import '../shared/forms/search_input_field.dart';
import '../features/sales/table/pending_orders_button.dart';
import '../features/sale_list/sale_list_screen.dart';
import '../features/sale_list/sale_list_binding.dart';
import '../features/sale_list/sale_list_controller.dart';
import '../features/sale_list/sale_list_services.dart';
import '../features/sales/sale/sale_service.dart';
import '../features/sales/table/widgets/table_status_label.dart';
import '../features/sales/sale/widgets/confirm_exit_sale_dialog_widget.dart';
import '../features/shifts/widgets/open_shift_dialog_widget.dart';
import '../helpers/helper.dart';
import '../shared/app_theme.dart';
import '../shared/brand_mark.dart';
import '../shared/connection_status_widget.dart';
import '../shared/network_cached_image_widget.dart';
import '../shared/register_toast.dart';
import '../shared/register_app_bar.dart';
import '../shared/register_navigation_rail.dart';
import '../shared/seating_labels.dart';
import '../shared/window_fullscreen.dart';
import 'operator_profile_view.dart';
import 'pos_splash_screen.dart';
import 'shared_widgets.dart';
import 'shift_view.dart';
import 'translations.dart';

class PosApp extends StatefulWidget {
  const PosApp({
    super.key,
    this.initialLocale = const Locale('km'),
    this.themeSettings,
  });

  final Locale initialLocale;
  final ThemeSettings? themeSettings;

  @override
  State<PosApp> createState() => _PosAppState();
}

class _PosAppState extends State<PosApp> {
  RegisterController get controller => Get.find<RegisterController>();

  @override
  void reassemble() {
    super.reassemble();
    // GetMaterialApp registers translations on startup. Refresh them on hot reload too.
    Get.addTranslations(PosTranslations().keys);
  }

  @override
  Widget build(BuildContext context) => GetMaterialApp(
    initialBinding: BindingsBuilder(() {
      LoginBinding(controller).dependencies();
      SettingBinding(controller, themeSettings: widget.themeSettings)
          .dependencies();
    }),
    title: 'ePOS',
    debugShowCheckedModeBanner: false,
    locale: Get.locale ?? widget.initialLocale,
    fallbackLocale: const Locale('en'),
    supportedLocales: const [Locale('km'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    translations: PosTranslations(),
    theme: widget.themeSettings?.selection.buildTheme() ?? AppTheme.light,
    themeMode: ThemeMode.light,
    builder: (_, navigator) => WindowFullscreen(
      onError: () => controller.message.value = 'window_fullscreen_failed',
      child: RegisterFeedbackLayer(controller: controller, child: navigator!),
    ),
    home: Obx(
      () => switch (controller.stage.value) {
        RegisterStage.loading => PosSplashScreen(
          error: controller.message.value == null
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    RegisterNotice(controller.message.value),
                    RegisterButton(
                      'refresh',
                      onPressed: controller.initializeRegister,
                    ),
                  ],
                ),
        ),
        RegisterStage.ready => RegisterShell(controller),
        _ => const LoginScreen(),
      },
    ),
  );
}

/// Keeps register feedback above the navigator, including its modal routes.
class RegisterFeedbackLayer extends StatelessWidget {
  const RegisterFeedbackLayer({
    super.key,
    required this.controller,
    required this.child,
  });

  final RegisterController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => Obx(() {
    String? message;
    if (controller.stage.value == RegisterStage.ready) {
      message = controller.commandPending.value
          ? (controller.directOnlineSales ? 'cloud_sale_retry_required' : 'STORE_COMMAND_PENDING')
          : controller.message.value;
    } else if (controller.stage.value == RegisterStage.locked &&
        LoginStatus.isPinToast(controller.message.value)) {
      message = controller.message.value;
    }
    return SeatingLabels(
      useRooms: controller.usesRoomLabels,
      child: RegisterToastHost(
        message: message,
        onDismissed: (dismissed) {
          if (controller.message.value == dismissed &&
              (CartProductEdit.isWarning(dismissed) ||
                  dismissed == 'MERGE_SAME_BILL' ||
                  dismissed == 'exchange_rate_updated' ||
                  dismissed == 'exchange_rate_refresh_pending' ||
                  (controller.stage.value == RegisterStage.locked &&
                      LoginStatus.isPinToast(dismissed)))) {
            controller.message.value = null;
          }
        },
        child: child,
      ),
    );
  });
}

class RegisterShell extends StatefulWidget {
  const RegisterShell(this.controller, {super.key});

  final RegisterController controller;

  @override
  State<RegisterShell> createState() => _RegisterShellState();
}

class _RegisterShellState extends State<RegisterShell> {
  RegisterController get controller => widget.controller;
  bool _choosingExit = false;
  bool _drawerOpen = false;
  bool _billCartOpen = false;
  bool _tableSaleOpening = false;
  Route<void>? _tableSaleRoute;
  Worker? _tableSaleWatcher;
  late final NotificationController _notifications;

  void _requestBillCart() {
    if (!mounted) return;
    if (MediaQuery.sizeOf(context).width >= 800) {
      controller.selectTab(RegisterController.sellTab);
      return;
    }
    if (_billCartOpen) return;
    _billCartOpen = true;
    final sales = controller.sales;
    final billId = sales.activeBillId;
    final actor = controller.operator.value;
    final profile = controller.installation.value?.profileId;
    final fromCatalog = _tableSaleRoute != null || controller.tab.value == RegisterController.sellTab;
    // Let bill choosers and loading dialogs close before presenting the cart.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || sales.activeBillId != billId ||
          controller.operator.value != actor ||
          controller.installation.value?.profileId != profile) {
        _billCartOpen = false;
        return;
      }
      if (MediaQuery.sizeOf(context).width >= 800) {
        _billCartOpen = false;
        controller.selectTab(RegisterController.sellTab);
        return;
      }
      final navigator = Navigator.of(context, rootNavigator: true);
      FocusManager.instance.primaryFocus?.unfocus();
      try {
        await navigator.push<void>(MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (cartContext) => SaleCartScreen(
            onBack: () => _leaveSale(!fromCatalog, () {
              if (cartContext.mounted) Navigator.of(cartContext).pop();
            }),
            onAddProducts: () {
              if (!cartContext.mounted ||
                  ModalRoute.of(cartContext)?.isCurrent != true) {
                return;
              }
              Navigator.of(cartContext).pop();
              if (_tableSaleRoute == null &&
                  controller.tab.value != RegisterController.sellTab) {
                _requestTableSale();
              }
            },
            onOrderFinished: () {
              if (!cartContext.mounted ||
                  ModalRoute.of(cartContext)?.isCurrent != true) {
                return;
              }
              Navigator.of(cartContext).pop();
              if (sales.tableId.value == null) _closeTableSale();
            },
          ),
        ));
      } finally {
        _billCartOpen = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _closeTableSale() {
    final route = _tableSaleRoute;
    if (route == null || !route.isActive) return;
    route.navigator?.removeRoute(route);
  }

  void _requestTableSale() {
    if (!mounted || _tableSaleRoute != null || _tableSaleOpening) return;
    if (MediaQuery.sizeOf(context).width >= 800 ||
        controller.tab.value != RegisterController.tablesTab) {
      controller.selectTab(RegisterController.sellTab);
      return;
    }
    _tableSaleOpening = true;
    final actor = controller.operator.value;
    final profile = controller.installation.value?.profileId;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || actor != controller.operator.value ||
          profile != controller.installation.value?.profileId ||
          controller.tab.value != RegisterController.tablesTab) {
        _tableSaleOpening = false;
        return;
      }
      if (MediaQuery.sizeOf(context).width >= 800) {
        _tableSaleOpening = false;
        controller.selectTab(RegisterController.sellTab);
        return;
      }
      final route = MaterialPageRoute<void>(
        fullscreenDialog: true,
        settings: const RouteSettings(name: 'table-sale'),
        builder: _buildTableSale,
      );
      _tableSaleRoute = route;
      _tableSaleOpening = false;
      Get.find<SaleController>().selectedLine.value = null;
      FocusManager.instance.primaryFocus?.unfocus();
      try {
        await Navigator.of(context, rootNavigator: true).push(route);
      } finally {
        if (identical(_tableSaleRoute, route)) _tableSaleRoute = null;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Widget _buildTableSale(BuildContext pageContext) {
    final sale = Get.find<SaleController>();
    void back() => _leaveSale(true, () {
      if (pageContext.mounted) Navigator.of(pageContext).pop();
    });
    return OrderDeskHistory(
      sales: controller.sales,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) { if (!didPop) back(); },
        child: Scaffold(
          key: const ValueKey('table-sale-stack'),
          body: SafeArea(child: Obx(() => _withOperatingSetupOverlay(
              visible: controller.needsOperatingSetup,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  child: RegisterAppBar(
                    leading: IconButton(
                      tooltip: pageContext.seatingText('back_to_table_plan'),
                      onPressed: back,
                      icon: const BackButtonIcon(),
                    ),
                    title: _SaleHeading(controller.sales),
                    search: SearchInputField(
                      controller: sale.search, onChanged: sale.searchChanged,
                      onClear: sale.clearSearch,
                      onSubmitted: (input) {
                        final product = sale.searchSubmitted(input);
                        if (product != null) sale.addProduct(pageContext, product);
                      },
                    ),
                    onCloseProductSearch: sale.clearSearch,
                    actions: [
                      if (WindowFullscreen.isAvailable(pageContext))
                        const WindowFullscreenButton(),
                      if (Theme.of(pageContext).platform == TargetPlatform.android ||
                          Theme.of(pageContext).platform == TargetPlatform.iOS)
                        IconButton(tooltip: 'qr_sell'.tr, icon: const Icon(Icons.qr_code_scanner_rounded),
                          onPressed: () => Navigator.of(pageContext).push<void>(
                            MaterialPageRoute(builder: (_) => const QrSellView()))),
                      if (controller.tableMode != 'required') const PendingOrdersButton(),
                      const SaleScreenSettingsMenu(),
                    ],
                  ),
                ),
                const Divider(height: 1),
                const Expanded(child: SellView()),
              ]),
          ))),
        ),
      ),
    );
  }

  Future<void> _switchUser() async {
    if (!mounted || controller.busy.value) return;
    controller.message.value = null;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SwitchUserDialogWidget(service: Get.find<LoginService>()),
    );
  }

  Widget _withOperatingSetupOverlay({
    required bool visible,
    required Widget child,
  }) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (visible)
        PositionedDirectional(
          top: 12,
          start: 12,
          end: 12,
          child: _operatingSetupButton(),
        ),
    ],
  );

  Widget _operatingSetupButton() => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: FilledButton.tonal(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          elevation: 4,
          backgroundColor: AppColors.warning,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        ),
        onPressed: controller.canOpenOperatingSession
            ? () => openRegisterOperatingSetup(context, controller)
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            const Icon(Icons.schedule, size: 18),
            Flexible(
              child: Text(
                (controller.mobileOrderMode
                        ? 'device_mode_wait_for_pos'
                        : controller.needsCashierShift
                        ? 'open_shift'
                        : 'open_day')
                    .tr,
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    ),
  );

  Future<void> _leaveSale(bool selling, VoidCallback navigate) async {
    if (_choosingExit || Get.find<SaleController>().openingTable.value) return;
    final service = controller.sales;
    if (!selling || !service.hasNewOrderItems) {
      navigate();
      return;
    }
    if (!service.cartEditable) return;
    final generation = service.billGeneration;
    _choosingExit = true;
    try {
      final choice = await showDialog<SaleExitChoice>(
        context: context,
        builder: (_) =>
            ConfirmExitSaleDialogWidget(canSubmit: service.canSubmit),
      );
      if (!mounted ||
          choice == null ||
          generation != service.billGeneration ||
          !service.cartEditable) {
        return;
      }
      final saved = await switch (choice) {
        SaleExitChoice.hold => service.holdCart(),
        SaleExitChoice.submit => service.submitOrder(),
        SaleExitChoice.continueWithoutSaving => service.discardCart(),
      };
      if (mounted && saved) navigate();
    } finally {
      _choosingExit = false;
    }
  }

  @override
  void initState() {
    super.initState();
    SaleBinding(controller).dependencies();
    CustomerDisplayBinding(controller).dependencies();
    controller.sales.onOpenBillCart = _requestBillCart;
    controller.sales.onOpenTableSale = _requestTableSale;
    _tableSaleWatcher = ever(controller.sales.tableId, (_) {
      if (_tableSaleRoute == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && controller.sales.tableId.value == null &&
            (controller.sales.cart.isEmpty || controller.sales.needsTableSelection)) {
          _closeTableSale();
        }
      });
    });
    TablePlanBinding(controller).dependencies();
    SaleListBinding(controller).dependencies();
    CustomerBinding(controller).dependencies();
    BookingBinding(controller).dependencies();
    TherapistBinding(controller).dependencies();
    SettingBinding(controller).dependencies();
    OnlineOrderBinding(controller).dependencies();
    if (!Get.isRegistered<NotificationController>()) {
      // The shell owns notifications even when it mounts under a dialog.
      Get.put(
        NotificationController(
          controller,
          Get.find<OnlineOrderService>(),
          Get.find<BookingController>(),
        ),
        permanent: true,
      );
    }
    _notifications = Get.find<NotificationController>();
    if (controller.offerPinSetup) {
      controller.offerPinSetup = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showPinOffer(context, controller);
      });
    }
  }

  @override
  void dispose() {
    _tableSaleWatcher?.dispose();
    if (controller.sales.onOpenBillCart == _requestBillCart) {
      controller.sales.onOpenBillCart = null;
    }
    if (controller.sales.onOpenTableSale == _requestTableSale) {
      controller.sales.onOpenTableSale = null;
    }
    TablePlanBinding.dispose();
    Get.delete<NotificationController>(force: true);
    Get.delete<OnlineOrderController>(force: true);
    Get.delete<OnlineOrderService>(force: true);
    Get.delete<SaleController>(force: true);
    Get.delete<SaleListController>(force: true);
    Get.delete<SaleListService>(force: true);
    Get.delete<CustomerController>(force: true);
    Get.delete<BookingController>(force: true);
    TherapistBinding.dispose();
    Get.delete<SettingController>();
    Get.delete<SettingService>(force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, layout) => Obx(() {
      final wide = layout.maxWidth >= 800;
      final mobile = switch (Theme.of(context).platform) {
        TargetPlatform.android || TargetPlatform.iOS => true,
        _ => false,
      };
      final mode = controller.tableMode;
      final requiredTable = mode == 'required';
      final profileConfig = controller.config;
      final showOnlineOrders = controller.canShowOnlineOrders;
      final showBookings = controller.posFeatureEnabled('booking');
      final showTherapists = controller.canShowTherapists;
      final showCustomerDisplay = controller.posFeatureEnabled(
        'customer_display',
      );
      // Read badge state in the shell observer, before ListTile lays out its
      // leading widget. Keep the icon subtree and its footprint stable at boot.
      final notificationCount = _notifications.count;
      final onlineOrderCount = _notifications.onlineOrders.unaccepted;
      final arrivals = _notifications.arrivalCount;
      final showShiftManagement = !controller.mobileOrderMode &&
          (profileConfig['working_day_enabled'] == true ||
          profileConfig['cashier_shift_enabled'] == true);
      final selected = switch (controller.tab.value) {
        RegisterController.manageTab when !controller.canManageProducts =>
          controller.landingTab,
        RegisterController.settingsTab when !controller.canAccessSettings =>
          controller.landingTab,
        RegisterController.historyTab when controller.mobileOrderMode =>
          controller.landingTab,
        RegisterController.onlineOrdersTab when !showOnlineOrders =>
          controller.landingTab,
        RegisterController.bookingsTab when !showBookings =>
          controller.landingTab,
        RegisterController.therapistsTab when !showTherapists =>
          controller.landingTab,
        RegisterController.shiftTab when !showShiftManagement =>
          controller.landingTab,
        RegisterController.tablesTab when mode == 'disabled' =>
          RegisterController.sellTab,
        RegisterController.sellTab
            when controller.sales.needsTableSelection =>
          RegisterController.tablesTab,
        final tab => tab,
      };
      final tablePlan = selected == RegisterController.tablesTab;
      final tableSale = requiredTable && selected == RegisterController.sellTab;
      final optionalPlan = mode == 'optional' && tablePlan;
      final showCustomers = selected == RegisterController.customersTab;
      final navSelection = tablePlan && requiredTable
          ? RegisterController.sellTab
          : selected;
      final online = controller.online.value;
      final offlineLabel = controller.paired.value ? 'store_disconnected' : 'offline';
      final waiting = controller.pending
          .where((row) => row.$2.status != 'synced')
          .length;
      final actor = controller.operator.value;
      final profileName =
          jsonObject(controller.context['profile'])['name'] as String? ??
          'ePOS';
      final registerMode = controller.paired.value
          ? _RegisterMode.client
          : controller.storeOperations
          ? _RegisterMode.server
          : _RegisterMode.online;
      final selling = selected == RegisterController.sellTab;
      Widget profileSwitcher() => Get.isRegistered<LoginService>()
          ? ProfileSwitchButton(service: Get.find<LoginService>(), name: profileName)
          : Text(profileName, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium);
      Widget profileAndMode() => LayoutBuilder(
        builder: (context, constraints) => Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Flexible(child: profileSwitcher()),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * .62),
              child: _RegisterModeChip(registerMode),
            ),
          ],
        ),
      );
      void selectDestination(int id) {
        final target = id == RegisterController.sellTab
            ? controller.landingTab
            : id;
        if (target != selected) {
          _leaveSale(selling, () => controller.selectTab(target));
        }
      }

      final primaryDestinations = [
        (RegisterController.sellTab, Icons.point_of_sale_outlined, 'sell'),
        if (mode == 'optional')
          (
            RegisterController.tablesTab,
            Icons.grid_view_rounded,
            context.seatingKey('table_plan'),
          ),
        if (!controller.mobileOrderMode)
          (RegisterController.historyTab, Icons.receipt_long_outlined, 'history'),
        if (showOnlineOrders)
          (RegisterController.onlineOrdersTab, Icons.shopping_bag_outlined, 'online_orders'),
        if (showBookings)
          (RegisterController.bookingsTab, Icons.event_available_outlined, 'bk_bookings'),
        if (showTherapists)
          (RegisterController.therapistsTab, Icons.spa_outlined, 'therapists'),
        if (showShiftManagement)
          (RegisterController.shiftTab, Icons.schedule, 'shift'),
        if (controller.canManageProducts)
          (RegisterController.manageTab, Icons.inventory_2_outlined, 'manage'),
      ];
      final bottomDestinations = primaryDestinations
          .where(
            (row) =>
                row.$1 != RegisterController.onlineOrdersTab &&
                row.$1 != RegisterController.bookingsTab &&
                row.$1 != RegisterController.therapistsTab,
          )
          .toList();
      final bottomIndex = bottomDestinations.indexWhere((row) => row.$1 == navSelection);
      final table = selling ? controller.sales.selectedTable : null;
      final mobileTableSale = !wide && selling && (tableSale || table != null);
      final billCount = table == null
          ? 0
          : controller.sales.pendingTableBills([table])[table['id']]?.length ??
                0;
      final title = switch (selected) {
        RegisterController.miniAppsTab => 'mini_apps'.tr,
        RegisterController.onlineOrdersTab => 'online_orders'.tr,
        RegisterController.settingsTab => 'settings'.tr,
        RegisterController.profileTab => 'user_profile'.tr,
        RegisterController.customersTab => 'customers'.tr,
        RegisterController.tablesTab => context.seatingText('table_plan'),
        _ => primaryDestinations.firstWhere((row) => row.$1 == selected).$3.tr,
      };
      final colors = Theme.of(context).colorScheme;
      final showOperatingSetup =
          controller.needsOperatingSetup && (selling || tablePlan);

      Widget pane(
        Widget body, {
        Widget? search,
        Widget? trailing,
        Widget? toolbar,
        Widget? toolbarBottom,
        bool? compactSearchOpen,
        String? scopeLabel,
      }) => Column(
        children: [
          Padding(
            key: const ValueKey('register-toolbar'),
            padding: EdgeInsets.fromLTRB(
              wide ? 16 : 8,
              wide ? 12 : 10,
              wide ? 16 : 8,
              wide ? 12 : 10,
            ),
            child: selected == RegisterController.onlineOrdersTab
              ? OnlineOrderAppBar(
                  compact: !wide,
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (wide) profileAndMode(),
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: wide ? Theme.of(context).textTheme.titleLarge
                          : Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 18)),
                    ],
                  ),
                  leading: wide ? null : Builder(builder: (context) => IconButton(
                    tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
                    icon: _navigationIcon(Icons.menu, notificationCount), onPressed: () => Scaffold.of(context).openDrawer())),
                )
              : RegisterAppBar(
              search: search,
              onCloseProductSearch: !wide && search != null
                  ? Get.find<SaleController>().clearSearch
                  : null,
              toolbar: toolbar,
              compactSearchOpen: compactSearchOpen,
              center: tablePlan ? OrderDeskTabs(controller: Get.find<SaleController>()) : null,
              leading: mobileTableSale
                  ? IconButton(
                      tooltip: context.seatingText('back_to_table_plan'),
                      icon: const BackButtonIcon(),
                      onPressed: () => selectDestination(RegisterController.tablesTab),
                    )
                  : !wide
                  ? Builder(
                      builder: (context) => IconButton(
                        tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
                        icon: _navigationIcon(Icons.menu, notificationCount),
                        onPressed: () => Scaffold.of(context).openDrawer(),
                      ),
                    )
                  : tableSale || optionalPlan
                  ? IconButton(
                      tooltip:
                          (tableSale ? 'back_to_table_plan' : 'back_to_sell')
                              .tr,
                      icon: const BackButtonIcon(),
                      onPressed: () => selectDestination(
                        tableSale
                            ? RegisterController.tablesTab
                            : RegisterController.sellTab,
                      ),
                    )
                  : null,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (wide) profileAndMode(),
                  if (selling)
                    _SaleHeading(controller.sales)
                  else if (scopeLabel != null)
                    Wrap(
                      spacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(title, style: Theme.of(context).textTheme.headlineSmall),
                        Text(scopeLabel, style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        )),
                      ],
                    )
                  else
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                ],
              ),
              actions: [
                if ((tablePlan || selling) && WindowFullscreen.isAvailable(context))
                  const WindowFullscreenButton(),
                if (mobileTableSale && notificationCount > 0)
                  IconButton(
                    tooltip: 'online_notifications'.tr,
                    onPressed: () => showNotifications(context),
                    icon: _notificationIcon(notificationCount),
                  ),
                if (mobile && selling)
                  IconButton(
                    tooltip: 'qr_sell'.tr,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    onPressed: () => Navigator.of(context, rootNavigator: true)
                        .push<void>(MaterialPageRoute(
                          builder: (_) => const QrSellView(),
                        )),
                  ),
                if (!wide && (optionalPlan || showCustomers))
                  IconButton(
                    tooltip: 'back_to_sell'.tr,
                    icon: const BackButtonIcon(),
                    onPressed: () => selectDestination(RegisterController.sellTab),
                  ),
                if (wide && !online && selected != RegisterController.shiftTab)
                  ConnectionStatusWidget(
                    connected: false,
                    label: offlineLabel.tr,
                  ),
                if (table != null && billCount > 1)
                  IconButton(
                    tooltip: '${'table_pending_bills'.tr} · $billCount',
                    onPressed: () => Get.find<SaleController>().openTable(
                      context,
                      table,
                      fromSale: true,
                    ),
                    icon: Badge(
                      label: Text('$billCount'),
                      child: const Icon(Icons.receipt_long_outlined),
                    ),
                  ),
                if (selling && search != null && !requiredTable) const PendingOrdersButton(),
                ?trailing,
              ],
            ),
          ),
          if (toolbarBottom != null)
            Padding(
              padding: EdgeInsets.fromLTRB(wide ? 16 : 8, 0, wide ? 16 : 8, 8),
              child: toolbarBottom,
            ),
          Divider(
            height: 1,
            color: colors.outlineVariant.withValues(alpha: .65),
          ),
          Expanded(
            child: KeyedSubtree(
              key: ValueKey(controller.installation.value?.profileId),
              child: body,
            ),
          ),
        ],
      );

      final screen = switch (selected) {
        RegisterController.onlineOrdersTab => pane(const OnlineOrderScreen(showHeading: false)),
        RegisterController.therapistsTab => TherapistScreen(
          key: ValueKey(controller.installation.value?.profileId),
          layout: pane,
        ),
        RegisterController.bookingsTab => BookingScreen(
          key: ValueKey((actor?.id, controller.installation.value?.businessId, controller.installation.value?.profileId)),
          layout: pane,
        ),
        RegisterController.miniAppsTab => pane(MiniAppsScreen(controller)),
        RegisterController.manageTab => pane(ManageScreen(register: controller)),
        RegisterController.settingsTab => pane(SettingScreen(key: ValueKey(actor?.id))),
        RegisterController.historyTab => SaleListScreen(layout: pane),
        RegisterController.shiftTab => ShiftView(
          controller,
          key: ValueKey(controller.installation.value?.profileId),
          layout: pane,
        ),
        RegisterController.profileTab => pane(OperatorProfileView(controller)),
        RegisterController.customersTab => pane(const CustomerScreen()),
        _ => SaleScreen(layout: pane),
      };
      final guardBack =
          selling && (tableSale || mobileTableSale || controller.sales.hasNewOrderItems);
      final openingTable = Get.find<SaleController>().openingTable.value;
      final scaffold = Scaffold(
        onDrawerChanged: (open) => setState(() => _drawerOpen = open),
        drawer: wide || mobileTableSale
            ? null
            : Drawer(
                child: SafeArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Card.filled(
                        margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              profileSwitcher(),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  _RegisterModeChip(registerMode),
                                  ConnectionStatusWidget(
                                    connected: online,
                                    label: (online
                                        ? (controller.paired.value ? 'store_connected' : 'connected')
                                        : offlineLabel).tr,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                          children: [
                            ListTile(
                              key: const ValueKey('notification-drawer-entry'),
                              leading: _notificationIcon(notificationCount),
                              title: Text('online_notifications'.tr,
                                  maxLines: 2, overflow: TextOverflow.ellipsis),
                              onTap: () {
                                Navigator.pop(context);
                                showNotifications(this.context);
                              },
                            ),
                            for (final (id, icon, label) in [
                              ...primaryDestinations,
                              if (controller.canAccessSettings)
                                (RegisterController.settingsTab, Icons.settings_outlined, 'settings'),
                            ])
                              ListTile(
                                selected: navSelection == id,
                                selectedTileColor: colors.secondaryContainer,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                leading: _navIcon(id, icon, waiting, onlineOrderCount, arrivals),
                                title: Text(label.tr,
                                    maxLines: 2, overflow: TextOverflow.ellipsis),
                                onTap: () {
                                  Navigator.pop(context);
                                  selectDestination(id);
                                },
                              ),
                            if (actor != null)
                              Card.outlined(
                                margin: const EdgeInsets.only(top: 8),
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  leading: ClipOval(
                                    child: SizedBox.square(
                                      dimension: 44,
                                      child: NetworkCachedImageWidget(
                                        imageUrl: (controller.context['operator'] as Map?)?['photo'] as String?,
                                        label: actor.displayName,
                                      ),
                                    ),
                                  ),
                                  title: Text(actor.displayName),
                                  subtitle: Text(operatorRoleLabel(actor.role)),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () {
                                    Navigator.pop(context);
                                    selectDestination(RegisterController.profileTab);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Divider(height: 1),
                            Row(children: [
                              const LanguageButton(withIcon: true),
                              const Spacer(),
                              if (showCustomerDisplay)
                                IconButton(
                                  tooltip: 'cd_title'.tr,
                                  icon: const Icon(Icons.connected_tv_outlined),
                                  onPressed: () {
                                    Navigator.pop(context);
                                    Get.find<CustomerDisplayController>().launch(this.context);
                                  },
                                ),
                              IconButton(
                                tooltip: 'lock_out'.tr,
                                icon: const Icon(Icons.lock_outline),
                                onPressed: () {
                                  Navigator.pop(context);
                                  _leaveSale(selling, controller.lock);
                                },
                              ),
                            ]),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        bottomNavigationBar: wide || bottomIndex < 0 || bottomDestinations.length < 2
            ? null
            : NavigationBar(
                selectedIndex: bottomIndex,
                onDestinationSelected: (index) =>
                    selectDestination(bottomDestinations[index].$1),
                destinations: [
                  for (final (id, icon, label) in bottomDestinations)
                    NavigationDestination(
                      icon: _navIcon(id, icon, waiting, onlineOrderCount, arrivals),
                      label: label.tr,
                    ),
                ],
              ),
        body: SafeArea(
          child: OnlineOrderNotification(
            enabled: showOnlineOrders,
            service: Get.find<OnlineOrderService>(),
            onOpen: (order) => Get.find<OnlineOrderController>().showDetail(context, order),
            child: Row(
              children: [
                if (wide)
                  Container(
                    key: const ValueKey('register-navigation-rail'),
                    width: 84,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: BorderDirectional(
                        end: BorderSide(color: colors.outlineVariant),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 16,
                    ),
                    child: RegisterNavigationRail(
                      header: [
                        const Padding(
                          padding: EdgeInsets.only(top: 4, bottom: 8),
                          child: Tooltip(
                            message: 'ePOS',
                            child: Center(child: BrandMark()),
                          ),
                        ),
                        Padding(padding: const EdgeInsets.only(bottom: 12), child: IconButton(
                          tooltip: 'online_notifications'.tr,
                          onPressed: () => showNotifications(context),
                          icon: _notificationIcon(notificationCount),
                        )),
                      ],
                      destinations: [
                        for (final (id, icon, label) in primaryDestinations.where(
                          (row) => row.$1 != RegisterController.manageTab,
                        ))
                          RegisterRailItem(
                            icon: _navIcon(id, icon, waiting, onlineOrderCount, arrivals),
                            label: label.tr,
                            selected: navSelection == id,
                            onTap: () => selectDestination(id),
                          ),
                        RegisterRailItem(
                          icon: const Icon(Icons.people_outline),
                          label: 'customers'.tr,
                          selected: showCustomers,
                          onTap: () => selectDestination(
                            RegisterController.customersTab,
                          ),
                        ),
                        if (controller.canManageProducts)
                          RegisterRailItem(
                            icon: const Icon(Icons.inventory_2_outlined),
                            label: 'manage'.tr,
                            selected: selected == RegisterController.manageTab,
                            onTap: () => selectDestination(RegisterController.manageTab),
                          ),
                      ],
                      footer: [
                        if (showCustomerDisplay)
                          RegisterRailItem(
                            icon: const Icon(Icons.connected_tv_outlined),
                            label: 'cd_title'.tr,
                            selected: false,
                            onTap: () => Get.find<CustomerDisplayController>().launch(context),
                          ),
                        if (controller.canAccessSettings)
                          RegisterRailItem(icon: const Icon(Icons.settings_outlined),
                          label: 'settings'.tr,
                          selected: selected == RegisterController.settingsTab,
                          onTap: () => selectDestination(RegisterController.settingsTab)),
                        MenuAnchor(
                          menuChildren: [
                            MenuItemButton(
                              leadingIcon: const Icon(
                                Icons.switch_account_outlined,
                              ),
                              onPressed: _switchUser,
                              child: Text('switch_user'.tr),
                            ),
                            MenuItemButton(
                              leadingIcon: const Icon(Icons.lock_outline),
                              onPressed: () =>
                                  _leaveSale(selling, controller.lock),
                              child: Text('lock_out'.tr),
                            ),
                          ],
                          builder: (context, menu, child) => RegisterRailItem(
                            icon: const Icon(Icons.lock_outline),
                            label: 'lock'.tr,
                            selected: false,
                            onTap: () => menu.isOpen ? menu.close() : menu.open(),
                          ),
                        ),
                      ],
                      overflowSelected: selected == RegisterController.settingsTab,
                      overflowMenu: [
                        if (showCustomerDisplay)
                          MenuItemButton(
                            leadingIcon: const Icon(Icons.connected_tv_outlined),
                            onPressed: () => Get.find<CustomerDisplayController>().launch(context),
                            child: Text('cd_title'.tr),
                          ),
                        if (controller.canAccessSettings)
                          MenuItemButton(
                            leadingIcon: const Icon(Icons.settings_outlined),
                            onPressed: () => selectDestination(RegisterController.settingsTab),
                            child: Text('settings'.tr),
                          ),
                        MenuItemButton(
                          leadingIcon: const Icon(Icons.switch_account_outlined),
                          onPressed: _switchUser,
                          child: Text('switch_user'.tr),
                        ),
                        MenuItemButton(
                          leadingIcon: const Icon(Icons.lock_outline),
                          onPressed: () => _leaveSale(selling, controller.lock),
                          child: Text('lock_out'.tr),
                        ),
                      ],
                      profile: RegisterRailItem(
                        icon: const Icon(Icons.person_outline),
                        label: 'user_profile'.tr,
                        selected: selected == RegisterController.profileTab,
                        onTap: () =>
                            selectDestination(RegisterController.profileTab),
                      ),
                    ),
                  ),
                Expanded(
                  child: _withOperatingSetupOverlay(
                    visible: showOperatingSetup,
                    child: screen,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      return PopScope(
        canPop: (!guardBack && !openingTable) || _drawerOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || openingTable || !guardBack) return;
          if (tableSale || mobileTableSale) {
            selectDestination(RegisterController.tablesTab);
          } else {
            _leaveSale(
              selling,
              () => WidgetsBinding.instance.addPostFrameCallback((_) async {
                if (mounted && !await Navigator.of(context).maybePop()) {
                  await SystemNavigator.pop();
                }
              }),
            );
          }
        },
        child: scaffold,
      );
    }),
  );

  Widget _notificationIcon(int count) =>
      _navigationIcon(Icons.notifications_outlined, count);

  Widget _navIcon(int id, IconData icon, int waiting, int onlineOrders, int arrivals) =>
      _navigationIcon(icon, switch (id) {
        RegisterController.onlineOrdersTab => onlineOrders,
        RegisterController.bookingsTab => arrivals,
        RegisterController.historyTab => waiting,
        _ => 0,
      });

  Widget _navigationIcon(IconData icon, int count) => SizedBox.square(
    dimension: 32,
    child: Center(
      // The badge overlays an icon; scaling it can overlap the adjacent label.
      // Navigation labels retain the user's full accessibility text scale.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: [
            Icon(icon, size: 24),
            if (count > 0)
              PositionedDirectional(
                top: -3,
                end: -4,
                child: Badge.count(count: count),
              ),
          ],
        ),
      ),
    ),
  );
}

enum _RegisterMode { online, server, client }

class _RegisterModeChip extends StatelessWidget {
  const _RegisterModeChip(this.mode);

  final _RegisterMode mode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final (label, icon, fill, ink) = switch (mode) {
      _RegisterMode.online => (
        'register_mode_online'.tr,
        Icons.cloud_outlined,
        dark ? const Color(0xff173a5b) : const Color(0xffddeefe),
        dark ? const Color(0xffc2e0ff) : const Color(0xff174f86),
      ),
      _RegisterMode.server => (
        'register_mode_server'.tr,
        Icons.dns_outlined,
        dark ? const Color(0xff513815) : const Color(0xfffff0cf),
        dark ? const Color(0xffffd88a) : const Color(0xff794600),
      ),
      _RegisterMode.client => (
        'register_mode_client'.tr,
        Icons.lan_outlined,
        dark ? const Color(0xff3c2a50) : const Color(0xffefe5ff),
        dark ? const Color(0xffe5cdfc) : const Color(0xff62378e),
      ),
    };
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Icon(icon, size: 13, color: ink),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaleHeading extends StatelessWidget {
  const _SaleHeading(this.sales);

  final SaleService sales;

  @override
  Widget build(BuildContext context) => Obx(() {
    final table = sales.selectedTable;
    final status = sales.activeSaleStatus;
    final (label, colorKey) = switch (status) {
      'occupied' => ('sales_submitted', 'occupied'),
      'bill_requested' => ('table_bill_requested', 'bill_requested'),
      'hold' => ('table_hold', 'hold'),
      _ => ('cart_new_line', 'vacant'),
    };
    final configured = sales.config['table_status_colors'];
    final background = tableStatusColor(
      colorKey,
      configured is Map ? jsonObject(configured) : {},
    );
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          table == null ? 'sell'.tr : '${'sell'.tr} · ${tableLabel(table)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineSmall,
        ),
        DecoratedBox(
          decoration: ShapeDecoration(
            color: background,
            shape: const StadiumBorder(),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Text(
              label.tr,
              style: theme.textTheme.labelMedium?.copyWith(
                color: background.computeLuminance() > 0.179
                    ? Colors.black
                    : Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  });
}
