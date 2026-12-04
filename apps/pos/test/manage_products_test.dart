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
import 'package:emenu_pos/features/manages/product_mangement/product_detail.dart';
import 'package:emenu_pos/features/manages/product_mangement/product_detail_controller.dart';
import 'package:emenu_pos/features/manages/product_mangement/product_list.dart';
import 'package:emenu_pos/features/manages/product_mangement/product_list_options.dart';
import 'package:emenu_pos/features/manages/product_mangement/widgets/product_catalog_sidebar.dart';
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
  int menuReloads = 0;
  @override
  Future<bool> reloadMenu() async {
    menuReloads++;
    return true;
  }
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

Json _catalogPage({
  List<Json> products = const [],
  List<Json> categories = const [
    {'id': 'drinks', 'name': 'Drinks'},
  ],
}) => {
  'currency': 'USD',
  'has_more': false,
  'products': products,
  'filter_options': {
    'categories': categories,
    'revenue_groups': [
      {'id': 'general', 'name': 'General', 'enabled': true},
    ],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz.initializeTimeZones);
  tearDown(Get.reset);
  testWidgets('Manage opens category and POS menu hierarchies', (tester) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 820);
    var menusEnabled = true;
    var readOnly = false;
    final categories = <Json>[
      {'id': 'drinks', 'name': 'Drinks', 'revision': 'drinks-revision'},
      {'id': 'hot', 'parent_id': 'drinks', 'name': 'Hot drinks'},
    ];
    final api = PosApi(
      'https://shop.example',
      client: MockClient((request) async {
        expectSync(request.headers['Authorization'], 'Bearer test-token');
        if (request.method != 'GET') {
          expectSync(request.headers['Idempotency-Key'], isNotEmpty);
          final fields = jsonObject(jsonDecode(request.body));
          if (request.method == 'POST') {
            expectSync(request.url.path, endsWith('/manage/categories'));
            expectSync(fields['name_km'], 'Bakery');
            categories.add({
              ...fields,
              'name': fields['name_km'],
              'id': 'bakery',
              'revision': 'new',
            });
            return http.Response('{"id":"bakery"}', 201);
          }
          expectSync(request.url.path, endsWith('/manage/categories/bakery'));
          if (request.method == 'PATCH') {
            expectSync(fields['revision'], 'new');
            expectSync(fields['is_active'], isFalse);
            categories[categories.indexWhere((row) => row['id'] == 'bakery')] = {
              ...fields,
              'name': fields['name_km'],
              'id': 'bakery',
              'revision': 'updated',
            };
            return http.Response('{"id":"bakery"}', 200);
          }
          expectSync(request.method, 'DELETE');
          expectSync(fields['revision'], 'updated');
          categories.removeWhere((row) => row['id'] == 'bakery');
          return http.Response('{"id":"bakery"}', 200);
        }
        expectSync(request.url.path, endsWith('/manage/categories'));
        final management = request.url.queryParameters['management'] == '1';
        return http.Response(
          jsonEncode({
            'categories': categories,
            if (management) ...{
              'category_management': true,
              'read_only': readOnly,
            },
            'menus_enabled': menusEnabled,
            'menus': [
              if (menusEnabled) ...[
                {'id': 'main', 'name': 'Main menu'},
                {'id': 'food', 'parent_id': 'main', 'name': 'Food'},
                {'id': 'breakfast', 'parent_id': 'food', 'name': 'Breakfast'},
              ],
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(api.close);
    final register = _productRegister(db, api);
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: Scaffold(body: ManageScreen(register: register)),
      ),
    );

    await tester.tap(find.text('Product categories'));
    await tester.pumpAndSettle();
    final addCategory = find.byTooltip('Add category');
    expect(addCategory, findsOneWidget);
    expect(find.text('Hot drinks'), findsNothing);
    await tester.tap(find.text('Drinks'));
    await tester.pumpAndSettle();
    expect(find.text('Hot drinks'), findsOneWidget);
    await tester.tap(find.text('Go up one level'));
    await tester.pumpAndSettle();
    expect(find.text('Hot drinks'), findsNothing);

    await tester.tap(addCategory);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Khmer name'),
      'Bakery',
    );
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.tap(save);
    await tester.pumpAndSettle();
    final bakery = find.widgetWithText(ListTile, 'Bakery');
    final editBakery = find.descendant(
      of: bakery,
      matching: find.byTooltip('Edit category'),
    );
    expect(bakery, findsOneWidget);
    await tester.tap(editBakery);
    await tester.pumpAndSettle();
    final active = find.widgetWithText(SwitchListTile, 'Active');
    await tester.ensureVisible(active);
    await tester.pumpAndSettle();
    await tester.tap(active);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Inactive'), findsOneWidget);
    await tester.tap(editBakery);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete category'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(bakery, findsNothing);
    expect(register.menuReloads, 3);

    readOnly = true;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(addCategory, findsNothing);
    expect(find.byTooltip('Edit category'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(390, 780);
    await tester.pumpAndSettle();
    await tester.tap(find.text('POS menus'));
    await tester.pumpAndSettle();
    expect(find.text('Main menu'), findsOneWidget);
    final breakfast = find.widgetWithText(ListTile, 'Breakfast');
    await tester.enterText(find.byType(TextField), 'Breakfast');
    await tester.pump(const Duration(milliseconds: 699));
    expect(breakfast, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(breakfast, findsOneWidget);
    expect(find.text('Main menu › Food'), findsOneWidget);
    menusEnabled = false;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(
      find.text('POS menus are disabled for this business.'),
      findsOneWidget,
    );
    expect(
      tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Edit in Admin Control'),
      ).onPressed,
      isNull,
    );

    await tester.pumpWidget(const SizedBox());
  });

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
      final account = register.operator.value!;
      void showProfileActor(String id, String role) {
        final state = register.snapshot.value!;
        register.snapshot.value = {
          ...state,
          'context': {
            ...jsonObject(state['context']),
            'operator': {'id': id, 'role': role},
          },
        };
      }

      showProfileActor(account.id, 'editor');
      await tester.pumpAndSettle();
      expect(find.text('Manage'), findsNothing);
      showProfileActor('previous-cashier', 'editor');
      register.operator.value = account.copyWith(role: 'manager');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Manage'), findsOneWidget);
      register.operator.value = account.copyWith(role: 'editor');
      showProfileActor('previous-owner', 'owner');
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
          expectSync(req.headers['Authorization'], 'Bearer test-token');
          if (req.url.path.endsWith('/photo')) {
            expectSync(
              req.headers['content-type'],
              startsWith('multipart/form-data'),
            );
            expectSync(latin1.decode(req.bodyBytes), contains('product.png'));
            return http.Response('{"id":"photo-1"}', 201);
          }
          if (req.url.path.endsWith('/categories')) {
            return http.Response(
              jsonEncode({
                'categories': [
                  {'id': 'drinks', 'name': 'Drinks'},
                ],
                'menus_enabled': true,
                'menus': [
                  {'id': 'main', 'name': 'Main menu'},
                  {'id': 'beverages', 'name': 'Beverages', 'parent_id': 'main'},
                ],
              }),
              200,
            );
          }
          expectSync(req.url.path, endsWith('/manage/products'));
          if (req.method == 'POST') {
            expectSync(req.headers['Idempotency-Key'], isNotEmpty);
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
            headers: {'content-type': 'application/json; charset=utf-8'},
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
      expect(
        tester.getTopLeft(find.text('Product photo')).dy,
        lessThan(tester.getTopLeft(find.text('Product details')).dy),
      );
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
      expect(find.text('English name'), findsNothing);
      final mainName = find.byKey(const ValueKey('product-name'));
      final showOtherNames = find.descendant(
        of: mainName,
        matching: find.byTooltip('Show other languages'),
      );
      await tester.ensureVisible(showOtherNames);
      await tester.tap(showOtherNames);
      await tester.pumpAndSettle();
      final englishName = find.widgetWithText(TextFormField, 'English name');
      final chineseName = find.widgetWithText(TextFormField, 'Chinese name');
      expect(
        tester.getTopLeft(englishName).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(mainName).dy),
      );
      expect(
        tester.getBottomLeft(chineseName).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const ValueKey('product-code'))).dy,
        ),
      );
      await tester.enterText(
        englishName,
        'Green tea with mint',
      );
      await tester.enterText(chineseName, '綠茶');
      final hideOtherNames = find.byTooltip('Hide other languages');
      await tester.ensureVisible(hideOtherNames);
      await tester.tap(hideOtherNames);
      await tester.pumpAndSettle();
      expect(englishName, findsNothing);
      expect(chineseName, findsNothing);
      await tester.ensureVisible(find.text('Select a category').first);
      await tester.tap(find.text('Select a category').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drinks').last);
      await tester.pumpAndSettle();
      final assignMenu = find.widgetWithText(OutlinedButton, 'Assign menu');
      await tester.ensureVisible(assignMenu);
      expect(
        tester.getSize(assignMenu).width,
        closeTo(
          tester.getSize(find.byKey(const ValueKey('product-name'))).width,
          1,
        ),
      );
      await tester.tap(assignMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Main menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beverages'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      final selectedMenu = find.widgetWithText(
        InputChip,
        'Main menu › Beverages',
      );
      expect(selectedMenu, findsOneWidget);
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
      await tester.tap(find.text('Save and new'));
      await tester.pumpAndSettle();
      expect(added.single, {
        'code': 'TEA01',
        'name': 'Green tea',
        'name_en': 'Green tea with mint',
        'name_zh': '綠茶',
        'category_id': 'drinks',
        'menu_ids': ['beverages'],
        'price_minor': 375,
        'media_id': 'photo-1',
        'currency': 'USD',
      });
      await tester.ensureVisible(showOtherNames);
      await tester.tap(showOtherNames);
      await tester.pumpAndSettle();
      final name = find.byKey(const ValueKey('product-name'));
      final code = find.byKey(const ValueKey('product-code'));
      for (final field in [
        name,
        code,
        find.widgetWithText(TextFormField, 'English name'),
        find.widgetWithText(TextFormField, 'Chinese name'),
      ]) {
        expect(tester.widget<TextFormField>(field).controller!.text, isEmpty);
      }
      final price = find.byKey(const ValueKey('product-price'));
      expect(tester.widget<TextFormField>(price).controller!.text, '3.75');
      expect(find.text('Drinks'), findsOneWidget);
      expect(find.byTooltip('Remove photo'), findsOneWidget);
      expect(selectedMenu, findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Green tea with mint'), findsOneWidget);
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
      expect(find.text('Green tea with mint'), findsOneWidget);
      r.operator.value = manager.copyWith(role: 'editor');
      await tester.pumpAndSettle();
      expect(find.text('Green tea with mint'), findsNothing);
      expect(find.text('Add product'), findsNothing);
      r.selectTab(RegisterController.manageTab);
      expect(r.tab.value, isNot(RegisterController.manageTab));
      expect(r.message.value, 'PERMISSION_DENIED');
      await tester.pumpWidget(const SizedBox());
      Get.reset();
    },
    variant: TargetPlatformVariant({TargetPlatform.windows}),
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
              'counts': {'all': 45},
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
      final backToTop = find.byTooltip('Back to top');
      expect(backToTop, findsNothing);
      Future<void> returnToTop() async {
        expect(backToTop.hitTestable(), findsOneWidget);
        await tester.tap(backToTop);
        await tester.pumpAndSettle();
        expect(c.scroll.offset, c.scroll.position.minScrollExtent);
        expect(find.text('Product 0').hitTestable(), findsOneWidget);
        expect(backToTop, findsNothing);
      }

      final countChip = find.text('All products  45');
      final chipTop = tester.getTopLeft(countChip).dy;
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(c.scroll.offset, greaterThan(0));
      expect(countChip.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(countChip).dy, chipTop);
      await returnToTop();
      expect(pages, [1]);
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
      await returnToTop();
      expect(c.products, hasLength(45));
      expect(pages, [1, 2, 2, 3]);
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

  for (final width in [380.0, 1040.0]) {
    testWidgets(
      'product list opens detail, edits a portion and refreshes counts at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 810);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final queries = <Map<String, String>>[], writes = <Json>[];
        final product = <String, dynamic>{
          'id': 'tea',
          'name': 'Tea',
          'name_km': 'Tea',
          'name_en': 'Tea',
          'price_cents': 2,
          'price_minor': 200,
          'is_available': 1,
          'portions': [],
          'modifierGroups': [],
          'revenue_group': 'general',
          'category_id': 'drinks',
        };
        final api = PosApi(
          'https://shop.example',
          client: MockClient((r) async {
            if (r.url.path.endsWith('/catalog')) {
              expectSync(r.url.queryParameters['page_size'], '1');
              return http.Response(
                '{"price_lists":[{"id":"normal","name":"Normal Rate"},{"id":"wholesale","name":"Wholesale"}]}',
                200,
              );
            }
            if (r.url.path.endsWith('/products/tea')) {
              if (r.method == 'PATCH') {
                final body = jsonObject(jsonDecode(r.body));
                writes.add(body);
                if (body['section'] == 'portions') {
                  product['portions'] = body['changes']['portions'];
                } else {
                  product.addAll(jsonObject(body['changes']));
                }
                return http.Response('{"id":"tea"}', 200);
              }
              return http.Response(
                jsonEncode({
                  'revision': 'revision-${writes.length}',
                  'currency': 'USD',
                  'product': product,
                  'categories': [
                    {'id': 'drinks', 'name': 'Drinks', 'is_active': 1},
                  ],
                  'branches': [],
                  'revenue_groups': [
                    {'id': 'general', 'name': 'General', 'enabled': true},
                  ],
                  'menus_enabled': true,
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            queries.add(r.url.queryParameters);
            return http.Response(
              jsonEncode({
                ..._catalogPage(products: [product]),
                'counts': {'all': 31, 'published': 27, 'favorite': 5},
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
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
        await tester.ensureVisible(find.text('Published  27'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Published  27'));
        await tester.pumpAndSettle();
        expect(queries.last['chip'], 'published');
        await tester.tap(find.text('Tea'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Edit product'), findsOneWidget);
        expect(find.text('Overview'), findsOneWidget);
        await tester.tap(find.byTooltip('Edit product'));
        await tester.pumpAndSettle();
        expect(find.byType(width < 600 ? BottomSheet : Dialog), findsOneWidget);
        final showOtherNames = find.descendant(
          of: find.byKey(const ValueKey('-name_km')),
          matching: find.byTooltip('Show other languages'),
        );
        expect(find.text('English name'), findsNothing);
        expect(find.text('Chinese name'), findsNothing);
        await tester.tap(showOtherNames);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('-name_en')),
          'Jasmine tea',
        );
        await tester.enterText(find.byKey(const ValueKey('-name_zh')), '茶');
        final hideOtherNames = find.byTooltip('Hide other languages');
        await tester.ensureVisible(hideOtherNames);
        await tester.tap(hideOtherNames);
        await tester.pumpAndSettle();
        expect(find.text('English name'), findsNothing);
        expect(find.text('Chinese name'), findsNothing);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        final detail = Get.find<ProductDetailController>();
        expect(
          detail.editable,
          isTrue,
          reason: detail.loadError.value ?? detail.editError.value,
        );
        expect(find.byType(width < 600 ? BottomSheet : Dialog), findsNothing);
        expect(writes.single['changes']['name_en'], 'Jasmine tea');
        expect(writes.single['changes']['name_zh'], '茶');
        await tester.ensureVisible(find.text('Portions'));
        await tester.tap(find.text('Portions'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Add portion'));
        await tester.tap(find.text('Add portion'));
        await tester.pumpAndSettle();
        expect(find.byType(width < 600 ? BottomSheet : Dialog), findsOneWidget);
        await tester.enterText(find.byType(TextFormField).first, 'Large cup');
        final priceList = find.widgetWithText(
          DropdownButtonFormField<String>,
          'Price list',
        );
        await tester.ensureVisible(priceList);
        await tester.tap(priceList);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Wholesale').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        expect(writes.last['section'], 'portions');
        expect(writes.last['revision'], 'revision-1');
        expect(writes.last['changes']['portions'][0]['labelKm'], 'Large cup');
        expect(writes.last['changes']['portions'][0]['priceRule'], 'wholesale');
        expect(find.text('Large cup'), findsOneWidget);
        expect(find.text('Wholesale'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(queries.length, 3);
        expect(queries.last['chip'], 'published');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('POS switches save inline and restore their value on conflict', (
    tester,
  ) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final firstSave = Completer<http.Response>();
    final writes = <Json>[];
    final flags = {
      'allow_discount': true,
      'allow_change_price': true,
      'is_open_product': false,
      'allow_free': true,
      'allow_append_quantity': true,
      'is_open_quantity': false,
      'is_open_price': false,
    };
    final api = PosApi(
      'https://shop.example',
      client: MockClient((r) async {
        if (r.method == 'PATCH') {
          writes.add(jsonObject(jsonDecode(r.body)));
          if (writes.length == 1) {
            final response = await firstSave.future;
            flags['allow_discount'] = false;
            return response;
          }
          return http.Response(
            '{"code":"PRODUCT_CHANGED","error":"Reload product"}',
            409,
          );
        }
        return http.Response(
          jsonEncode({
            'product': {'id': 'tea', 'name': 'Tea', 'price_cents': 2, ...flags},
            'revision': 'v${writes.length}',
            'currency': 'USD',
          }),
          200,
        );
      }),
    );
    addTearDown(api.close);
    Get.put(
      ProductDetailController(ManageService(_productRegister(db, api)), 'tea'),
    );
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: const ProductDetail(),
      ),
    );
    await tester.pumpAndSettle();
    final section = find.text('POS options');
    await tester.ensureVisible(section);
    await tester.tap(section);
    await tester.pumpAndSettle();
    final discount = find.widgetWithText(SwitchListTile, 'Allow discount');
    await tester.ensureVisible(discount);
    expect(find.byType(SwitchListTile), findsNWidgets(7));
    expect(find.text('Edit'), findsNothing);
    await tester.tap(discount);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(discount).value, isFalse);
    expect(tester.widget<SwitchListTile>(discount).onChanged, isNull);
    expect(writes.single, {
      'section': 'pos',
      'revision': 'v0',
      'changes': {...flags, 'allow_discount': false},
    });
    firstSave.complete(http.Response('{"id":"tea"}', 200));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(discount).value, isFalse);
    await tester.tap(discount);
    await tester.pumpAndSettle();
    expect(writes.last['revision'], 'v1');
    expect(writes.last['changes']['allow_discount'], isTrue);
    expect(tester.widget<SwitchListTile>(discount).value, isFalse);
    expect(tester.widget<SwitchListTile>(discount).onChanged, isNull);
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'printer switches save routing inline and protect independent assignments',
    (tester) async {
      tester.view.physicalSize = const Size(390, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final writes = <Json>[];
      var kitchen = <String>[],
          labels = ['sticker'],
          stations = ['Bar', 'Grill'];
      var revision = 0, readOnly = false;
      Completer<http.Response>? failure;
      final api = PosApi(
        'https://shop.example',
        client: MockClient((request) async {
          if (request.method == 'PATCH') {
            final body = jsonObjectFromString(request.body);
            writes.add(body);
            if (failure != null) return failure.future;
            final changes = jsonObject(body['changes']);
            kitchen = List<String>.from(changes['kitchen_ids']);
            labels = List<String>.from(changes['label_ids']);
            revision++;
            return http.Response('{"id":"tea"}', 200);
          }
          return http.Response(
            jsonEncode({
              'product': {
                'id': 'tea',
                'name': 'Tea',
                'price_cents': 2,
                'allow_send_to_kitchen': kitchen.isEmpty ? 0 : 1,
              },
              'revision': 'v$revision',
              'read_only': readOnly,
              'currency': 'USD',
              'printers': [
                for (final station in stations)
                  {
                    'id': station,
                    'name': station,
                    'printer_type': 'KOT Printer',
                    'selected': kitchen.contains(station) ? 1 : 0,
                  },
                for (final id in ['sticker', 'packing'])
                  {
                    'id': id,
                    'name': id,
                    'printer_type': 'Label Printer',
                    'selected': labels.contains(id) ? 1 : 0,
                  },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final c = Get.put(
        ProductDetailController(
          ManageService(_productRegister(db, api)),
          'tea',
        ),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: const ProductDetail(),
        ),
      );
      await tester.pumpAndSettle();
      final heading = find.text('Printer routing');
      expect(c.loadError.value, isNull);
      await tester.scrollUntilVisible(
        heading,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(heading);
      await tester.tap(heading);
      await tester.pumpAndSettle();
      Finder tile(String title) => find.widgetWithText(SwitchListTile, title);
      SwitchListTile control(String title) =>
          tester.widget<SwitchListTile>(tile(title));
      Future<void> toggle(String title) async {
        await tester.ensureVisible(tile(title));
        await tester.tap(tile(title));
        await tester.pumpAndSettle();
      }

      const master = 'Send to kitchen';
      expect(find.text('Edit'), findsNothing);
      expect(find.byType(SwitchListTile), findsNWidgets(5));
      expect(control('sticker').value, isTrue);
      await toggle(master);
      expect(
        find.text('Choose a kitchen printer below to turn on printing.'),
        findsOneWidget,
      );
      expect(writes, isEmpty);
      await toggle('Grill');
      expect(writes.single, {
        'section': 'printers',
        'revision': 'v0',
        'changes': {
          'allow_send_to_kitchen': true,
          'kitchen_ids': ['Grill'],
          'label_ids': ['sticker'],
        },
      });
      expect(kitchen, ['Grill']);
      expect(labels, ['sticker']);
      expect(find.byType(Dialog), findsNothing);
      await toggle('Bar');
      expect(kitchen, unorderedEquals(['Grill', 'Bar']));
      await toggle('packing');
      await toggle('Grill');
      expect(kitchen, ['Bar']);
      await toggle('Bar');
      expect(control(master).value, isFalse);
      expect(labels, ['sticker', 'packing']);
      await toggle('Grill');
      expect(control(master).value, isTrue);
      await toggle(master);
      expect(kitchen, isEmpty);
      expect(writes.last['changes']['allow_send_to_kitchen'], isFalse);
      expect(labels, ['sticker', 'packing']);
      stations = ['Bar'];
      await c.reload();
      await tester.pumpAndSettle();
      await toggle(master);
      expect(kitchen, ['Bar']);
      failure = Completer<http.Response>();
      await tester.ensureVisible(tile('sticker'));
      await tester.tap(tile('sticker'));
      await tester.pump();
      expect(control('sticker').value, isFalse);
      expect(control(master).onChanged, isNull);
      failure.complete(
        http.Response(
          '{"error":"Reload product","code":"PRODUCT_CHANGED"}',
          409,
        ),
      );
      await tester.pumpAndSettle();
      expect(control('sticker').value, isTrue);
      expect(control('Bar').value, isTrue);
      expect(control('packing').onChanged, isNull);
      expect(find.byType(SnackBar), findsOneWidget);
      stations = [];
      kitchen = [];
      await c.reload();
      await tester.pumpAndSettle();
      expect(control(master).onChanged, isNull);
      expect(control('packing').onChanged, isNotNull);
      expect(find.text('No kitchen printers configured'), findsOneWidget);
      readOnly = true;
      await c.reload();
      await tester.pumpAndSettle();
      expect(control('packing').onChanged, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'product menus browse groups, debounce search and unassign one menu',
    (tester) async {
      tester.view.physicalSize = const Size(420, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final assigned = {'drinks'};
      final writes = <Json>[];
      final api = PosApi(
        'https://shop.example',
        client: MockClient((request) async {
          if (request.method == 'PATCH') {
            final body = jsonObject(jsonDecode(request.body));
            writes.add(body);
            final changes = jsonObject(body['changes']);
            if (changes['remove_id'] case final String id) {
              assigned.remove(id);
            } else {
              assigned.addAll((changes['ids'] as List).cast<String>());
            }
            return http.Response('{"id":"tea"}', 200);
          }
          return http.Response(
            jsonEncode({
              'product': {
                'id': 'tea',
                'slug': 'tea-uuid',
                'name': 'Tea',
                'price_cents': 2,
                'created_at': '2026-11-07 22:15:00',
                'updated_at': '2026-11-07T22:15:00.428Z',
              },
              'revision': 'v${writes.length}',
              'currency': 'USD',
              'menus_enabled': true,
              'menus': [
                for (final (id, parent, name) in [
                  ('main', null, 'Main menu'),
                  ('food', 'main', 'Food'),
                  ('starters', 'food', 'Starters'),
                  ('salads', 'starters', 'Salads'),
                  ('drinks', 'main', 'Drinks'),
                ])
                  {
                    'id': id,
                    'parent_id': parent,
                    'name': name,
                    'selected': assigned.contains(id),
                  },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final register = _productRegister(db, api);
      register.snapshot.value = {
        'context': {
          'business': {'timezone': 'Asia/Bangkok'},
        },
      };
      Get.put(ProductDetailController(ManageService(register), 'tea'));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: const ProductDetail(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Additional information'));
      await tester.pumpAndSettle();
      expect(find.text('URL name'), findsNothing);
      expect(find.text('Product ID'), findsNothing);
      expect(find.text('tea-uuid'), findsNothing);
      final local = MaterialLocalizations.of(
        tester.element(find.byType(ProductDetail)),
      );
      final date = local.formatShortDate(DateTime(2026, 11, 8));
      final time = local.formatTimeOfDay(const TimeOfDay(hour: 5, minute: 15));
      expect(find.text('$date · $time'), findsNWidgets(2));

      await tester.tap(find.text('POS menus'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Assign menu'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text('Main menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Starters'));
      await tester.pumpAndSettle();
      expect(find.text('Salads'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'drinks');
      await tester.pump(const Duration(milliseconds: 699));
      expect(find.text('Salads'), findsOneWidget);
      expect(find.text('Drinks'), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('Drinks'), findsOneWidget);
      expect(find.text('Salads'), findsNothing);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Assign menu'));
      await tester.pumpAndSettle();
      expect(writes.single['changes'], {
        'ids': ['drinks', 'food'],
      });
      expect(find.text('Main menu › Food'), findsOneWidget);
      await tester.tap(find.byTooltip('Unassign Main menu › Food'));
      await tester.pumpAndSettle();
      expect(writes.last['changes'], {'remove_id': 'food'});
      expect(writes.last['revision'], 'v1');
      expect(find.text('Main menu › Food'), findsNothing);
      expect(find.text('Main menu › Drinks'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('saved local bill lines prevent product deletion before sync', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.holdBill(
      id: 'held',
      profileId: 'p',
      payload: {
        'lines': [
          {
            'product': {'id': 'tea'},
          },
        ],
        'voided_lines': [
          {'product_id': 'coffee'},
        ],
      },
    );
    expect(await db.hasLocalProductTransactions('tea'), isTrue);
    expect(await db.hasLocalProductTransactions('coffee'), isTrue);
    expect(await db.hasLocalProductTransactions('cake'), isFalse);
  });

  testWidgets(
    'overflow deletion offers unpublish only after a transaction conflict',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final writes = <String>[];
      var published = true;
      final api = PosApi(
        'https://shop.example',
        client: MockClient((request) async {
          if (request.method == 'DELETE') {
            writes.add('delete');
            return http.Response(
              '{"code":"PRODUCT_IN_USE","error":"Used in transactions"}',
              409,
            );
          }
          if (request.method == 'PATCH') {
            writes.add(
              jsonObject(jsonDecode(request.body))['section'] as String,
            );
            published = false;
            return http.Response('{"id":"tea"}', 200);
          }
          return http.Response(
            jsonEncode({
              'product': {
                'id': 'tea',
                'name': 'Tea',
                'price_cents': 2,
                'is_available': published,
              },
              'revision': 'v0',
              'currency': 'USD',
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final register = _productRegister(db, api);
      Get.put(ProductDetailController(ManageService(register), 'tea'));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: const ProductDetail(),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> attemptDelete() async {
        await tester.tap(find.byTooltip('Product actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete product'));
        await tester.pumpAndSettle();
        expect(writes.where((method) => method == 'unpublish'), isEmpty);
        await tester.runAsync(() async {
          await tester.tap(find.widgetWithText(FilledButton, 'Delete product'));
          await db.hasLocalProductTransactions('tea');
        });
        await tester.pumpAndSettle();
        expect(find.text('Product cannot be deleted'), findsOneWidget);
      }

      await attemptDelete();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(writes, ['delete']);
      expect(find.text('Published'), findsOneWidget);
      await attemptDelete();
      await tester.tap(find.widgetWithText(FilledButton, 'Unpublish'));
      await tester.pumpAndSettle();
      expect(writes, ['delete', 'delete', 'unpublish']);
      expect(find.text('Unpublished'), findsOneWidget);
      expect(register.menuReloads, 1);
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
        final name = request.url.queryParameters['q'] == 'tea' ? 'Tea' : 'Coffee';
        return http.Response(
          jsonEncode(
            _catalogPage(products: [
              {'id': name, 'name': name, 'price_minor': 100},
            ]),
          ),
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
    expect(queries, hasLength(1));
    expect(queries.single['sort'], 'newest');
    await tester.tap(find.byTooltip('manage_search_products'.tr));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 't');
    await tester.pump(const Duration(milliseconds: 600));
    expect(queries, hasLength(1));
    expect(find.text('Coffee'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'tea');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 699));
    expect(queries, hasLength(1));
    expect(find.text('Coffee'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(queries, hasLength(2));
    expect(queries.last['q'], 'tea');
    expect(queries.last['page'], '1');
    expect(find.text('Tea'), findsOneWidget);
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
          final page = _catalogPage(categories: const [
            {'id': 'drinks', 'name': 'Drinks'},
            {'id': 'food', 'name': 'Food'},
            {'id': 'sides', 'name': 'Sides', 'parent_id': 'food'},
            {'id': 'salads', 'name': 'Salads', 'parent_id': 'sides'},
          ]);
          return http.Response(jsonEncode(page), 200);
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
      expect(find.byType(ProductCatalogSidebar), findsNothing);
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
      final filterButton = find.byTooltip('Filter products');
      expect(
        find.descendant(
          of: filterButton,
          matching: find.byIcon(Icons.tune_rounded),
        ),
        findsOneWidget,
      );
      await tester.tap(filterButton);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      final beforeApply = queries.length;
      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Drinks'));
      await tester.pumpAndSettle();
      Future<void> selectChip(String label) async {
        final chip = find.widgetWithText(ChoiceChip, label);
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
      }

      await selectChip('General');
      await selectChip('Unavailable');
      await selectChip('Open product');
      await selectChip('Featured only');
      await selectChip('Disabled');
      expect(queries, hasLength(beforeApply));
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(queries.last, containsPair('category_id', 'drinks'));
      expect(queries.last, containsPair('revenue_group', 'general'));
      expect(queries.last, containsPair('is_available', '0'));
      expect(queries.last, containsPair('is_open_product', '1'));
      expect(queries.last, containsPair('is_featured', '1'));
      expect(queries.last, containsPair('allow_send_to_kitchen', '0'));
      expect(queries.last, containsPair('sort', 'price_asc'));
      expect(queries.last['page'], '1');
      expect(c.filters.value.count, 6);
      expect(find.text('No matching products'), findsOneWidget);
      await tester.tap(find.byTooltip('Filter products'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(
        c.filters.value.count,
        6,
        reason: 'Closing discards draft changes',
      );
      tester.view.physicalSize = const Size(1100, 820);
      await tester.pumpAndSettle();
      final sidebar = find.byType(ProductCatalogSidebar);
      Finder category(String name) => find.descendant(
        of: sidebar,
        matching: find.widgetWithText(ListTile, name),
      );
      expect(
        tester.getTopRight(sidebar).dx,
        lessThan(tester.getCenter(find.text('No matching products')).dx),
      );
      expect(tester.widget<ListTile>(category('Drinks')).selected, isTrue);
      final beforeBrowse = queries.length;
      await tester.tap(
        find.descendant(of: category('Food'), matching: find.byTooltip('Expand')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: category('Sides'), matching: find.byTooltip('Expand')),
      );
      await tester.pumpAndSettle();
      expect(queries.length, beforeBrowse);
      await tester.tap(category('Salads'));
      await tester.pumpAndSettle();
      expect(queries.last, containsPair('category_id', 'salads'));
      expect(queries.last, containsPair('revenue_group', 'general'));
      expect(queries.last, containsPair('is_available', '0'));
      expect(queries.last, containsPair('sort', 'price_asc'));
      expect(queries.last, containsPair('page', '1'));
      await tester.tap(category('All categories'));
      await tester.pumpAndSettle();
      expect(queries.last.containsKey('category_id'), isFalse);
      expect(c.filters.value.count, 5);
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
      expect(queries.last.containsKey('is_open_product'), false);
      expect(queries.last.containsKey('is_featured'), false);
      expect(queries.last.containsKey('allow_send_to_kitchen'), false);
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
      await tester.tap(find.byTooltip('Scan product code'));
      await tester.pumpAndSettle();
      final readerDialog = find.byType(AlertDialog);
      expect(readerDialog, findsOneWidget);
      await tester.enterText(
        find.descendant(of: readerDialog, matching: find.byType(TextFormField)),
        '012345678905',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final codeField = find.byKey(const ValueKey('product-code'));
      expect(
        tester.widget<TextFormField>(codeField).controller!.text,
        '012345678905',
      );
      await tester.enterText(codeField, '');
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
    variant: TargetPlatformVariant({TargetPlatform.windows}),
  );
}
