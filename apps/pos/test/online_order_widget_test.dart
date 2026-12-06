import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/device_mode.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/bookings/booking_controller.dart';
import 'package:emenu_pos/features/bookings/booking_service.dart';
import 'package:emenu_pos/features/bookings/widgets/booking_detail_widget.dart';
import 'package:emenu_pos/features/customer_display/customer_display_platform.dart';
import 'package:emenu_pos/features/notifications/notification_controller.dart';
import 'package:emenu_pos/features/notifications/notification_screen.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/online_orders/online_order_controller.dart';
import 'package:emenu_pos/features/online_orders/online_order_model.dart';
import 'package:emenu_pos/features/online_orders/online_order_service.dart';
import 'package:emenu_pos/features/online_orders/online_order_screen.dart';
import 'package:emenu_pos/features/online_orders/widgets/online_order_app_bar.dart';
import 'package:emenu_pos/features/online_orders/widgets/online_order_detail_dialog_widget.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/sell_view.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_bills_dialog.dart';
import 'package:emenu_pos/global.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'online_order_test.dart' as online;
import 'register_authority_test.dart' as fixture;

class PreviewService extends OnlineOrderService {
  PreviewService(super.register);
  @override
  // Test fixture: do not start a real connection or background timers.
  // ignore: must_call_super
  void onInit() {}
  int cancelled = 0;
  OnlineOrder? detailOrder;
  String? requestedDetailId;
  Future<void> Function()? beforeDetail;
  @override
  Future<OnlineOrder> detail(String id) async {
    requestedDetailId = id;
    if (beforeDetail case final check?) await check();
    return detailOrder ?? online.order();
  }

  @override
  Future<void> refresh() async {}
  @override
  Future<void> cancel(OnlineOrder order) async {
    cancelled++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  late RegisterDatabase db;
  late RegisterController register;
  late PreviewService service;
  late DateTime now;
  final boundaryKey = GlobalKey();
  const previews = bool.fromEnvironment('ONLINE_ORDER_PREVIEWS');
  setUpAll(() async {
    if (!previews) return;
    await (FontLoader(
      'Noto Sans Khmer',
    )..addFont(rootBundle.load('assets/fonts/NotoSansKhmer.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() async {
    Get.testMode = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(NativeCustomerDisplay.channel, (_) async => null);
    db = RegisterDatabase(NativeDatabase.memory());
    await fixture.prepare(db);
    final data = fixture.snapshot('morning');
    data['context']['profile']['config'] = {
      ...fixture.config,
      'table_mode': 'optional',
      'accept_online_order': true,
    };
    data['context']['capabilities']['additional_table_bills'] = true;
    data['catalog']['products'] = [online.product];
    now = DateTime.utc(2026, 11, 11, 16, 59, 50);
    register = RegisterController(db, now: () => now)
      ..installation.value = await db.installation()
      ..operator.value = await db.operatorById('owner')
      ..snapshot.value = data
      ..tab.value = RegisterController.onlineOrdersTab;
    service = PreviewService(register)
      ..live.value = true
      ..date.value = '2026-11-11';
    service.orders.assignAll([
      online.order(),
      OnlineOrder({
        ...online.order().data,
        'id': 'order_2',
        'order_number': '261111-002',
        'table_code': 'B2',
        'total_quantity': 4,
        'submitted_at': '2026-11-11T11:45:00Z',
      }),
    ]);
    Get.put<OnlineOrderService>(service);
    Get.put(OnlineOrderController(service));
  });
  tearDown(() async {
    Get.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(NativeCustomerDisplay.channel, null);
    await db.close();
  });
  Future<void> mount(
    WidgetTester tester,
    Size size, {
    bool shell = false,
    bool feedback = false,
    Locale locale = const Locale('en'),
    bool settle = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        locale: locale,
        translations: PosTranslations(),
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, child) => RepaintBoundary(
          key: boundaryKey,
          child: feedback
              ? RegisterFeedbackLayer(controller: register, child: child!)
              : child!,
        ),
        home: shell
            ? RegisterShell(register)
            : Scaffold(
                body: SafeArea(
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: OnlineOrderAppBar(
                          title: Builder(
                            builder: (_) => Text('online_orders'.tr),
                          ),
                          compact: size.width < 800,
                        ),
                      ),
                      const Expanded(child: OnlineOrderScreen()),
                    ],
                  ),
                ),
              ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!previews) return;
    await tester.runAsync(() async {
      final image =
          await (boundaryKey.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/online-order-previews/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  for (final onlineEnabled in [false, true]) {
    testWidgets('Khmer mobile drawer fits on first frame with online=$onlineEnabled', (tester) async {
      register.tab.value = RegisterController.sellTab;
      register.snapshot.value!['context']['profile']['config']['accept_online_order'] = onlineEnabled;
      await mount(tester, const Size(360, 800), shell: true,
          locale: const Locale('km'), settle: false);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      final row = find.byKey(const ValueKey('notification-drawer-entry'));
      void expectDrawerFits() {
        final tile = tester.widget<ListTile>(row);
        final leading = find.descendant(of: row, matching: find.byWidget(tile.leading!));
        final title = find.descendant(of: row, matching: find.byWidget(tile.title!));
        expect(tester.getSize(leading).width, lessThanOrEqualTo(48));
        expect(tester.getSize(title).width, greaterThan(120));
        expect(tester.getSize(row).height, lessThan(112));
        expect(find.byType(ErrorWidget), findsNothing);
        for (final badgeText in find.descendant(of: leading,
            matching: find.byType(Text)).evaluate()) {
          expect(tester.getRect(find.byWidget(badgeText.widget)).right,
              lessThanOrEqualTo(tester.getRect(title).left));
        }
      }
      expectDrawerFits();
      await capture(tester, 'drawer-first-frame-$onlineEnabled');
      Get.find<NotificationController>().jobs.assignAll([
        for (var i = 0; i < 1000; i++) {'bill_id': 'bill_$i'},
      ]);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expectDrawerFits();
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expectDrawerFits();
      await capture(tester, 'drawer-large-text-$onlineEnabled');
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(NotificationScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('desktop rail badge, cards, table filter, and table view', (
    tester,
  ) async {
    await mount(tester, const Size(1280, 850), shell: true);
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.text('#261111-001'), findsOneWidget);
    await capture(tester, 'desktop-cards');
    await tester.enterText(
      find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Search table #',
      ),
      'B2',
    );
    await tester.pumpAndSettle();
    expect(find.text('#261111-001'), findsNothing);
    expect(find.text('#261111-002'), findsOneWidget);
    await tester.tap(find.byTooltip('Table view'));
    await tester.pumpAndSettle();
    expect(find.byType(DataTable), findsOneWidget);
    await capture(tester, 'desktop-table');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'mobile opens online orders from drawer without a bottom destination',
    (tester) async {
      register.tab.value = RegisterController.sellTab;
      await mount(tester, const Size(390, 844), shell: true);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Online orders'),
        ),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      final entry = find.widgetWithText(ListTile, 'Online orders');
      expect(entry, findsOneWidget);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(register.tab.value, RegisterController.onlineOrdersTab);
      expect(find.byType(NavigationBar), findsNothing);
      final toolbar = find.byType(OnlineOrderAppBar);
      for (final tooltip in ['Search table #', 'Refresh', 'Table view']) {
        expect(
          find.descendant(of: toolbar, matching: find.byTooltip(tooltip)),
          findsOneWidget,
        );
      }
      await capture(tester, 'mobile-shell');
      await tester.tap(find.byTooltip('Search table #'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'B2');
      await tester.pumpAndSettle();
      expect(find.text('#261111-001'), findsNothing);
      expect(find.text('#261111-002'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'Khmer notification uses app font, counts down ten seconds and opens the exact order',
    (tester) async {
      await mount(
        tester,
        const Size(1280, 850),
        shell: true,
        locale: const Locale('km'),
      );
      service.notification.value = online.order();
      await tester.pump();
      final progress = find.byKey(
        const ValueKey('online-notification-countdown'),
      );
      expect(tester.widget<LinearProgressIndicator>(progress).value, 1);
      final title = find.text('online_new_order'.tr);
      expect(
        DefaultTextStyle.of(tester.element(title)).style.fontFamily,
        'Noto Sans Khmer',
      );
      await tester.pump(const Duration(seconds: 5));
      expect(service.notification.value, isNotNull);
      expect(
        tester.widget<LinearProgressIndicator>(progress).value,
        closeTo(.5, .02),
      );
      await capture(tester, 'notification-khmer-countdown');
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 50));
      expect(service.notification.value, isNull);
      expect(progress, findsNothing);
      final next = OnlineOrder({
        ...online.order().data,
        'id': 'order_2',
        'order_number': '261111-002',
      }, online.order().products);
      service.detailOrder = next;
      service.notification.value = next;
      await tester.pump();
      await tester.tap(find.text('online_new_order'.tr));
      await tester.pumpAndSettle();
      expect(service.requestedDetailId, 'order_2');
      expect(find.byType(OnlineOrderDetailDialogWidget), findsOneWidget);
      expect(service.notification.value, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('register orders and notifications survive the sign-in overlay', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 850);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Get.delete<OnlineOrderController>();
    final signedIn = false.obs;
    await tester.pumpWidget(GetMaterialApp(
      locale: const Locale('en'),
      translations: PosTranslations(),
      home: Obx(() => signedIn.value
          ? RegisterShell(register)
          : const Scaffold(body: SizedBox.shrink())),
    ));
    final waiting = app.showLoading();
    await tester.pump();
    final loading = await waiting;
    register.stage.value = RegisterStage.ready;
    signedIn.value = true;
    await tester.pump();
    final orders = Get.find<OnlineOrderController>();
    final notifications = Get.find<NotificationController>();

    loading.close();
    await tester.pumpAndSettle();
    expect(Get.isRegistered<OnlineOrderController>(), isTrue);
    expect(Get.isRegistered<NotificationController>(), isTrue);
    expect(Get.find<OnlineOrderController>(), same(orders));
    expect(Get.find<NotificationController>(), same(notifications));
    expect(find.byType(OnlineOrderScreen), findsOneWidget);

    await tester.tap(find.byTooltip('online_notifications'.tr));
    await tester.pumpAndSettle();
    final panel = find.byType(NotificationScreen);
    expect(panel, findsOneWidget);
    Navigator.of(tester.element(panel)).pop();
    await tester.pumpAndSettle();
    expect(find.byType(OnlineOrderScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    signedIn.value = false;
    await tester.pumpAndSettle();
    expect(orders.isClosed, isTrue);
    expect(notifications.isClosed, isTrue);
    expect(Get.isRegistered<OnlineOrderService>(), isFalse);
    expect(Get.isRegistered<OnlineOrderController>(), isFalse);
    expect(Get.isRegistered<NotificationController>(), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }, variant: TargetPlatformVariant({TargetPlatform.windows}));

  test('unsynced sales update notifications without opening or refreshing the panel', () async {
    final bookings = Get.put(BookingController(BookingService((_, _) async => {})));
    final notifications = Get.put(NotificationController(register, service, bookings));
    addTearDown(() => Get.delete<NotificationController>(force: true));
    Future<void> waitForCount(int expected) async {
      await Stream.periodic(const Duration(milliseconds: 10), (_) => notifications.unsyncedCount)
          .firstWhere((count) => count == expected)
          .timeout(const Duration(seconds: 3));
    }
    await db.queueSale(id: 'notify_sale', profileId: fixture.profileId,
        operatorId: 'owner', total: 110, currency: 'USD', request: {'draft': {}});
    await waitForCount(1);
    expect(notifications.unsyncedCount, 1);
    expect(notifications.count, 3);
    await db.saveSettlement('notify_sale', {'id': 'paid'});
    await waitForCount(0);
    expect(notifications.count, 2);
  });

  testWidgets('online-order notifications expire at store-local midnight', (
    tester,
  ) async {
    service.orders.addAll([
      OnlineOrder({
        ...online.order().data,
        'id': 'yesterday',
        'order_number': 'PAST',
        'submitted_at': '2026-11-10T16:30:00Z',
      }),
      OnlineOrder({
        ...online.order().data,
        'id': 'next_day',
        'order_number': 'NEXT',
        'posting_date': '2026-11-12',
        'submitted_at': '2026-11-11T17:00:00Z',
      }),
    ]);
    await mount(tester, const Size(390, 844), shell: true);
    final menu = find.byTooltip('Open navigation menu');
    expect(find.descendant(of: menu, matching: find.text('3')), findsOneWidget);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notification-drawer-entry')));
    await tester.pumpAndSettle();

    expect(find.text('Notifications (3)'), findsOneWidget);
    expect(find.text('Online orders (3)'), findsOneWidget);
    expect(find.textContaining('#PAST'), findsNothing);
    expect(find.textContaining('#NEXT'), findsOneWidget);

    now = DateTime.utc(2026, 11, 11, 17);
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('Notifications (1)'), findsOneWidget);
    expect(find.text('Online orders (1)'), findsOneWidget);
    expect(find.textContaining('#261111'), findsNothing);
    expect(find.textContaining('#NEXT'), findsOneWidget);
    expect(service.awaitingReview, hasLength(4));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.descendant(of: menu, matching: find.text('1')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final mobile in [false, true]) {
    testWidgets(
      'notifications combine sources, deduplicate bills and open ${mobile ? 'fullscreen' : 'a dialog'}',
      (tester) async {
        const today = '2026-12-04';
        const arrival = {
          'id': 'BK-ARRIVAL',
          'status': 'confirmed',
          'arrivalDate': today,
          'arrivalTime': '14:30',
          'guestName': 'Arrival guest',
          'pax': 2,
        };
        var arrivalCount = 2;
        final bookings = Get.put(
          BookingController(BookingService((path, query) async {
            if (path == '/bookings/BK-ARRIVAL') return {'booking': arrival};
            expect(path, '/bookings/arrivals');
            if (query['count_only'] == '1') return {'arrivalCount': arrivalCount};
            expect(query['today_only'], '1');
            final first = query['page'] == '1';
            return {
              'today': today,
              'rolloverSeconds': 3600,
              'bookings': first
                  ? [arrival, {...arrival, 'id': 'BK-IN', 'status': 'checked_in', 'guestName': 'Seated guest'}]
                  : [{...arrival, 'id': 'BK-LATER', 'status': 'requested', 'guestName': 'Second arrival'}],
              'hasMore': first,
            };
          })),
        );
        await bookings.refreshArrivalCount();
        await tester.runAsync(() async {
          await db.queueSale(
            id: 'unsynced_bill',
            profileId: fixture.profileId,
            operatorId: 'owner',
            total: 110,
            currency: 'USD',
            request: {
              'draft': {'document_number': 'BILL-001', 'lines': []},
              'receipt': {'document_number': 'BILL-001'},
            },
          );
          await db.queueSubmittedOrder(
            commandId: 'notify_submit',
            saleId: 'unsynced_bill',
            profileId: fixture.profileId,
            operatorId: 'owner',
            payload: {'lines': [], 'document_number': 'BILL-001'},
          );
          await db.recordSyncFailure(
            (await db.nextJob())!,
            const PosApiError(409, 'PRICE_CHANGED', 'Price changed'),
            null,
          );
        });
        await mount(
          tester,
          mobile ? const Size(390, 844) : const Size(1280, 850),
          shell: true,
        );
        final notifications = Get.find<NotificationController>();
        await tester.runAsync(notifications.refreshQueue);
        await tester.pumpAndSettle();
        expect(notifications.unsyncedCount, 1);
        expect(notifications.failedCount, 1);
        expect(notifications.count, 5);
        final entry = find.byTooltip(mobile ? 'Open navigation menu' : 'Notifications');
        expect(find.descendant(of: entry, matching: find.text('5')), findsOneWidget);
        Future<void> openNotifications() async {
          await tester.tap(entry);
          await tester.pumpAndSettle();
          if (mobile) {
            await tester.tap(find.byKey(const ValueKey('notification-drawer-entry')));
            await tester.pumpAndSettle();
          }
        }

        await openNotifications();
        final screen = find.byType(NotificationScreen);
        expect(screen, findsOneWidget);
        expect(tester.widget<NotificationScreen>(screen).fullscreen, mobile);
        expect(find.byType(Dialog), mobile ? findsNothing : findsOneWidget);
        if (mobile) expect(tester.getSize(screen), const Size(390, 844));
        expect(find.text('Notifications (5)'), findsOneWidget);
        expect(find.text('Online orders (2)'), findsOneWidget);
        await tester.tap(find.text('Arrival Booking (2)'));
        await tester.pumpAndSettle();
        expect(find.text('Arrival guest'), findsOneWidget);
        expect(find.text('Seated guest'), findsNothing);
        await tester.tap(find.text('Load more bookings'));
        await tester.pumpAndSettle();
        expect(find.text('Second arrival'), findsOneWidget);
        await tester.tap(find.text('Unsynced sales (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Sales with sync errors: 1'), findsOneWidget);
        expect(find.text('BILL-001'), findsOneWidget);
        await capture(
          tester,
          mobile ? 'notifications-mobile' : 'notifications-desktop',
        );
        expect(tester.takeException(), isNull);
        register.online.value = true;
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Retry'));
        });
        await tester.runAsync(notifications.refreshQueue);
        await tester.pumpAndSettle();
        expect(
          notifications.jobs.every((job) => job['status'] == 'pending'),
          isTrue,
        );
        expect(notifications.count, 5);
        // Keep a sale visible until all its queued operations are acknowledged.
        await tester.runAsync(() async {
          await db.saveSettlement('unsynced_bill', {'id': 'paid'});
        });
        await tester.runAsync(notifications.refreshQueue);
        await tester.pumpAndSettle();
        expect(notifications.count, 5);
        expect(notifications.failedCount, 0);
        await tester.runAsync(() async {
          await db.acknowledgeSubmittedOrder((await db.nextSubmittedOrder())!);
        });
        await tester.runAsync(notifications.refreshQueue);
        await tester.pumpAndSettle();
        expect(notifications.count, 4);
        expect(find.textContaining('Unsynced sales'), findsNothing);
        await tester.tap(find.text('Arrival Booking (2)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Arrival guest'));
        await tester.pumpAndSettle();
        final detail = find.byType(BookingDetailWidget);
        expect(detail, findsOneWidget);
        expect(find.textContaining('04/12/2026'), findsWidgets);
        await tester.tap(find.descendant(of: detail, matching: find.byType(CloseButton)));
        await tester.pumpAndSettle();
        arrivalCount = 0;
        await bookings.refreshArrivalCount();
        register
                .snapshot
                .value!['context']['profile']['config']['accept_online_order'] =
            false;
        register.snapshot.refresh();
        await tester.pumpAndSettle();
        expect(notifications.count, 0);
        if (!mobile) expect(find.byTooltip('Notifications'), findsOneWidget);
        await openNotifications();
        expect(find.text('No notifications'), findsOneWidget);
        expect(find.descendant(of: screen, matching: find.byType(ChoiceChip)), findsNothing);
        Navigator.of(tester.element(screen)).pop();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets(
    'accepted order shows item chips and reaccepts only rejected items into POS',
    (tester) async {
      service.detailOrder = OnlineOrder(
        {...online.order().data, 'status': 'accepted'},
        [
          {...online.item('line_1'), 'status': 'accepted'},
          {...online.item('line_2'), 'status': 'rejected'},
        ],
      );
      service.orders.assignAll([service.detailOrder!]);
      Get.find<OnlineOrderController>().statusFilter.value = 'accepted';
      await mount(tester, const Size(390, 844));
      await tester.tap(find.text('#261111-001'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
      expect(
        find.byType(Checkbox),
        findsNWidgets(2),
      ); // Select-all plus rejected item.
      expect(find.text('Reaccept & review in POS (1)'), findsOneWidget);
      await capture(tester, 'reaccept-item');
      await tester.tap(find.text('Reaccept & review in POS (1)'));
      await tester.pumpAndSettle();
      expect(register.sales.cart, hasLength(1));
      expect(
        register.sales.cart.single.order['online_order_product_id'],
        'line_2',
      );
      expect(
        register.sales.cart.single.order['online_order']['previous_decisions'],
        [
          {'id': 'line_1', 'status': 'accepted'},
          {'id': 'line_2', 'status': 'rejected'},
        ],
      );
      expect(service.cancelled, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('mobile status chips scroll and filter compact order cards', (
    tester,
  ) async {
    service.orders.add(
      OnlineOrder({
        ...online.order().data,
        'id': 'accepted',
        'order_number': '261111-003',
        'status': 'accepted',
      }),
    );
    await mount(tester, const Size(390, 844));
    Finder chip(String status) => find.byKey(ValueKey('online-status-$status'));
    final scroll = find.byKey(const ValueKey('online-status-scroll'));
    final firstCard = find.ancestor(
      of: find.text('#261111-001'),
      matching: find.byType(Card),
    );
    expect(tester.getSize(firstCard).height, lessThan(200));
    expect(
      find.descendant(of: firstCard, matching: find.text('11/11/2026')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chip(''), matching: find.text('3')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chip('submitted'), matching: find.text('2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chip('accepted'), matching: find.text('1')),
      findsOneWidget,
    );
    expect(chip('cancelled').hitTestable(), findsNothing);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: scroll, matching: find.byType(Scrollable)),
        )
        .position;
    await tester.drag(scroll, Offset(-position.maxScrollExtent - 48, 0));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    expect(chip('cancelled').hitTestable(), findsOneWidget);
    await tester.ensureVisible(chip('accepted'));
    await tester.pumpAndSettle();
    await tester.tap(chip('accepted'));
    await tester.pumpAndSettle();
    expect(find.text('#261111-003'), findsOneWidget);
    expect(find.text('#261111-001'), findsNothing);
    await tester.ensureVisible(chip(''));
    await tester.pumpAndSettle();
    await tester.tap(chip(''));
    await tester.tap(find.byTooltip('Search table #'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'B2');
    await tester.pumpAndSettle();
    expect(find.text('#261111-002'), findsOneWidget);
    expect(find.text('#261111-003'), findsNothing);
    expect(
      find.descendant(of: chip(''), matching: find.text('3')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
  for (final mobile in [false, true]) {
    testWidgets(
      '${mobile ? 'drawer' : 'rail'} follows Accept Online Order on profile refresh',
      (tester) async {
        final config =
            register.snapshot.value!['context']['profile']['config'] as Map;
        config.remove('accept_online_order');
        service.notification.value = online.order();
        await mount(
          tester,
          mobile ? const Size(390, 844) : const Size(1280, 850),
          shell: true,
        );
        expect(find.byType(OnlineOrderScreen), findsNothing);
        expect(
          find.byTooltip('Notifications'),
          mobile ? findsNothing : findsOneWidget,
        );
        expect(find.text('New online order'), findsNothing);
        if (mobile) {
          await tester.tap(find.byTooltip('Open navigation menu'));
          await tester.pumpAndSettle();
          expect(find.widgetWithText(ListTile, 'Online orders'), findsNothing);
        } else {
          expect(find.byTooltip('Online orders'), findsNothing);
        }

        config['accept_online_order'] = true;
        register.snapshot.refresh();
        await tester.pumpAndSettle();
        if (mobile) {
          expect(
            find.widgetWithText(ListTile, 'Online orders'),
            findsOneWidget,
          );
          await tester.tap(find.widgetWithText(ListTile, 'Online orders'));
          await tester.pumpAndSettle();
        } else {
          expect(find.byTooltip('Online orders'), findsOneWidget);
          expect(find.byTooltip('Notifications'), findsOneWidget);
        }
        expect(find.byType(OnlineOrderScreen), findsOneWidget);

        config['accept_online_order'] = false;
        register.snapshot.refresh();
        await tester.pumpAndSettle();
        expect(find.byType(OnlineOrderScreen), findsNothing);
        expect(
          find.byTooltip('Notifications'),
          mobile ? findsNothing : findsOneWidget,
        );
        expect(find.text('New online order'), findsNothing);
        if (mobile) {
          await tester.tap(find.byTooltip('Open navigation menu'));
          await tester.pumpAndSettle();
          expect(find.widgetWithText(ListTile, 'Online orders'), findsNothing);
        } else {
          expect(find.byTooltip('Online orders'), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }
  for (final mobileOrderMode in [false, true]) {
    testWidgets(
      'mobile details select items and stage POS without accepting remotely (order mode=$mobileOrderMode)',
      (tester) async {
        register.deviceMode.value = mobileOrderMode
            ? DeviceMode.mobileOrder
            : DeviceMode.pos;
        await mount(tester, const Size(390, 844));
        await tester.tap(find.text('#261111-001'));
        await tester.pumpAndSettle();
        expect(find.byType(OnlineOrderDetailDialogWidget), findsOneWidget);
        final sheet = find.byType(BottomSheet);
        expect(sheet, findsOneWidget);
        expect(find.byType(Dialog), findsNothing);
        expect(tester.getRect(sheet).bottom, closeTo(844, 1));
        expect(tester.getSize(sheet).height, lessThan(600));
        final productCard = find.ancestor(
          of: find.text('COF · Large').first,
          matching: find.byType(Card),
        );
        expect(tester.getSize(productCard).height, lessThan(112));
        expect(tester.takeException(), isNull);
        await capture(tester, 'mobile-detail');
        await tester.tap(find.byType(Checkbox).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Accept & review in POS (1)'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(register.sales.cart.length, 1);
        expect(
          register.sales.cart.single.order['online_order_product_id'],
          'line_1',
        );
        expect(register.sales.cart.single.submitted, isFalse);
        expect(register.tab.value, RegisterController.sellTab);
        expect(await service.store.records('store'), isEmpty);
        expect(
          register.sales.paymentBlocker,
          mobileOrderMode ? 'device_mode_order_only' : 'online_submit_first',
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  for (final existingBill in [false, true]) {
    testWidgets(
      'online order review closes before opening Sell (existing bill=$existingBill)',
      (tester) async {
        if (existingBill) {
          await tester.runAsync(() async {
            await db.saveSnapshot(
              fixture.profileId,
              fixture.snapshot('morning'),
            );
            await register.authority.execute(
              commandId: 'existing',
              operatorId: 'owner',
              action: RegisterAction.hold,
              body: fixture.order(),
            );
            register.heldBills.assignAll(
              await db.watchHeldBills(profileId: fixture.profileId).first,
            );
          });
        }
        final rechecking = Completer<void>();
        final checked = Completer<void>();
        var reads = 0;
        service.beforeDetail = () async {
          if (++reads == 3) {
            rechecking.complete();
            await checked.future;
          }
        };
        register.stage.value = RegisterStage.ready;
        await mount(
          tester,
          existingBill ? const Size(390, 844) : const Size(1055, 610),
          shell: true,
          feedback: true,
        );
        await tester.tap(find.text('#261111-001'));
        await tester.pumpAndSettle();
        final detail = find.byType(OnlineOrderDetailDialogWidget);
        expect(detail, findsOneWidget);
        final route = ModalRoute.of(tester.element(detail))!;
        var detailClosed = false;
        unawaited(
          route.completed.then<void>((_) {
            detailClosed = true;
          }),
        );
        bool? closedBeforeSell;
        final navigation = ever(register.tab, (tab) {
          if (tab == RegisterController.sellTab)
            closedBeforeSell = detailClosed;
        });
        addTearDown(navigation.dispose);

        await tester.tap(find.text('Accept & review in POS (2)'));
        try {
          if (existingBill) {
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
            await tester.tap(find.text('#EXISTING'));
          }
          for (var frame = 0; frame < 50 && !rechecking.isCompleted; frame++) {
            await tester.pump(const Duration(milliseconds: 20));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
          }
          expect(rechecking.isCompleted, isTrue);
          await tester.pump();
          expect(register.tab.value, RegisterController.onlineOrdersTab);
          expect(route.isCurrent, isTrue);
        } finally {
          checked.complete();
        }
        final itemCount = existingBill ? 3 : 2;
        for (
          var frame = 0;
          frame < 50 && register.sales.cart.length != itemCount;
          frame++
        ) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(register.sales.cart, hasLength(itemCount));
        expect(closedBeforeSell, isTrue);
        expect(detail, findsNothing);
        expect(find.byType(SellView), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets(
    'existing table always offers existing or new bill before importing',
    (tester) async {
      await tester.runAsync(() async {
        final data = fixture.snapshot('morning');
        await db.saveSnapshot(fixture.profileId, data);
        await register.authority.execute(
          commandId: 'existing',
          operatorId: 'owner',
          action: RegisterAction.hold,
          body: fixture.order(),
        );
        register.heldBills.assignAll(
          await db.watchHeldBills(profileId: fixture.profileId).first,
        );
      });
      await mount(tester, const Size(1280, 850));
      await tester.tap(find.text('#261111-001'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.text('Accept & review in POS (2)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(TableBillsDialog), findsOneWidget);
      expect(find.text('table_new_bill'.tr), findsOneWidget);
      expect(register.sales.cart, isEmpty);
      await capture(tester, 'choose-bill');
      await tester.tap(find.text('#EXISTING'));
      await tester.pumpAndSettle();
      expect(register.sales.activeBillId, 'existing');
      expect(register.sales.cart.length, 3);
      expect(
        register.sales.cart
            .where((line) => line.order['online_order'] != null)
            .length,
        2,
      );
      expect(register.sales.cart.every((line) => !line.submitted), isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'multiple bills require an explicit choice and allow a new bill on the same table',
    (tester) async {
      await tester.runAsync(() async {
        final data = fixture.snapshot('morning');
        data['context']['capabilities']['additional_table_bills'] = true;
        await db.saveSnapshot(fixture.profileId, data);
        for (final id in ['one', 'two']) {
          await register.authority.execute(
            commandId: id,
            operatorId: 'owner',
            action: RegisterAction.hold,
            body: {
              ...fixture.order(),
              if (id == 'two') 'additional_table_bill': true,
            },
          );
        }
        register.heldBills.assignAll(
          await db.watchHeldBills(profileId: fixture.profileId).first,
        );
      });
      await mount(tester, const Size(390, 844));
      await tester.tap(find.text('#261111-001'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accept & review in POS (2)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('#ONE'), findsOneWidget);
      expect(find.text('#TWO'), findsOneWidget);
      expect(register.sales.cart, isEmpty);
      await tester.tap(find.text('table_new_bill'.tr));
      await tester.pumpAndSettle();
      expect(register.sales.activeBillId, isNull);
      expect(register.sales.tableId.value, 'table');
      expect(register.sales.isStartingAdditionalTableBill, isTrue);
      expect(register.sales.cart.length, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('compact Khmer layout and rejection confirmation fit', (
    tester,
  ) async {
    service.detailOrder = OnlineOrder(online.order().data, [
      for (var i = 0; i < 10; i++)
        {...online.item('line_$i'), 'status': 'submitted'},
    ]);
    tester.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester, const Size(360, 640), locale: const Locale('km'));
    expect(tester.takeException(), isNull);
    await capture(tester, 'mobile-khmer');
    await tester.tap(find.text('#261111-001'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await capture(tester, 'detail-khmer');
    final sheet = find.byType(BottomSheet);
    Finder inside(Finder child) => find.descendant(of: sheet, matching: child);
    final title = inside(find.text('#261111-001'));
    final reject = inside(find.text('online_reject'.tr));
    final items = inside(find.byType(ListView));
    expect(inside(find.text('online_submitted'.tr)), findsOneWidget);
    final titlePosition = tester.getTopLeft(title);
    final rejectPosition = tester.getBottomRight(reject);
    await tester.drag(items, const Offset(0, -200));
    await tester.pumpAndSettle();
    final scroll = find.descendant(of: items, matching: find.byType(Scrollable));
    expect(tester.state<ScrollableState>(scroll).position.pixels, greaterThan(0));
    expect(tester.getTopLeft(title), titlePosition);
    expect(tester.getBottomRight(reject), rejectPosition);
    await tester.tap(reject);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('online_reject'.tr).last);
    await tester.pumpAndSettle();
    expect(service.cancelled, 1);
    expect(register.sales.cart, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
