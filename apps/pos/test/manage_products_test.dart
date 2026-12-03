import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_access.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/manages/manage_sreen.dart';
import 'package:emenu_pos/features/manages/manage_service.dart';
import 'package:emenu_pos/features/manages/product_mangement/product_controller.dart';
import 'package:emenu_pos/features/manages/product_mangement/product_list.dart';
import 'package:emenu_pos/features/manages/product_mangement/product_list_options.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tz;

class _Access extends RegisterAccess {
  _Access(super.database);
  @override
  Future<T> withSession<T>(
    PosApi api,
    String operatorId,
    Future<T> Function(String) request, {
    String? profileId,
  }) => request('test-token');
}

class _Register extends RegisterController {
  _Register(super.database, this.api) : super(access: _Access(database));
  @override
  final PosApi api;
}

_Register _productRegister(RegisterDatabase db, PosApi api) =>
    _Register(db, api)
      ..stage.value = RegisterStage.ready
      ..installation.value = const RegisterInstallation(
        id: 1,
        apiOrigin: 'https://shop.example',
        businessId: 'b',
        businessSlug: 'cafe',
        profileId: 'p',
        branchId: 'main',
      )
      ..operator.value = const RegisterOperator(
        id: 'manager',
        email: 'manager@example.test',
        displayName: 'Manager',
        role: 'manager',
        failedPins: 0,
        accessRevoked: false,
      );

Json _catalogPage({List<Json> products = const []}) => {
  'currency': 'USD',
  'has_more': false,
  'products': products,
  'filter_options': {
    'categories': [
      {'id': 'drinks', 'name': 'Drinks'},
    ],
    'revenue_groups': [
      {'id': 'general', 'name': 'General', 'enabled': true},
    ],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz.initializeTimeZones);
  tearDown(Get.reset);
  testWidgets(
    'Manage is a destination in the rail, drawer, and bottom navigation',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      tester.view.physicalSize = const Size(1100, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final register = RegisterController(db);
      register.stage.value = RegisterStage.ready;
      register.operator.value = const RegisterOperator(
        id: 'owner',
        email: 'owner@test.example',
        displayName: 'Owner',
        role: 'owner',
        failedPins: 0,
        accessRevoked: false,
      );
      register.snapshot.value = {
        'context': {
          'profile': {
            'name': 'Main',
            'config': {'table_mode': 'disabled', 'cashier_shift_enabled': true},
          },
          'business': {
            'currency': 'USD',
            'secondary_exchange_rate': '4000',
            'timezone': 'Asia/Phnom_Penh',
          },
        },
        'catalog': {'products': []},
        'customers': [],
        'tables': [],
      };
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Manage'));
      await tester.pumpAndSettle();
      expect(register.tab.value, RegisterController.manageTab);
      expect(find.text('Product management'), findsOneWidget);
      tester.view.physicalSize = const Size(415, 850);
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(NavigationDestination, 'Manage'),
        findsOneWidget,
      );
      tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(Drawer), matching: find.text('Manage')),
        findsOneWidget,
      );
      register.operator.value = register.operator.value!.copyWith(
        role: 'editor',
      );
      await tester.pumpAndSettle();
      expect(find.text('Manage'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      Get.reset();
      await tester.pump(const Duration(seconds: 3));
    },
  );
  testWidgets(
    'manager opens Manage, validates and adds a product, then loses access on operator change',
    (tester) async {
      tester.view.physicalSize = const Size(430, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final added = <Json>[];
      final api = PosApi(
        'https://shop.example',
        client: MockClient((req) async {
          expect(req.headers['Authorization'], 'Bearer test-token');
          if (req.url.path.endsWith('/photo')) {
            expect(
              req.headers['content-type'],
              startsWith('multipart/form-data'),
            );
            expect(latin1.decode(req.bodyBytes), contains('product.png'));
            return http.Response('{"id":"photo-1"}', 201);
          }
          if (req.url.path.endsWith('/categories')) {
            return http.Response(
              jsonEncode({
                'categories': [
                  {'id': 'drinks', 'name': 'Drinks'},
                ],
              }),
              200,
            );
          }
          expect(req.url.path, endsWith('/manage/products'));
          if (req.method == 'POST') {
            expect(req.headers['Idempotency-Key'], isNotEmpty);
            added.add(jsonObject(jsonDecode(req.body)));
            return http.Response('{"id":"tea"}', 201);
          }
          return http.Response(
            jsonEncode({
              'currency': 'USD',
              'has_more': false,
              'products': [
                for (final p in added)
                  if (p['name'].toString().contains(
                    req.url.queryParameters['q'] ?? '',
                  ))
                    {...p, 'id': 'tea', 'category_name': 'Drinks'},
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final r = _Register(db, api);
      const manager = RegisterOperator(
        id: 'manager',
        email: 'm@test.example',
        displayName: 'Manager',
        role: 'manager',
        failedPins: 0,
        accessRevoked: false,
      );
      r.stage.value = RegisterStage.ready;
      r.installation.value = const RegisterInstallation(
        id: 1,
        apiOrigin: 'https://shop.example',
        businessId: 'b',
        businessSlug: 'cafe',
        profileId: 'p',
        branchId: 'main',
      );
      r.operator.value = manager;
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(body: ManageScreen(register: r)),
        ),
      );
      await tester.tap(find.text('Product management'));
      await tester.pumpAndSettle();
      expect(find.text('No products yet'), findsOneWidget);
      await tester.tap(find.byTooltip('Add product'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a product code'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('product-code')),
        'TEA01',
      );
      await tester.enterText(
        find.byKey(const ValueKey('product-name')),
        'Green tea',
      );
      await tester.enterText(
        find.byKey(const ValueKey('product-price')),
        '3.75',
      );
      await tester.ensureVisible(find.text('Select a category').first);
      await tester.tap(find.text('Select a category').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drinks').last);
      await tester.pumpAndSettle();
      const picker = MethodChannel('plugins.flutter.io/image_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        picker,
        (_) async =>
            File('android/app/src/main/res/mipmap-mdpi/ic_launcher.png')
                .absolute
                .path,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
      final upload = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Upload photo'),
      );
      await tester.runAsync(upload.onPressed! as Future<void> Function());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove photo'), findsOneWidget);
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(added.single, {
        'code': 'TEA01',
        'name': 'Green tea',
        'category_id': 'drinks',
        'price_minor': 375,
        'media_id': 'photo-1',
        'currency': 'USD',
      });
      expect(find.text('Green tea'), findsOneWidget);
      expect(find.text('TEA01 · Drinks'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byTooltip('manage_search_products'.tr));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'absent');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.text('No matching products'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.text('Green tea'), findsOneWidget);
      r.operator.value = manager.copyWith(role: 'editor');
      await tester.pumpAndSettle();
      expect(find.text('Green tea'), findsNothing);
      expect(find.text('Add product'), findsNothing);
      r.selectTab(RegisterController.manageTab);
      expect(r.tab.value, isNot(RegisterController.manageTab));
      expect(r.message.value, 'PERMISSION_DENIED');
      await tester.pumpWidget(const SizedBox());
      Get.reset();
    },
  );

  testWidgets(
    'products scroll in 20-row pages and retry the failed page once',
    (tester) async {
      tester.view.physicalSize = const Size(430, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final pages = <int>[];
      final pageSizes = <String?>[];
      var failSecond = true;
      final api = PosApi(
        'https://shop.example',
        client: MockClient((request) async {
          pageSizes.add(request.url.queryParameters['page_size']);
          final page = int.parse(request.url.queryParameters['page']!);
          pages.add(page);
          if (page == 2 && failSecond) {
            failSecond = false;
            return http.Response(
              '{"error":"Try again","code":"TEMPORARY"}',
              503,
            );
          }
          return http.Response(
            jsonEncode({
              'currency': 'USD',
              'has_more': page < 3,
              'products': [
                for (var i = (page - 1) * 20; i < (page * 20).clamp(0, 45); i++)
                  {'id': 'p$i', 'name': 'Product $i', 'price_minor': 100},
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final c = Get.put(
        ProductController(ManageService(_productRegister(db, api))),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: const ProductList(),
        ),
      );
      await tester.pumpAndSettle();
      expect(c.error.value, isNull, reason: 'Requested pages: $pages');
      expect(c.products, hasLength(20));
      expect(pages, [1]);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Show more products'), findsNothing);
      c.scroll.jumpTo(c.scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(pages, [1, 2]);
      expect(c.products, hasLength(20));
      await tester.pump(const Duration(seconds: 1));
      expect(pages, [1, 2]);
      c.scroll.jumpTo(c.scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('Retry').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(c.products, hasLength(40));
      expect(pages, [1, 2, 2]);
      c.scroll.jumpTo(c.scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(c.products, hasLength(45));
      expect(pages, [1, 2, 2, 3]);
      expect(c.hasMore.value, false);
      expect(pageSizes, everyElement('20'));
      c.scroll.jumpTo(c.scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(pages, [1, 2, 2, 3]);
      tester.view.physicalSize = const Size(1100, 820);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(TextField),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('product search waits 700 ms after the last keystroke', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final queries = <Map<String, String>>[];
    final api = PosApi(
      'https://shop.example',
      client: MockClient((request) async {
        queries.add(request.url.queryParameters);
        return http.Response(jsonEncode(_catalogPage()), 200);
      }),
    );
    addTearDown(api.close);
    Get.put(ProductController(ManageService(_productRegister(db, api))));
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: const ProductList(),
      ),
    );
    await tester.pumpAndSettle();
    expect(queries, hasLength(1));
    await tester.tap(find.byTooltip('manage_search_products'.tr));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 't');
    await tester.pump(const Duration(milliseconds: 600));
    expect(queries, hasLength(1));
    await tester.enterText(find.byType(TextField), 'tea');
    await tester.pump(const Duration(milliseconds: 699));
    expect(queries, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(queries, hasLength(2));
    expect(queries.last['q'], 'tea');
    expect(queries.last['page'], '1');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'product options use sheets on small screens and dialogs on wide screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final queries = <Map<String, String>>[];
      final api = PosApi(
        'https://shop.example',
        client: MockClient((request) async {
          queries.add(request.url.queryParameters);
          return http.Response(jsonEncode(_catalogPage()), 200);
        }),
      );
      addTearDown(api.close);
      final c = Get.put(
        ProductController(ManageService(_productRegister(db, api))),
      );
      const primary = Color(0xff315aaf);
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: primary)
                .copyWith(primary: primary),
          ),
          home: const ProductList(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('refresh'.tr), findsNothing);
      expect(find.byType(RefreshIndicator), findsNothing);
      final fab = tester.widget<FloatingActionButton>(
        find.byType(FloatingActionButton),
      );
      expect(fab.backgroundColor, primary);
      expect(
        fab.foregroundColor,
        Theme.of(tester.element(find.byType(FloatingActionButton)))
            .colorScheme
            .onPrimary,
      );
      await tester.tap(find.byTooltip('Sort by'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.tap(find.text('Price: Low to High'));
      await tester.pumpAndSettle();
      expect(queries.last['sort'], 'price_asc');
      expect(queries.last['page'], '1');
      await tester.tap(find.byTooltip('Filter products'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      final beforeApply = queries.length;
      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drinks'));
      await tester.pumpAndSettle();
      final revenue = find.byType(DropdownButtonFormField<String>).at(0);
      await tester.ensureVisible(revenue);
      await tester.tap(revenue);
      await tester.pumpAndSettle();
      await tester.tap(find.text('General').last);
      await tester.pumpAndSettle();
      final status = find.byType(DropdownButtonFormField<String>).at(1);
      await tester.ensureVisible(status);
      await tester.tap(status);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unavailable').last);
      await tester.pumpAndSettle();
      expect(queries, hasLength(beforeApply));
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(queries.last, containsPair('category_id', 'drinks'));
      expect(queries.last, containsPair('revenue_group', 'general'));
      expect(queries.last, containsPair('is_available', '0'));
      expect(queries.last, containsPair('sort', 'price_asc'));
      expect(queries.last['page'], '1');
      expect(c.filters.value.count, 3);
      expect(find.text('No matching products'), findsOneWidget);
      await tester.tap(find.byTooltip('Filter products'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(
        c.filters.value.count,
        3,
        reason: 'Closing discards draft changes',
      );
      tester.view.physicalSize = const Size(1100, 820);
      await tester.pumpAndSettle();
      expect(find.byTooltip('refresh'.tr), findsOneWidget);
      await tester.tap(find.byTooltip('Sort by'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.text('Newest'));
      await tester.pumpAndSettle();
      expect(queries.last['sort'], 'newest');
      await tester.tap(find.byTooltip('Filter products'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(c.filters.value.count, 0);
      expect(queries.last.containsKey('category_id'), false);
      expect(queries.last.containsKey('revenue_group'), false);
      expect(queries.last.containsKey('is_available'), false);
      expect(queries.last['sort'], 'newest');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant({TargetPlatform.windows}),
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'pull to refresh recovers errors and empty products on ${platform.name}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        var requests = 0;
        final api = PosApi(
          'https://shop.example',
          client: MockClient((request) async {
            requests++;
            if (requests == 1) {
              return http.Response('{"error":"Temporary error"}', 503);
            }
            return http.Response(
              jsonEncode(
                _catalogPage(
                  products: [
                    if (requests > 2)
                      {'id': 'tea', 'name': 'Tea', 'price_minor': 100},
                  ],
                ),
              ),
              200,
            );
          }),
        );
        addTearDown(api.close);
        final c = Get.put(
          ProductController(ManageService(_productRegister(db, api))),
        );
        await tester.pumpWidget(
          GetMaterialApp(
            locale: const Locale('en'),
            translations: PosTranslations(),
            home: const ProductList(),
          ),
        );
        await tester.pumpAndSettle();
        expect(c.error.value, isNotNull);
        expect(find.byType(RefreshIndicator), findsOneWidget);
        expect(find.byTooltip('refresh'.tr), findsNothing);
        for (var expected = 2; expected <= 4; expected++) {
          await tester.drag(
            find.byType(CustomScrollView),
            const Offset(0, 400),
          );
          await tester.pumpAndSettle();
          expect(requests, expected);
          expect(c.error.value, isNull);
        }
        expect(find.text('Tea'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant({platform}),
    );
  }

  for (final changeSort in [true, false]) {
    test(
      'changing ${changeSort ? 'sort' : 'filters'} resets paging and discards old responses',
      () async {
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final oldPage = Completer<http.Response>();
        final queries = <Map<String, String>>[];
        final api = PosApi(
          'https://shop.example',
          client: MockClient((request) async {
            final query = request.url.queryParameters;
            queries.add(query);
            if (query['page'] == '2') return oldPage.future;
            final changed =
                query['sort'] == 'price_asc' || query['is_available'] == '0';
            return http.Response(
              jsonEncode({
                ..._catalogPage(
                  products: [
                    {'id': changed ? 'fresh' : 'old'},
                  ],
                ),
                'has_more': !changed,
              }),
              200,
            );
          }),
        );
        addTearDown(api.close);
        final c = ProductController(ManageService(_productRegister(db, api)));
        addTearDown(c.onDelete.call);
        await c.load();
        final pending = c.load(more: true);
        if (changeSort) {
          await c.setSort(ProductSort.priceAscending);
        } else {
          await c.setFilters(
            const ProductFilters(
              categoryId: 'drinks',
              revenueGroup: 'general',
              available: false,
              featured: true,
              openProduct: false,
              kitchen: true,
            ),
          );
          expect(queries.last, containsPair('category_id', 'drinks'));
          expect(queries.last, containsPair('revenue_group', 'general'));
          expect(queries.last, containsPair('is_featured', '1'));
          expect(queries.last, containsPair('is_open_product', '0'));
          expect(queries.last, containsPair('allow_send_to_kitchen', '1'));
        }
        oldPage.complete(
          http.Response(
            '{"currency":"USD","has_more":true,"products":[{"id":"stale"}]}',
            200,
          ),
        );
        await pending;
        expect(queries.map((query) => query['page']), ['1', '2', '1']);
        expect(c.products.map((row) => row['id']), ['fresh']);
        expect(c.hasMore.value, false);
        expect(c.loading.value, false);
      },
    );
  }

  test('a search discards an older in-flight product page', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final oldPage = Completer<http.Response>();
    final api = PosApi(
      'https://shop.example',
      client: MockClient((request) async {
        if (request.url.queryParameters['page'] == '2') {
          return oldPage.future;
        }
        final searching = request.url.queryParameters['q'] == 'fresh';
        return http.Response(
          jsonEncode({
            'currency': 'USD',
            'has_more': !searching,
            'products': [
              {
                'id': searching ? 'fresh' : 'old',
                'name': 'Product',
                'price_minor': 100,
              },
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(api.close);
    final c = ProductController(ManageService(_productRegister(db, api)));
    addTearDown(() => c.onDelete());
    await c.load();
    final pending = c.load(more: true);
    c.changeSearch('fresh');
    await c.load();
    oldPage.complete(
      http.Response(
        '{"currency":"USD","has_more":true,"products":[{"id":"stale"}]}',
        200,
      ),
    );
    await pending;
    expect(c.products.map((row) => row['id']), ['fresh']);
    expect(c.hasMore.value, false);
    expect(c.loading.value, false);
  });

  testWidgets(
    'category series allows a blank code and retries the same create command',
    (tester) async {
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final commands = <String>[];
      final bodies = <Json>[];
      var saved = false;
      final api = PosApi(
        'https://shop.example',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/categories')) {
            return http.Response(
              '{"categories":[{"id":"drinks","name":"Drinks","effective_product_code_series_id":"parent-series"}]}',
              200,
            );
          }
          if (request.method == 'POST') {
            commands.add(request.headers['Idempotency-Key']!);
            bodies.add(jsonObject(jsonDecode(request.body)));
            if (commands.length == 1) {
              return http.Response(
                '{"error":"Try saving again","code":"TEMPORARY"}',
                503,
              );
            }
            saved = true;
            return http.Response('{"id":"new","code":"DR-0001"}', 201);
          }
          return http.Response(
            jsonEncode({
              'currency': 'USD',
              'has_more': false,
              'products': [
                if (saved)
                  {
                    'id': 'new',
                    'code': 'DR-0001',
                    'name': 'Auto tea',
                    'price_minor': 200,
                  },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      Get.put(ProductController(ManageService(_productRegister(db, api))));
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: const ProductList(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add product'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('product-name')),
        'Auto tea',
      );
      await tester.enterText(
        find.byKey(const ValueKey('product-price')),
        '2.00',
      );
      await tester.ensureVisible(find.text('Select a category').first);
      await tester.tap(find.text('Select a category').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drinks').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Leave blank to generate a code when saved.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(commands, hasLength(1));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(commands, hasLength(2));
      expect(commands[0], commands[1]);
      expect(bodies.first.containsKey('code'), false);
      expect(bodies.first['category_id'], 'drinks');
      expect(find.text('DR-0001'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
