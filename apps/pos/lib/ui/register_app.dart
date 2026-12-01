import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';

import '../features/mini_apps/mini_apps_screen.dart';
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
import '../auths/widgets/switch_user_dialog_widget.dart';
import '../auths/widgets/profile_switch_button.dart';
import '../core/api_endpoint.dart';
import '../core/pos_api.dart';
import '../features/customers/customer_binding.dart';
import '../features/customers/customer_controller.dart';
import '../features/customers/customer_screen.dart';
import '../features/settings/setting_binding.dart';
import '../features/settings/setting_controller.dart';
import '../features/settings/setting_services.dart';
import '../features/settings/setting_screen.dart';
import '../features/register/register_controller.dart';
import '../features/sales/sale_binding.dart';
import '../features/sales/sale_controller.dart';
import '../features/sales/sale_screen.dart';
import '../features/sales/sale/qr_sell_view.dart';
import '../features/sales/sale/cart_action.dart';
import '../features/sales/table/pending_orders_button.dart';
import '../features/sale_list/sale_list_screen.dart';
import '../features/sale_list/sale_list_binding.dart';
import '../features/sale_list/sale_list_controller.dart';
import '../features/sale_list/sale_list_services.dart';
import '../features/sales/sale/sale_service.dart';
import '../features/sales/table/widgets/table_status_label.dart';
import '../features/sales/sale/widgets/confirm_exit_sale_dialog_widget.dart';
import '../features/shifts/widgets/open_shift_dialog_widget.dart';
import '../global.dart';
import '../helpers/helper.dart';
import '../shared/app_theme.dart';
import '../shared/brand_mark.dart';
import '../shared/connection_status_widget.dart';
import '../shared/network_cached_image_widget.dart';
import '../shared/register_toast.dart';
import '../shared/register_app_bar.dart';
import 'operator_profile_view.dart';
import 'pos_splash_screen.dart';
import 'shared_widgets.dart';
import 'shift_view.dart';
import 'translations.dart';

class PosApp extends StatefulWidget {
  const PosApp({super.key, this.initialLocale = const Locale('km')});

  final Locale initialLocale;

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
      SaleListBinding(controller).dependencies();
      SettingBinding(controller).dependencies();
    }),
    title: 'ePOS',
    debugShowCheckedModeBanner: false,
    locale: widget.initialLocale,
    fallbackLocale: const Locale('en'),
    supportedLocales: const [Locale('km'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    translations: PosTranslations(),
    theme: AppTheme.light,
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

  Future<void> _switchUser() async {
    if (!mounted || controller.busy.value) return;
    controller.message.value = null;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SwitchUserDialogWidget(service: Get.find<LoginService>()),
    );
  }

  Future<void> _openOperatingSetup() async {
    if (controller.needsCashierShift) {
      await OpenShiftDialogWidget.open(context, controller);
      return;
    }
    if (!controller.needsWorkingDay) return;
    if (!controller.allowsStartingWorkingDay) {
      controller.message.value = 'shift_wait_for_day_operator';
      return;
    }
    final operatorId = controller.operator.value?.id;
    final profileId = controller.installation.value?.profileId;
    if (await app.onConfirm('shift_confirm_open_day'.tr) &&
        mounted &&
        operatorId == controller.operator.value?.id &&
        profileId == controller.installation.value?.profileId &&
        controller.canOpenOperatingSession &&
        controller.needsWorkingDay) {
      if (!controller.allowsStartingWorkingDay) {
        controller.message.value = 'shift_wait_for_day_operator';
        return;
      }
      await controller.operation(ApiEndpoint.workingDays, {});
    }
  }

  Future<void> _leaveSale(bool selling, VoidCallback navigate) async {
    if (_choosingExit) return;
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
          !service.cartEditable)
        return;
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
    SaleListBinding(controller).dependencies();
    CustomerBinding(controller).dependencies();
    SettingBinding(controller).dependencies();
    OnlineOrderBinding(controller).dependencies();
    if (!Get.isRegistered<NotificationController>()) {
      Get.put(NotificationController(controller, Get.find<OnlineOrderService>()));
    }
    if (controller.offerPinSetup) {
      controller.offerPinSetup = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showPinOffer(context, controller);
      });
    }
  }

  @override
  void dispose() {
    Get.delete<NotificationController>(force: true);
    Get.delete<OnlineOrderController>(force: true);
    Get.delete<OnlineOrderService>(force: true);
    Get.delete<SaleController>(force: true);
    Get.delete<SaleListController>();
    Get.delete<SaleListService>(force: true);
    Get.delete<CustomerController>(force: true);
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
      final showOnlineOrders = profileConfig['accept_online_order'] == true;
      final showShiftManagement = profileConfig['working_day_enabled'] == true ||
          profileConfig['cashier_shift_enabled'] == true;
      final selected = switch (controller.tab.value) {
        RegisterController.onlineOrdersTab when !showOnlineOrders =>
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
      final selling = selected == RegisterController.sellTab;
      Widget profileSwitcher() => Get.isRegistered<LoginService>()
          ? ProfileSwitchButton(service: Get.find<LoginService>(), name: profileName)
          : Text(profileName, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium);
      void selectDestination(int id) {
        final target = id == RegisterController.sellTab
            ? controller.landingTab
            : id;
        if (target != selected)
          _leaveSale(selling, () => controller.selectTab(target));
      }

      final primaryDestinations = [
        (RegisterController.sellTab, Icons.point_of_sale_outlined, 'sell'),
        if (mode == 'optional')
          (RegisterController.tablesTab, Icons.grid_view_rounded, 'table_plan'),
        (RegisterController.historyTab, Icons.receipt_long_outlined, 'history'),
        if (showOnlineOrders)
          (RegisterController.onlineOrdersTab, Icons.shopping_bag_outlined, 'online_orders'),
        if (showShiftManagement)
          (RegisterController.shiftTab, Icons.schedule, 'shift'),
      ];
      const apps = (RegisterController.miniAppsTab, Icons.apps_outlined, 'mini_apps');
      final destinations = [
        ...primaryDestinations.where((row) => row.$1 != RegisterController.onlineOrdersTab), apps,
      ];
      final table = selling ? controller.sales.selectedTable : null;
      final mobileTableSale = !wide && selling && (tableSale || table != null);
      final billCount = table == null
          ? 0
          : controller.sales.pendingTableBills([table])[table['id']]?.length ??
                0;
      final title = switch (selected) {
        RegisterController.onlineOrdersTab => 'online_orders'.tr,
        RegisterController.settingsTab => 'settings'.tr,
        RegisterController.profileTab => 'user_profile'.tr,
        RegisterController.customersTab => 'customers'.tr,
        RegisterController.tablesTab => 'table_plan'.tr,
        _ => destinations.firstWhere((row) => row.$1 == selected).$3.tr,
      };
      final colors = Theme.of(context).colorScheme;
      final notice = controller.commandPending.value
          ? 'STORE_COMMAND_PENDING'
          : controller.message.value;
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
                  title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: wide ? Theme.of(context).textTheme.titleLarge
                      : Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 18)),
                  leading: wide ? null : Builder(builder: (context) => IconButton(
                    tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
                    icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(context).openDrawer())),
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
                      tooltip: 'back_to_table_plan'.tr,
                      icon: const BackButtonIcon(),
                      onPressed: () => selectDestination(RegisterController.tablesTab),
                    )
                  : !wide
                  ? Builder(
                      builder: (context) => IconButton(
                        tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
                        icon: const Icon(Icons.menu),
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
                  if (wide) profileSwitcher(),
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
                if (wide && !online)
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
            child: Stack(
              fit: StackFit.expand,
              children: [
                KeyedSubtree(key: ValueKey(controller.installation.value?.profileId), child: body),
                if (showOperatingSetup)
                  Positioned(
                    top: 8,
                    left: 12,
                    right: 12,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            shape: const StadiumBorder(),
                            elevation: 4,
                            backgroundColor: AppColors.warning,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                          ),
                          onPressed: controller.canOpenOperatingSession
                              ? _openOperatingSetup
                              : null,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              const Icon(Icons.schedule, size: 18),
                              Flexible(
                                child: Text(
                                  (controller.needsCashierShift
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
                    ),
                  ),
              ],
            ),
          ),
        ],
      );

      final screen = switch (selected) {
        RegisterController.onlineOrdersTab => pane(const OnlineOrderScreen(showHeading: false)),
        RegisterController.miniAppsTab => pane(MiniAppsScreen(controller)),
        RegisterController.settingsTab => pane(SettingScreen(key: ValueKey(actor?.id))),
        RegisterController.historyTab => SaleListScreen(layout: pane),
        RegisterController.shiftTab => pane(ShiftView(controller, showConnection: wide)),
        RegisterController.profileTab => pane(OperatorProfileView(controller)),
        RegisterController.customersTab => pane(const CustomerScreen()),
        _ => SaleScreen(layout: pane),
      };
      final guardBack =
          selling && (tableSale || mobileTableSale || controller.sales.hasNewOrderItems);
      final scaffold = Scaffold(
        onDrawerChanged: (open) => setState(() => _drawerOpen = open),
        drawer: wide || mobileTableSale
            ? null
            : Drawer(
                child: SafeArea(
                  child: CustomScrollView(slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
                      sliver: SliverList.list(children: [
                        Card.filled(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 8,
                              children: [
                                Row(children: [
                                  const Icon(Icons.point_of_sale_outlined, size: 18),
                                  const SizedBox(width: 8),
                                  const Expanded(child: Text('POS Profile')),
                                ]),
                                profileSwitcher(),
                                ConnectionStatusWidget(
                                  connected: online,
                                  label: (online
                                      ? (controller.paired.value ? 'store_connected' : 'connected')
                                      : offlineLabel).tr,
                                ),
                              ],
                            ),
                          ),
                        ),
                        ListTile(
                          key: const ValueKey('notification-drawer-entry'),
                          leading: _notificationIcon(),
                          title: Text('online_notifications'.tr),
                          onTap: () {
                            Navigator.pop(context);
                            showNotifications(this.context);
                          },
                        ),
                        for (final (id, icon, label) in [
                          ...primaryDestinations,
                          (RegisterController.settingsTab, Icons.settings_outlined, 'settings'),
                        ])
                          ListTile(
                            selected: navSelection == id,
                            selectedTileColor: colors.secondaryContainer,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            leading: _navIcon(id, icon, waiting),
                            title: Text(label.tr),
                            onTap: () {
                              Navigator.pop(context);
                              selectDestination(id);
                            },
                          ),
                      ]),
                    ),
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Divider(),
                            Row(children: [
                              const LanguageButton(withIcon: true),
                              const Spacer(),
                              IconButton(
                                tooltip: 'lock_out'.tr,
                                icon: const Icon(Icons.lock_outline),
                                onPressed: () {
                                  Navigator.pop(context);
                                  _leaveSale(selling, controller.lock);
                                },
                              ),
                            ]),
                            if (actor != null)
                              Card.outlined(
                                margin: EdgeInsets.zero,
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
                          ]),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
        bottomNavigationBar:
            wide || selected == RegisterController.onlineOrdersTab || selected == RegisterController.profileTab || showCustomers || selected == RegisterController.settingsTab
            ? null
            : NavigationBar(
                selectedIndex: destinations.indexWhere(
                  (row) => row.$1 == navSelection,
                ),
                onDestinationSelected: (index) =>
                    selectDestination(destinations[index].$1),
                destinations: [
                  for (final (id, icon, label) in destinations)
                    NavigationDestination(
                      icon: _navIcon(id, icon, waiting),
                      label: label.tr,
                    ),
                ],
              ),
        body: SafeArea(
          child: OnlineOrderNotification(
            enabled: showOnlineOrders,
            service: Get.find<OnlineOrderService>(),
            onOpen: (order) => Get.find<OnlineOrderController>().showDetail(context, order),
            child: RegisterToastHost(
            message: notice,
            onDismissed: (message) {
              if (CartProductEdit.isWarning(message) &&
                  controller.message.value == message) {
                controller.message.value = null;
              }
            },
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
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
                          icon: _notificationIcon(),
                        )),
                        Expanded(
                          child: ListView(
                            children: [
                              for (final (id, icon, label) in primaryDestinations)
                                _RailItem(
                                  icon: _navIcon(id, icon, waiting),
                                  label: label.tr,
                                  selected: navSelection == id,
                                  onTap: () => selectDestination(id),
                                ),
                              _RailItem(
                                icon: const Icon(Icons.people_outline),
                                label: 'customers'.tr,
                                selected: showCustomers,
                                onTap: () => selectDestination(
                                  RegisterController.customersTab,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _RailItem(icon: const Icon(Icons.settings_outlined),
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
                          builder: (context, menu, child) => _RailItem(
                            icon: const Icon(Icons.lock_outline),
                            label: 'lock'.tr,
                            selected: false,
                            onTap: () => menu.isOpen ? menu.close() : menu.open(),
                          ),
                        ),
                        _RailItem(
                          icon: const Icon(Icons.person_outline),
                          label: 'user_profile'.tr,
                          selected: selected == RegisterController.profileTab,
                          onTap: () =>
                              selectDestination(RegisterController.profileTab),
                        ),
                        _RailItem(
                          icon: Icon(apps.$2),
                          label: apps.$3.tr,
                          selected: selected == apps.$1,
                          onTap: () => selectDestination(apps.$1),
                        ),
                      ],
                    ),
                  ),
                Expanded(child: screen),
              ],
            ),
            ),
          ),
        ),
      );
      return PopScope(
        canPop: !guardBack || _drawerOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || !guardBack) return;
          if (tableSale || mobileTableSale) {
            selectDestination(RegisterController.tablesTab);
          } else {
            _leaveSale(
              selling,
              () => WidgetsBinding.instance.addPostFrameCallback((_) async {
                if (mounted && !await Navigator.of(context).maybePop())
                  await SystemNavigator.pop();
              }),
            );
          }
        },
        child: scaffold,
      );
    }),
  );

  Widget _notificationIcon() => Obx(() {
    final count = Get.find<NotificationController>().count;
    const icon = Icon(Icons.notifications_outlined);
    return count > 0 ? Badge.count(count: count, child: icon) : icon;
  });

  Widget _navIcon(int id, IconData icon, int waiting) =>
      id == RegisterController.onlineOrdersTab
      ? Obx(() {
          final count = Get.find<OnlineOrderService>().unaccepted;
          return count > 0 ? Badge.count(count: count, child: Icon(icon)) : Icon(icon);
        })
      : id == RegisterController.historyTab && waiting > 0
      ? Badge.count(count: waiting, child: Icon(icon))
      : Icon(icon);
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

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        selected: selected,
        child: Tooltip(
          message: label,
          child: Material(
            color: selected ? colors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(18),
              hoverColor: colors.primary.withValues(alpha: .06),
              child: Container(
                constraints: const BoxConstraints(minHeight: 56),
                alignment: Alignment.center,
                child: IconTheme.merge(
                  data: IconThemeData(
                    color: selected
                        ? colors.onPrimary
                        : colors.onSurfaceVariant,
                  ),
                  child: icon,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
