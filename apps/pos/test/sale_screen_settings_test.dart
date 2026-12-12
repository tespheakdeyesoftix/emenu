import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_screen_settings.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/sell_view.dart';
import 'package:emenu_pos/features/sales/sale/widgets/catalog_folder_card.dart';
import 'package:emenu_pos/features/sales/sale/widgets/catalog_product_grid.dart';
import 'package:emenu_pos/features/sales/sale/widgets/catalog_top_menu.dart';
import 'package:emenu_pos/features/sales/sale/widgets/catalog_tree.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_item_row.dart';
import 'package:emenu_pos/features/sales/sale/widgets/product_card.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_cart.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_screen_setting_dialog_widget.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/sale_screen.dart';

import 'support/receipt_register_fixture.dart';

import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/shared/loading_dialog_widget.dart';
import 'package:emenu_pos/shared/network_cached_image_widget.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

SaleCatalogSorting sortProductsBy(SaleProductSort field) => SaleCatalogSorting(
  products: [(field: field, direction: SaleSortDirection.ascending)],
);

Json catalogSnapshot({String mode = 'menu'}) => {
  'context': {
    'profile': {
      'id': 'counter',
      'name': 'Counter',
      'config': {
        'table_mode': 'disabled',
        // No operating session: catalog/settings tests do not load history.
        'cashier_shift_enabled': true,
        'tax_mode': 'disabled',
        'catalog_mode': mode,
        'default_menu_id': mode == 'menu' ? 'root' : null,
      },
    },
    'business': {
      'currency': 'USD',
      'secondary_exchange_rate': '4000',
      'timezone': 'Asia/Phnom_Penh',
    },
  },
  'catalog': {
    'mode': mode,
    'nodes': [
      {'id': 'root', 'parent_id': null, 'name': 'Food'},
      {'id': 'drinks', 'parent_id': 'root', 'name': 'Drinks'},
      {'id': 'hot', 'parent_id': 'drinks', 'name': 'Hot drinks'},
      {'id': 'cakes', 'parent_id': 'root', 'name': 'Cakes'},
    ],
    'products': [
      {
        'id': 'bread',
        'name': 'Bread',
        'code': 'B1',
        'price_minor': 100,
        'menu_ids': ['root'],
        'category_id': 'root',
      },
      {
        'id': 'tea',
        'name': 'Tea',
        'code': 'T1',
        'price_minor': 150,
        'menu_ids': ['drinks'],
        'category_id': 'drinks',
      },
      {
        'id': 'coffee',
        'name': 'Coffee',
        'code': 'C1',
        'price_minor': 200,
        'menu_ids': ['hot'],
        'category_id': 'hot',
      },
      {
        'id': 'cake',
        'name': 'Cake',
        'code': 'K1',
        'price_minor': 300,
        'menu_ids': ['cakes', 'root'],
        'category_id': 'cakes',
      },
    ],
  },
  'tables': [],
  'customers': [],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz.initializeTimeZones);
  late RegisterDatabase database;
  late RegisterController register;
  late SaleController controller;
  late SaleService service;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    database = RegisterDatabase(NativeDatabase.memory());
    register = RegisterController(database)..snapshot.value = catalogSnapshot();
    register.operator.value = const RegisterOperator(
      id: 'owner',
      email: 'owner@example.test',
      displayName: 'Owner',
      role: 'owner',
      failedPins: 0,
      accessRevoked: false,
    );
    SaleBinding(register).dependencies();
    controller = Get.find<SaleController>();
    service = register.sales;
  });

  tearDown(() async {
    await Get.delete<SaleController>(force: true);
    Get.reset();
    await database.close();
  });

  Finder settingsField(String key) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(TextFormField),
  );

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(1440, 900),
    Widget? body,
    String language = 'en',
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        locale: Locale(language),
        translations: PosTranslations(),
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home:
            body ??
            SaleScreen(
              layout: (body, {search, trailing}) => Scaffold(
                appBar: AppBar(actions: [?trailing]),
                body: Column(
                  children: [
                    if (search != null)
                      Padding(padding: const EdgeInsets.all(12), child: search),
                    Expanded(child: body),
                  ],
                ),
              ),
            ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final mode in ['menu', 'category']) {
    test('$mode navigation shows subtree products and child folders', () {
      register.snapshot.value = catalogSnapshot(mode: mode);
      controller.openSection(null);
      expect(controller.visibleProducts.map((product) => product['id']), [
        'bread',
        'tea',
        'coffee',
        'cake',
      ]);
      controller.openSection('root');
      expect(controller.visibleFolders.map((node) => node['id']), [
        'drinks',
        'cakes',
      ]);
      expect(controller.visibleProducts.map((product) => product['id']), [
        'bread',
        'tea',
        'coffee',
        'cake',
      ]);
      controller.openSection('hot');
      expect(controller.sectionPath.map((node) => node['id']), [
        if (mode == 'category') 'root',
        'drinks',
        'hot',
      ]);
      expect(controller.visibleProducts.single['id'], 'coffee');
      controller.goUp();
      expect(controller.section.value, 'drinks');
      expect(controller.visibleProducts.map((product) => product['id']), [
        'tea',
        'coffee',
      ]);
    });
  }

  testWidgets('catalog reveals 50 products at a time and resets in a folder', (
    tester,
  ) async {
    final snapshot = catalogSnapshot();
    final catalog = snapshot['catalog'] as Json;
    catalog['products'] = [
      for (var index = 0; index < 105; index++)
        {
          'id': 'item-$index',
          'name': 'Item $index',
          'price_minor': 100,
          'menu_ids': [index < 100 ? 'hot' : 'cakes'],
        },
    ];
    register.snapshot.value = snapshot;
    await mount(
      tester,
      size: const Size(900, 650),
      body: const Scaffold(body: CatalogProductGrid()),
    );
    final grid = find.byKey(const ValueKey('catalog-product-grid'));
    ScrollPosition position() =>
        tester.widget<CustomScrollView>(grid).controller!.position;
    int productCount() => tester
        .widget<SliverGrid>(find.byType(SliverGrid).last)
        .delegate
        .estimatedChildCount!;
    Future<void> scrollToEnd() async {
      position().jumpTo(position().maxScrollExtent);
      await tester.pumpAndSettle();
    }

    expect(
      find.byKey(const ValueKey('catalog-product-item-0')),
      findsOneWidget,
    );
    expect(productCount(), 50);
    final backToTop = find.byTooltip('Back to top');
    expect(backToTop, findsNothing);
    await scrollToEnd();
    expect(productCount(), 100);
    await scrollToEnd();
    expect(productCount(), 105);
    await tester.tap(backToTop);
    await tester.pumpAndSettle();
    expect(position().pixels, position().minScrollExtent);
    expect(productCount(), 105);
    expect(backToTop, findsNothing);
    await scrollToEnd();

    controller.openSection('drinks');
    await tester.pumpAndSettle();
    expect(position().pixels, 0);
    expect(backToTop, findsNothing);
    final childFolder = find.byKey(const ValueKey('catalog-folder-hot'));
    final firstProduct = find.byKey(const ValueKey('catalog-product-item-0'));
    expect(
      tester.getBottomLeft(childFolder).dy,
      lessThan(tester.getTopLeft(firstProduct).dy),
    );
    expect(productCount(), 50);
    await scrollToEnd();
    expect(productCount(), 100);
    await scrollToEnd();
    expect(productCount(), 100);

    controller.search.text = 'missing product';
    controller.searchChanged(controller.search.text);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.tap(find.text('Show all products'));
    await tester.pumpAndSettle();
    expect(controller.search.text, isEmpty);
    expect(controller.section.value, controller.defaultSection);
    expect(find.text('Show all products'), findsNothing);
    expect(productCount(), 50);
    await scrollToEnd();
    await scrollToEnd();
    expect(productCount(), 105);
  });

  testWidgets('product card layout changes and keeps the card tappable', (
    tester,
  ) async {
    controller.openSection('drinks');
    await mount(tester, scale: 1.4);
    final card = find.byKey(const ValueKey('catalog-product-tea'));
    final image = find.descendant(
      of: card,
      matching: find.byType(NetworkCachedImageWidget),
    );
    final name = find.descendant(of: card, matching: find.text('Tea'));
    expect(tester.getRect(image).bottom, lessThan(tester.getRect(name).top));

    await tester.tap(find.byTooltip('Image left'));
    await tester.pumpAndSettle();
    expect(tester.getRect(image).right, lessThan(tester.getRect(name).left));
    expect(controller.section.value, 'drinks');

    tester.view.physicalSize = const Size(390, 820);
    await tester.pumpAndSettle();
    expect(tester.getRect(image).right, lessThan(tester.getRect(name).left));
    expect(tester.takeException(), isNull);

    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(service.cart.single.product['id'], 'tea');

    await tester.tap(find.byTooltip('Image top'));
    await tester.pumpAndSettle();
    expect(tester.getRect(image).bottom, lessThan(tester.getRect(name).top));
  });

  Json multipleMenus() {
    final snapshot = catalogSnapshot();
    final catalog = snapshot['catalog'] as Json;
    catalog['nodes'] = <Json>[
      ...jsonRows(catalog['nodes']),
      {'id': 'other', 'parent_id': null, 'name': 'Other menu'},
      {'id': 'other-child', 'parent_id': 'other', 'name': 'Other submenu'},
    ];
    (catalog['products'] as List).add({
      'id': 'other-product',
      'name': 'Other product',
      'code': 'OTHER',
      'price_minor': 500,
      'menu_ids': ['other-child'],
    });
    return snapshot;
  }

  test('cached menus, search and scanning stay within the default menu', () {
    register.snapshot.value = multipleMenus();
    expect(service.catalogNodes.map((node) => node['id']), [
      'root',
      'drinks',
      'hot',
      'cakes',
    ]);
    controller.openSection(null);
    expect(controller.section.value, 'root');
    expect(controller.canGoUp, isFalse);
    expect(controller.sectionPath, isEmpty);
    expect(
      controller.catalogNavigation.navigationRoots.map((node) => node['id']),
      ['drinks', 'cakes'],
    );
    final rows = controller.catalogNavigation.treeRows({'drinks'});
    expect(rows.map((row) => (row.node['id'], row.depth)), [
      ('drinks', 0),
      ('hot', 1),
      ('cakes', 0),
    ]);
    controller.goUp();
    controller.openSection('other');
    expect(controller.section.value, 'root');
    expect(service.filterProducts(term: 'other'), isEmpty);
    expect(service.productByCode('OTHER'), isNull);

    controller.openSection('hot');
    final changed = multipleMenus();
    ((changed['context'] as Json)['profile']
            as Json)['config']['default_menu_id'] =
        'other';
    register.snapshot.value = changed;
    expect(controller.section.value, 'other');
    expect(service.catalogNodes.map((node) => node['id']), [
      'other',
      'other-child',
    ]);
    expect(service.products.single['id'], 'other-product');
    expect(service.productByCode('C1'), isNull);
  });

  test('cached catalog uses sale and active flags for browse, favorites and scanning', () {
    final snapshot = catalogSnapshot();
    final products = snapshot['catalog']['products'] as List<Json>;
    products[0].addAll(<String, Object>{
      'allow_sale': 1,
      'is_active': true,
      'is_available': false,
    });
    products[1].addAll(<String, Object>{'allow_sale': false, 'is_active': 1});
    products[2].addAll(<String, Object>{'allow_sale': true, 'is_active': 0});
    register.snapshot.value = snapshot;
    service.favoriteProductIds.addAll(['bread', 'tea', 'coffee', 'cake']);

    expect(service.products.map((product) => product['id']), ['bread', 'cake']);
    expect(service.filterProducts(term: '', section: 'drinks'), isEmpty);
    expect(service.filterProducts(term: 'tea'), isEmpty);
    expect(
      service
          .filterProducts(term: '', favoritesOnly: true)
          .map((product) => product['id']),
      ['bread', 'cake'],
    );
    expect(service.productByCode('B1')?['id'], 'bread');
    expect(service.productByCode('T1'), isNull);
    expect(service.productByCode('C1'), isNull);
  });

  for (final id in [null, 'missing']) {
    test('an unavailable default menu never displays all menus ($id)', () {
      final changed = multipleMenus();
      ((changed['context'] as Json)['profile']
              as Json)['config']['default_menu_id'] =
          id;
      register.snapshot.value = changed;
      controller.openSection(null);
      expect(service.catalogNodes, isEmpty);
      expect(service.products, isEmpty);
      expect(controller.visibleFolders, isEmpty);
      expect(controller.visibleProducts, isEmpty);
      expect(
        service.catalogMenuIssue,
        id == null ? 'DEFAULT_MENU_REQUIRED' : 'DEFAULT_MENU_UNAVAILABLE',
      );
    });
  }

  for (final layout in SaleScreenLayout.values) {
    testWidgets('${layout.key} cannot navigate above the default menu', (
      tester,
    ) async {
      register.snapshot.value = multipleMenus();
      service.screenSettings.value = SaleScreenSettings(layout: layout);
      await mount(tester);
      expect(find.text('Other menu'), findsNothing);
      expect(find.text('Other submenu'), findsNothing);
      expect(find.text('Catalog'), findsWidgets);
      expect(find.text('Food'), findsNothing);
      controller.openSection('drinks');
      await tester.pumpAndSettle();
      expect(controller.sectionPath.map((node) => node['id']), ['drinks']);
      await tester.tap(find.byTooltip('Up one folder'));
      await tester.pumpAndSettle();
      expect(controller.section.value, 'root');
      controller.openSection('hot');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Catalog').first);
      await tester.pumpAndSettle();
      expect(controller.section.value, 'root');
      expect(controller.canGoUp, isFalse);
      expect(find.byKey(const ValueKey('catalog-folder-root')), findsNothing);
      expect(find.byKey(const ValueKey('catalog-folder-other')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('global search and code scanning preserve the opened folder', (
    tester,
  ) async {
    controller.openSection('cakes');
    controller.searchChanged('coffee');
    await tester.pump(const Duration(milliseconds: 700));
    expect(controller.visibleFolders, isEmpty);
    expect(controller.visibleProducts.single['id'], 'coffee');
    controller.clearSearch();
    expect(controller.section.value, 'cakes');
    expect(controller.visibleProducts.single['id'], 'cake');
    expect(controller.searchSubmitted('C1')?['id'], 'coffee');
    expect(controller.section.value, 'cakes');
  });

  test(
    'catalog updates reset removed folders and keep orphan roots visible',
    () {
      controller.openSection('hot');
      final snapshot = catalogSnapshot();
      final catalog = snapshot['catalog'] as Json;
      catalog['nodes'] = [
        {'id': 'root', 'name': 'Food', 'parent_id': 'outside-scope'},
      ];
      register.snapshot.value = snapshot;
      expect(controller.section.value, 'root');
      expect(
        controller.catalogNavigation.childrenOf(null).single['id'],
        'root',
      );
      expect(controller.expandedSections, isNot(contains('hot')));
    },
  );

  testWidgets(
    'changing product language updates the catalog and existing cart line',
    (tester) async {
      final snapshot = catalogSnapshot();
      final bread = snapshot['catalog']['products'][0] as Json;
      bread['name_en'] = 'Bread roll';
      bread['name_km'] = 'នំប៉័ង';
      register.snapshot.value = snapshot;
      service.add(CartLine(bread));
      await mount(tester);
      for (final (language, name) in [
        (SaleProductLanguage.km, 'នំប៉័ង'),
        (SaleProductLanguage.en, 'Bread roll'),
      ]) {
        service.screenSettings.value = SaleScreenSettings(
          productLanguage: language,
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('catalog-product-bread')),
            matching: find.textContaining(name),
          ),
          findsOneWidget,
        );
        expect(find.text('B1 · $name'), findsWidgets);
      }
    },
  );

  test('products assigned to several menus render once', () {
    final snapshot = catalogSnapshot();
    final catalog = snapshot['catalog'] as Json;
    final products = catalog['products'] as List;
    products.add(products.last);
    register.snapshot.value = snapshot;
    expect(
      controller.visibleProducts.where((row) => row['id'] == 'cake'),
      hasLength(1),
    );
  });

  test(
    'catalog sorting uses display labels, natural codes and stable group ties',
    () {
      final snapshot = catalogSnapshot();
      final rows = jsonRows(snapshot['catalog']['products']);
      final codes = ['P10', 'p2', '', 'P1'];
      for (final (i, row) in rows.indexed) {
        row['code'] = codes[i];
      }
      rows.first['name_en'] = 'Zebra';
      snapshot['catalog']['products'] = rows;
      register.snapshot.value = snapshot;
      final expected = {
        SaleProductSort.sortOrder: ['bread', 'tea', 'coffee', 'cake'],
        SaleProductSort.catalogGroup: ['cake', 'tea', 'bread', 'coffee'],
        SaleProductSort.productCode: ['cake', 'tea', 'bread', 'coffee'],
        SaleProductSort.productName: ['cake', 'coffee', 'tea', 'bread'],
      };
      for (final entry in expected.entries) {
        service.screenSettings.value = SaleScreenSettings(
          sorting: sortProductsBy(entry.key),
          productLanguage: SaleProductLanguage.en,
        );
        expect(
          controller.visibleProducts.map((p) => p['id']),
          entry.value,
          reason: entry.key.name,
        );
      }
      controller.openSection('drinks');
      expect(controller.visibleProducts.map((p) => p['id']), ['coffee', 'tea']);
      expect(rows.map((p) => p['id']), expected[SaleProductSort.sortOrder]);
      expect(
        SaleScreenSettings.fromJson({'product_sort': 'unknown'})
            .sorting
            .products,
        SaleCatalogSorting.defaultProducts,
      );
      expect(
        SaleScreenSettings.fromJson({'product_sort': 'menu'}).sorting.products,
        sortProductsBy(SaleProductSort.catalogGroup).products,
      );
    },
  );

  test('product sorting applies the catalog group and breaks ties in rule priority order', () {
    final snapshot = catalogSnapshot(mode: 'category');
    final rows = jsonRows(snapshot['catalog']['products']).toList();
    snapshot['catalog']['nodes'] = [
      {'id': 'a', 'name': 'A'},
      {'id': 'b', 'name': 'B'},
    ];
    for (final (index, row) in rows.indexed) {
      row['category_id'] = index == 3 ? 'b' : 'a';
      row['sort_order'] = [2, 2, 1, 10][index];
      row['code'] = ['P2', 'P10', 'P2', 'P100'][index];
    }
    rows.add({...rows.first, 'id': 'apple', 'name': 'Apple'});
    snapshot['catalog']['products'] = rows;
    register.snapshot.value = snapshot;
    controller.openSection(null);
    service.screenSettings.value = const SaleScreenSettings(
      sorting: SaleCatalogSorting(
        products: [
          (
            field: SaleProductSort.catalogGroup,
            direction: SaleSortDirection.descending,
          ),
          (
            field: SaleProductSort.sortOrder,
            direction: SaleSortDirection.descending,
          ),
          (
            field: SaleProductSort.productCode,
            direction: SaleSortDirection.descending,
          ),
          (
            field: SaleProductSort.productName,
            direction: SaleSortDirection.ascending,
          ),
        ],
      ),
      productLanguage: SaleProductLanguage.en,
    );
    expect(controller.visibleProducts.map((p) => p['id']), [
      'cake',
      'tea',
      'apple',
      'bread',
      'coffee',
    ]);
  });

  for (final mode in ['menu', 'category']) {
    testWidgets(
      '$mode catalog sorts product cards by group name or group sort order',
      (tester) async {
        final snapshot = catalogSnapshot(mode: mode);
        final catalog = snapshot['catalog'] as Json;
        // A common parent must not hide the more specific menu assignments.
        // Separate categories/menus can also have the same display name.
        catalog['nodes'] = [
          {'id': 'root', 'name': 'All products'},
          {
            'id': 'group-a',
            'parent_id': 'root',
            'name': 'Drinks',
            'sort_order': 20,
          },
          {
            'id': 'group-b',
            'parent_id': 'root',
            'name': 'Drinks',
            'sort_order': 10,
          },
        ];
        final rows = jsonRows(catalog['products']);
        for (final (index, row) in rows.indexed) {
          final group = index.isEven ? 'group-a' : 'group-b';
          row['category_id'] = group;
          row['category_name'] = 'Drinks';
          row['menu_ids'] = ['root', group];
          row['menu_labels'] = [
            {'id': 'root', 'name': 'All products', 'ancestor_ids': []},
            {
              'id': group,
              'name': 'Drinks',
              'ancestor_ids': ['root'],
            },
          ];
        }
        catalog['products'] = rows;
        register.snapshot.value = snapshot;
        await mount(tester, body: const Scaffold(body: CatalogProductGrid()));
        List<String> cardIds() => tester
            .widgetList<ProductCard>(find.byType(ProductCard))
            .map((card) => (card.key! as ValueKey<String>).value)
            .toList();
        expect(cardIds(), [
          'catalog-product-bread',
          'catalog-product-tea',
          'catalog-product-coffee',
          'catalog-product-cake',
        ]);
        Future<void> saveProductSort(
          String label, {
          bool thenByName = false,
        }) async {
          Get.dialog<void>(
            SaleScreenSettingDialogWidget(
              initialSettings: service.screenSettings.value,
              catalogMode: mode,
              save: service.saveScreenSettings,
              message: register.message,
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Product sorting'));
          await tester.pumpAndSettle();
          final selector = find.byType(DropdownButtonFormField<SaleProductSort>);
          await tester.ensureVisible(selector);
          await tester.tap(selector);
          await tester.pumpAndSettle();
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
          if (thenByName) {
            final addRule = find.widgetWithText(OutlinedButton, 'Add sort rule');
            await tester.ensureVisible(addRule);
            await tester.tap(addRule);
            await tester.pumpAndSettle();
            await tester.ensureVisible(selector.last);
            await tester.tap(selector.last);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Product name').last);
            await tester.pumpAndSettle();
          }
          await tester.tap(find.widgetWithText(FilledButton, 'Save'));
          await tester.pumpAndSettle();
        }

        final group = mode == 'menu' ? 'Menu' : 'Category';
        await saveProductSort(group);
        expect(cardIds(), [
          'catalog-product-bread',
          'catalog-product-coffee',
          'catalog-product-tea',
          'catalog-product-cake',
        ]);
        await saveProductSort('$group sort order', thenByName: true);
        expect(cardIds(), [
          'catalog-product-cake',
          'catalog-product-tea',
          'catalog-product-bread',
          'catalog-product-coffee',
        ]);
        expect(
          SaleScreenSettings.fromJson(
            await database.readUiPreferences(),
          ).sorting.products.map((rule) => rule.field),
          [SaleProductSort.catalogGroupSortOrder, SaleProductSort.productName],
        );

        // Equal or missing folder orders must still keep each group together.
        for (final order in [10, null]) {
          register.snapshot.value = {
            ...snapshot,
            'catalog': {
              ...catalog,
              'nodes': [
                for (final node in jsonRows(catalog['nodes']))
                  if (node['id'] == 'root')
                    node
                  else
                    {...node, 'sort_order': order},
              ],
            },
          };
          await tester.pumpAndSettle();
          expect(cardIds(), [
            'catalog-product-bread',
            'catalog-product-coffee',
            'catalog-product-cake',
            'catalog-product-tea',
          ]);
        }
        expect(service.cart, isEmpty);
        expect(rows.map((row) => row['id']), [
          'bread',
          'tea',
          'coffee',
          'cake',
        ]);
      },
    );
  }

  test(
    'menu sorting groups by child assignment and respects the opened section',
    () {
      final snapshot = catalogSnapshot();
      final catalog = snapshot['catalog'] as Json;
      catalog['nodes'] = [
        {'id': 'root', 'name': 'All products'},
        {'id': 'breakfast', 'parent_id': 'root', 'name': 'Breakfast'},
        {'id': 'dinner', 'parent_id': 'root', 'name': 'Dinner'},
        {'id': 'drinks', 'parent_id': 'dinner', 'name': 'Drinks'},
        {'id': 'food', 'parent_id': 'dinner', 'name': 'Food'},
      ];
      final rows = jsonRows(catalog['products']);
      final assignments = [
        ['root', 'food'],
        ['root', 'breakfast', 'food'],
        ['root', 'drinks'],
        ['root', 'breakfast', 'drinks'],
      ];
      for (final (index, row) in rows.indexed) {
        row['menu_ids'] = assignments[index];
      }
      catalog['products'] = rows;
      register.snapshot.value = snapshot;
      service.screenSettings.value = SaleScreenSettings(
        sorting: sortProductsBy(SaleProductSort.catalogGroup),
      );
      expect(controller.visibleProducts.map((row) => row['id']), [
        'tea',
        'cake',
        'coffee',
        'bread',
      ]);
      controller.openSection('dinner');
      expect(controller.visibleProducts.map((row) => row['id']), [
        'coffee',
        'cake',
        'bread',
        'tea',
      ]);
    },
  );

  testWidgets(
    'menu and category navigation save independent sort preferences',
    (tester) async {
      await mount(tester);
      Get.dialog<void>(
        SaleScreenSettingDialogWidget(
          initialSettings: service.screenSettings.value,
          catalogMode: 'menu',
          save: service.saveScreenSettings,
          message: register.message,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ExpansionTile, 'Catalog'));
      await tester.pumpAndSettle();
      final menuField = find
          .byType(DropdownButtonFormField<SaleFolderSort>)
          .first;
      await tester.ensureVisible(menuField);
      await tester.tap(menuField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name').last);
      await tester.pumpAndSettle();
      final categoryDirection = find
          .byType(DropdownButtonFormField<SaleSortDirection>)
          .last;
      await tester.ensureVisible(categoryDirection);
      await tester.tap(categoryDirection);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descending').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      List<String> tabs() => tester
          .widgetList<ChoiceChip>(
            find.descendant(
              of: find.byType(CatalogTopMenu),
              matching: find.byType(ChoiceChip),
            ),
          )
          .map((chip) => (chip.label as Text).data!)
          .toList();
      expect(tabs(), ['Catalog', 'Cakes', 'Drinks']);

      final snapshot = catalogSnapshot(mode: 'category');
      snapshot['catalog']['nodes'] = [
        {'id': 'cakes', 'name': 'Cakes', 'sort_order': 5},
        {'id': 'drinks', 'name': 'Drinks', 'sort_order': 10},
      ];
      register.snapshot.value = snapshot;
      await tester.pumpAndSettle();
      expect(tabs(), ['Catalog', 'Drinks', 'Cakes']);

      final restored = SaleScreenSettings.fromJson(
        await database.readUiPreferences(),
      );
      expect(restored.sorting.menus, (
        field: SaleFolderSort.name,
        direction: SaleSortDirection.ascending,
      ));
      expect(restored.sorting.categories, (
        field: SaleFolderSort.sortOrder,
        direction: SaleSortDirection.descending,
      ));
    },
  );

  testWidgets('changing sort restarts the paged catalog at the first group', (
    tester,
  ) async {
    final snapshot = catalogSnapshot();
    final catalog = snapshot['catalog'] as Json;
    catalog['products'] = [
      for (var index = 0; index < 105; index++)
        {
          'id': 'item-$index',
          'name': 'Item $index',
          'price_minor': 100,
          'menu_ids': ['hot'],
          'category_id': index.isEven ? 'z' : 'a',
          'category_name': index.isEven ? 'Z' : 'A',
        },
    ];
    register.snapshot.value = snapshot;
    await mount(
      tester,
      size: const Size(900, 650),
      body: const Scaffold(body: CatalogProductGrid()),
    );
    for (var page = 0; page < 2; page++) {
      controller.catalogScroll.jumpTo(
        controller.catalogScroll.position.maxScrollExtent,
      );
      await tester.pumpAndSettle();
    }
    expect(controller.catalogScroll.offset, greaterThan(0));
    service.screenSettings.value = const SaleScreenSettings(
      sorting: SaleCatalogSorting(
        products: [
          (
            field: SaleProductSort.productName,
            direction: SaleSortDirection.descending,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.catalogScroll.offset, 0);
    expect(
      find.byKey(const ValueKey('catalog-product-item-104')),
      findsOneWidget,
    );
    final grid = tester.widget<SliverGrid>(find.byType(SliverGrid).last);
    expect(grid.delegate.estimatedChildCount, 50);
  });

  testWidgets(
    'cashier can add, reorder and save product sort rules and hide images',
    (tester) async {
      final snapshot = catalogSnapshot();
      final rows = jsonRows(snapshot['catalog']['products']);
      for (final (index, row) in rows.indexed) {
        row['sort_order'] = index ~/ 2;
      }
      snapshot['catalog']['products'] = rows;
      register.snapshot.value = snapshot;
      await mount(tester);
      Get.dialog<void>(
        SaleScreenSettingDialogWidget(
          initialSettings: service.screenSettings.value,
          catalogMode: 'menu',
          save: service.saveScreenSettings,
          message: register.message,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ExpansionTile, 'Product sorting'));
      await tester.pumpAndSettle();
      final selector = find.byType(DropdownButtonFormField<SaleProductSort>);
      await tester.ensureVisible(selector);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Product name').last);
      await tester.pumpAndSettle();
      final addRule = find.widgetWithText(OutlinedButton, 'Add sort rule');
      await tester.ensureVisible(addRule);
      await tester.tap(addRule);
      await tester.pumpAndSettle();
      final secondaryDirection = find
          .byType(DropdownButtonFormField<SaleSortDirection>)
          .last;
      await tester.ensureVisible(secondaryDirection);
      await tester.tap(secondaryDirection);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descending').last);
      await tester.pumpAndSettle();
      final secondaryActions = find.byTooltip('Sort rule actions').last;
      await tester.ensureVisible(secondaryActions);
      await tester.tap(secondaryActions);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move up'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ExpansionTile, 'Product cards'));
      await tester.pumpAndSettle();
      final imageToggle = find.byKey(
        const ValueKey('show-product-images-setting'),
      );
      await tester.ensureVisible(imageToggle);
      await tester.tap(imageToggle);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.byType(SaleScreenSettingDialogWidget), findsNothing);
      expect(controller.visibleProducts.map((product) => product['id']), [
        'cake',
        'coffee',
        'bread',
        'tea',
      ]);
      const rules = [
        (
          field: SaleProductSort.sortOrder,
          direction: SaleSortDirection.descending,
        ),
        (
          field: SaleProductSort.productName,
          direction: SaleSortDirection.ascending,
        ),
      ];
      expect(
        SaleScreenSettings.fromJson(await database.readUiPreferences())
            .sorting
            .products,
        rules,
      );
      expect(service.screenSettings.value.sorting.products, rules);
      expect(service.screenSettings.value.showProductImages, isFalse);
      expect(
        (await database.readUiPreferences())!['show_product_images'],
        isFalse,
      );
      final cards = tester.widgetList<ProductCard>(find.byType(ProductCard));
      expect(cards, isNotEmpty);
      expect(cards.every((card) => !card.settings.showProductImages), isTrue);
      expect(
        find.descendant(
          of: find.byType(ProductCard),
          matching: find.byType(NetworkCachedImageWidget),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('cart item image can be hidden', (tester) async {
    final product = {
      'id': 'bread',
      'name': 'Bread',
      'price_minor': 100,
      'image_url': 'https://example.test/bread.png',
    };
    await mount(
      tester,
      body: Scaffold(
        body: CartItemRow(
          line: CartLine(product),
          statusColor: Colors.green,
          amountAfterDiscount: 100,
          discountAmount: 0,
          currency: 'USD',
          selected: false,
          onSelect: () {},
          onQuantity: null,
          onEditQuantity: null,
          showProductImage: false,
        ),
      ),
    );
    expect(find.byType(NetworkCachedImageWidget), findsNothing);
    expect(find.text('Bread'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cart shows the draft first and submitted sessions newest first', (
    tester,
  ) async {
    CartLine item(String name, {String? session, String? orderedAt}) => CartLine(
      {'id': name, 'name': name, 'price_minor': 100},
      order: {
        if (session != null) ...{
          'status': 'submitted',
          'order_session': session,
          'ordered_at': ?orderedAt,
        },
      },
    );
    final lines = [
      item('Earlier', session: 'earlier', orderedAt: '2026-12-10T15:00:00Z'),
      item('Legacy', session: 'legacy'),
      item('Newest first item', session: 'newest'),
      item('Draft'),
      item('Same time', session: 'tie', orderedAt: '2026-12-10T16:00:00Z'),
      item(
        'Newest second item',
        session: 'newest',
        orderedAt: '2026-12-10T14:00:00-02:00',
      ),
    ];
    service.cart.assignAll(lines);
    await mount(
      tester,
      body: const Scaffold(body: SaleCart(sheetHeader: SizedBox.shrink())),
    );

    expect(
      tester.widgetList<CartItemRow>(find.byType(CartItemRow)).map(
        (row) => row.line.product['id'],
      ),
      [
        'Draft',
        'Newest first item',
        'Newest second item',
        'Same time',
        'Earlier',
        'Legacy',
      ],
    );
    expect(service.cart, orderedEquals(lines));
  });

  testWidgets(
    'submit confirmation is saved on device, not in register preferences',
    (tester) async {
      await service.loadScreenSettings();
      expect(service.screenSettings.value.confirmSubmitOrder, isTrue);
      await mount(tester);
      Get.dialog<void>(
        SaleScreenSettingDialogWidget(
          initialSettings: service.screenSettings.value,
          catalogMode: controller.catalogNavigation.mode,
          save: service.saveScreenSettings,
          message: register.message,
        ),
      );
      await tester.pumpAndSettle();
      final orderItems = find.text('Order items');
      await tester.ensureVisible(orderItems);
      await tester.tap(orderItems);
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('confirm-submit-order-setting'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final autoAssign = find.byKey(const ValueKey('auto-assign-employee-setting'));
      await tester.ensureVisible(autoAssign);
      await tester.tap(autoAssign);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(service.screenSettings.value.confirmSubmitOrder, isFalse);
      expect(
        await const FlutterSecureStorage().read(
          key: SaleScreenDeviceSettings.confirmSubmitOrderKey,
        ),
        'false',
      );
      expect(
        (await database.readUiPreferences())!.containsKey(
          'confirm_submit_order',
        ),
        isFalse,
      );

      await service.loadScreenSettings();
      expect(service.screenSettings.value.confirmSubmitOrder, isFalse);
      expect(service.screenSettings.value.autoAssignEmployee, isFalse);
    },
  );

  testWidgets('submits immediately when submit confirmation is disabled', (
    tester,
  ) async {
    final receiptRegister = await ReceiptTestRegister.create(
      (_, _, _) async {},
    );
    addTearDown(receiptRegister.database.close);
    receiptRegister.addSampleSale();
    final submitController = SaleController(receiptRegister.sales);
    addTearDown(submitController.onClose);
    receiptRegister.sales.screenSettings.value = const SaleScreenSettings(
      confirmSubmitOrder: false,
    );
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));

    final submitting = submitController.submitOrder(
      tester.element(find.byType(Scaffold)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(await submitting, isTrue, reason: '${receiptRegister.errors}');
  });

  test(
    'dock pins persist in order, enforce the limit, and can be removed',
    () async {
      for (var i = 0; i < 11; i++) {
        await service.toggleDockPin('action_$i');
      }
      expect(service.pinnedDockActions, List.generate(10, (i) => 'action_$i'));
      await service.toggleDockPin('action_0');
      await service.toggleDockPin('action_10');
      await service.saveScreenSettings(const SaleScreenSettings());
      final restored = SaleService(RegisterController(database));
      await restored.loadScreenSettings();
      expect(
        restored.pinnedDockActions,
        List.generate(10, (i) => 'action_${i + 1}'),
      );
    },
  );

  test(
    'preferences survive a new service and invalid saved values use defaults',
    () async {
      service.add(CartLine(jsonRows(service.catalog['products']).first));
      final original = service.cart.single;
      expect(
        await service.saveScreenSettings(
          SaleScreenSettings(
            layout: SaleScreenLayout.menuLeft,
            orderProductListWidth: 500,
            catalogWidth: 280,
            productLanguage: SaleProductLanguage.en,
            sorting: sortProductsBy(SaleProductSort.productCode),
            productNameSize: 20,
            productPriceSize: 22,
            productPriceColor: '#B3261E',
          ),
        ),
        isTrue,
      );
      final restored = SaleService(RegisterController(database));
      await restored.loadScreenSettings();
      expect(restored.screenSettings.value.layout, SaleScreenLayout.menuLeft);
      expect(restored.screenSettings.value.orderProductListWidth, 500);
      expect(restored.screenSettings.value.catalogWidth, 280);
      expect(restored.screenSettings.value.languageCode('km'), 'en');
      expect(
        restored.screenSettings.value.sorting.products.single.field,
        SaleProductSort.productCode,
      );
      expect(restored.screenSettings.value.productNameSize, 20);
      expect(restored.screenSettings.value.productPriceSize, 22);
      expect(restored.screenSettings.value.productPriceColor, '#B3261E');
      expect(service.cart.single, same(original));
      expect(
        await service.saveScreenSettings(
          const SaleScreenSettings(orderProductListWidth: 900),
        ),
        isFalse,
      );
      expect(service.screenSettings.value.orderProductListWidth, 500);
      expect(
        await service.saveScreenSettings(
          const SaleScreenSettings(catalogWidth: 500),
        ),
        isFalse,
      );
      expect(register.message.value, 'INVALID_CATALOG_WIDTH');
      expect(service.screenSettings.value.catalogWidth, 280);
      await database.saveUiPreferences('unknown-layout', 12);
      await restored.loadScreenSettings();
      expect(restored.screenSettings.value.layout, SaleScreenLayout.menuTop);
      expect(
        restored.screenSettings.value.cartPosition,
        SaleCartPosition.right,
      );
      expect(restored.screenSettings.value.orderProductListWidth, 350);
      expect(restored.screenSettings.value.catalogWidth, 200);
      final incompatible = SaleScreenSettings.fromJson({
        'cart_position': 'left',
        'sell_screen_layout': 'menu_left',
      });
      expect(incompatible.cartPosition, SaleCartPosition.left);
      expect(incompatible.layout, SaleScreenLayout.menuTop);
    },
  );

  test(
    'version 14 preferences gain a catalog width without losing settings',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'pos-catalog-width-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/register.sqlite');
      final old = RegisterDatabase(NativeDatabase(file));
      await old.saveUiPreferences('menu_left', 480);
      for (final column in [
        'product_name_size',
        'product_price_size',
        'product_price_color',
        'show_product_images',
        'show_submitted_deletions',
        'pinned_dock_actions',
        'catalog_sorting',
      ]) {
        await old.customStatement(
          'ALTER TABLE register_ui_preferences DROP COLUMN $column',
        );
      }
      await old.customStatement(
        'ALTER TABLE register_ui_preferences DROP COLUMN product_language',
      );
      await old.customStatement(
        'ALTER TABLE register_ui_preferences DROP COLUMN product_sort',
      );
      await old.customStatement(
        'ALTER TABLE register_ui_preferences DROP COLUMN cart_position',
      );
      await old.customStatement(
        'ALTER TABLE register_ui_preferences DROP COLUMN catalog_width',
      );
      await old.customStatement('PRAGMA user_version = 14');
      await old.close();
      final upgraded = RegisterDatabase(NativeDatabase(file));
      addTearDown(upgraded.close);
      expect(await upgraded.readUiPreferences(), {
        'sell_screen_layout': 'menu_left',
        'cart_position': 'right',
        'order_product_list_width': 480,
        'catalog_width': 200,
        'product_language': 'auto',
        'product_sort': 'sort_order',
        'show_submitted_deletions': true,
        'pinned_dock_actions': [],
        'product_name_size': 14,
        'product_price_size': 16,
        'product_price_color': null,
        'show_product_images': true,
      });
      await upgraded.saveUiPreferences('menu_left', 480, catalogWidth: 300);
      expect((await upgraded.readUiPreferences())!['catalog_width'], 300);
    },
  );

  testWidgets(
    'left menu stops at children and only first-level rows have icons',
    (tester) async {
      final snapshot = catalogSnapshot();
      snapshot['catalog']['nodes'] = <Json>[
        ...jsonRows(snapshot['catalog']['nodes']),
        {'id': 'deep', 'parent_id': 'hot', 'name': 'Deep folder'},
      ];
      register.snapshot.value = snapshot;
      service.screenSettings.value = const SaleScreenSettings(
        layout: SaleScreenLayout.menuLeft,
      );
      controller.openSection('deep');
      await mount(tester);
      final tree = find.byType(CatalogTree);
      expect(
        find.descendant(of: tree, matching: find.text('Deep folder')),
        findsNothing,
      );
      final child = tester.widget<ListTile>(
        find.descendant(
          of: tree,
          matching: find.widgetWithText(ListTile, 'Hot drinks'),
        ),
      );
      expect(child.leading, isNull);
      expect(child.trailing, isNull);
      expect(child.selected, isTrue);
      final parent = tester.widget<ListTile>(
        find.descendant(
          of: tree,
          matching: find.widgetWithText(ListTile, 'Drinks'),
        ),
      );
      expect(parent.leading, isA<Icon>());
      expect(parent.trailing, isA<IconButton>());
      await tester.tap(
        find.descendant(of: tree, matching: find.text('Hot drinks')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('catalog-folder-deep')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'version 12 upgrade preserves held bills, pending sales, and cart drafts',
    () async {
      await database.close();
      final folder = await Directory.systemTemp.createTemp('pos-settings-');
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/register.sqlite');
      final old = RegisterDatabase(NativeDatabase(file));
      await old.holdBill(
        id: 'held',
        profileId: 'profile',
        payload: {'saved': true},
      );
      await old.queueSale(
        id: 'sale',
        profileId: 'profile',
        operatorId: 'actor',
        total: 100,
        currency: 'USD',
        request: {'draft': {}},
      );
      await old
          .into(old.registerOperators)
          .insert(
            RegisterOperatorsCompanion.insert(
              id: 'actor',
              email: 'actor@example.test',
              displayName: 'Actor',
              role: 'owner',
            ),
          );
      await old.saveCartDraft(
        operatorId: 'actor',
        profileId: 'profile',
        billId: null,
        payload: '{"lines":["saved"]}',
      );
      await old.customStatement('DROP TABLE register_ui_preferences');
      await old.customStatement('DROP TABLE IF EXISTS discarded_bills');
      await old.customStatement('PRAGMA user_version = 12');
      await old.close();
      final upgraded = RegisterDatabase(NativeDatabase(file));
      expect(await upgraded.readUiPreferences(), isNull);
      expect((await upgraded.watchHeldBills().first).single.id, 'held');
      expect((await upgraded.sale('sale')).total, 100);
      expect((await upgraded.nextJob())!.saleId, 'sale');
      expect(
        (await upgraded.cartDraft('actor', 'profile'))!.payload,
        contains('saved'),
      );
      await upgraded.saveUiPreferences('browsable', 420);
      await upgraded.close();
      final reopened = database = RegisterDatabase(NativeDatabase(file));
      addTearDown(reopened.close);
      expect(
        (await reopened.readUiPreferences())!['order_product_list_width'],
        420,
      );
    },
  );

  for (final layout in SaleScreenLayout.values) {
    testWidgets(
      '${layout.key} opens folders and adds products without losing the cart',
      (tester) async {
        service.screenSettings.value = SaleScreenSettings(layout: layout);
        await mount(tester);
        expect(
          find.byType(CatalogTopMenu),
          layout == SaleScreenLayout.menuTop ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(CatalogTree),
          layout == SaleScreenLayout.menuLeft ? findsOneWidget : findsNothing,
        );
        final drinksFolder = find.byKey(
          const ValueKey('catalog-folder-drinks'),
        );
        final bread = find.byKey(const ValueKey('catalog-product-bread'));
        expect(bread, findsOneWidget);
        if (layout == SaleScreenLayout.menuTop) {
          expect(find.byType(CatalogFolderCard), findsNothing);
          await tester.tap(find.widgetWithText(ChoiceChip, 'Drinks'));
        } else {
          expect(find.byType(CatalogFolderCard), findsNWidgets(2));
          final folder = tester.getRect(drinksFolder);
          final product = tester.getRect(bread);
          expect(folder.height, lessThan(100));
          expect(product.top - folder.bottom, lessThanOrEqualTo(8));
          await tester.tap(drinksFolder);
        }
        await tester.pumpAndSettle();
        expect(controller.section.value, 'drinks');
        if (layout == SaleScreenLayout.menuTop) {
          expect(
            find.descendant(
              of: find.byType(CatalogTopMenu),
              matching: find.widgetWithText(ChoiceChip, 'Hot drinks'),
            ),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('catalog-folder-hot')),
            findsOneWidget,
          );
          expect(
            tester
                .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Drinks'))
                .selected,
            isTrue,
          );
        }
        await tester.tap(find.byKey(const ValueKey('catalog-product-tea')));
        await tester.pumpAndSettle();
        expect(service.cart.single.product['id'], 'tea');
        expect(find.byType(LoadingDialogWidget), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('top menu hides root categories and keeps nested folder cards', (
    tester,
  ) async {
    register.snapshot.value = catalogSnapshot(mode: 'category');
    service.screenSettings.value = const SaleScreenSettings(
      layout: SaleScreenLayout.menuTop,
    );
    await mount(tester, size: const Size(390, 820));
    final food = find.widgetWithText(ChoiceChip, 'Food');
    final drinks = find.byKey(const ValueKey('catalog-folder-drinks'));
    final hot = find.byKey(const ValueKey('catalog-folder-hot'));
    expect(food, findsOneWidget);
    expect(find.byType(CatalogFolderCard), findsNothing);

    await tester.tap(food);
    await tester.pumpAndSettle();
    expect(drinks, findsOneWidget);
    await tester.tap(drinks);
    await tester.pumpAndSettle();
    expect(hot, findsOneWidget);
    await tester.tap(hot);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('catalog-product-coffee')),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(ChoiceChip, 'Catalog'));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogFolderCard), findsNothing);
    expect(find.byKey(const ValueKey('catalog-product-bread')), findsOneWidget);
  });

  testWidgets('overflow offers Reload menu and closes loading after an error', (
    tester,
  ) async {
    await mount(tester);
    controller.openSection('drinks');
    final snapshot = register.snapshot.value;
    await tester.tap(find.byKey(const ValueKey('sale-screen-settings-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reload menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reload Catalog'));
    await tester.pumpAndSettle();
    expect(register.message.value, 'SIGN_IN_REQUIRED');
    expect(register.busy.value, isFalse);
    expect(register.snapshot.value, same(snapshot));
    expect(controller.section.value, 'drinks');
    expect(find.byType(LoadingDialogWidget), findsNothing);
    expect(find.byType(SaleScreenSettingDialogWidget), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'overflow opens settings, validates width, and Cancel discards changes',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byKey(const ValueKey('sale-screen-settings-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sell screen settings').last);
      await tester.pumpAndSettle();
      expect(find.byType(SaleScreenSettingDialogWidget), findsOneWidget);
      final width = settingsField('order-product-list-width');
      await tester.enterText(width, '700');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a width from 280 to 600.'), findsOneWidget);
      await tester.enterText(width, '480');
      await tester.enterText(settingsField('catalog-width'), '80');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a width from 160 to 360.'), findsOneWidget);
      await tester.enterText(settingsField('catalog-width'), '260');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(service.screenSettings.value.orderProductListWidth, 350);
      expect(service.screenSettings.value.catalogWidth, 200);
    },
  );

  testWidgets('collapsed sell settings retain drafts and reopen for errors', (
    tester,
  ) async {
    await mount(tester, size: const Size(390, 800));
    controller.openScreenSettings();
    await tester.pumpAndSettle();
    final dialog = find.byType(SaleScreenSettingDialogWidget);
    final width = settingsField('order-product-list-width');
    final orderItems = find.byKey(
      const ValueKey('show-submitted-deletions-setting'),
    );
    final priceColor = find.text('Product card price color');
    final save = find.widgetWithText(FilledButton, 'Save');
    Future<void> toggleSection(String title) async {
      final section = find.widgetWithText(ExpansionTile, title);
      final heading = find.descendant(of: section, matching: find.text(title));
      await tester.ensureVisible(heading);
      await tester.tap(heading);
      await tester.pumpAndSettle();
    }

    expect(
      find.descendant(of: dialog, matching: find.byType(ExpansionTile)),
      findsNWidgets(5),
    );
    expect(width, findsOneWidget);
    expect(orderItems, findsNothing);
    expect(priceColor, findsNothing);
    await tester.enterText(width, '700');
    await toggleSection('Layout');
    expect(width, findsNothing);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Enter a width from 280 to 600.'), findsOneWidget);

    await tester.enterText(width, '470');
    await toggleSection('Layout');
    expect(width, findsNothing);
    await toggleSection('Product cards');
    expect(priceColor, findsOneWidget);
    await toggleSection('Product cards');
    expect(priceColor, findsNothing);
    await toggleSection('Order items');
    final initialValue = tester.widget<SwitchListTile>(orderItems).value;
    await tester.ensureVisible(orderItems);
    await tester.tap(orderItems);
    await tester.pumpAndSettle();
    await toggleSection('Order items');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(service.screenSettings.value.orderProductListWidth, 470);
    expect(service.screenSettings.value.showSubmittedDeletions, !initialValue);
  });

  testWidgets(
    'saving settings applies width after persistence and survives controller recreation',
    (tester) async {
      await mount(tester);
      controller.openScreenSettings();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<SaleScreenLayout>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Menu left').last);
      await tester.pumpAndSettle();
      await tester.enterText(settingsField('order-product-list-width'), '480');
      await tester.enterText(settingsField('catalog-width'), '260');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.byType(SaleScreenSettingDialogWidget), findsNothing);
      expect(service.screenSettings.value.layout, SaleScreenLayout.menuLeft);
      final panel = tester.widget<SizedBox>(
        find.byKey(const ValueKey('sale-order-panel')),
      );
      expect(panel.width, 480);
      expect(
        tester
            .widget<SizedBox>(find.byKey(const ValueKey('catalog-left-tree')))
            .width,
        260,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await Get.delete<SaleController>();
      SaleBinding(register).dependencies();
      final recreated = Get.find<SaleController>();
      expect(recreated.screenSettings.layout, SaleScreenLayout.menuLeft);
      expect(recreated.screenSettings.orderProductListWidth, 480);
      expect(recreated.screenSettings.catalogWidth, 260);
    },
  );

  testWidgets('cart position moves the order panel and controls Menu left', (
    tester,
  ) async {
    await service.saveScreenSettings(
      const SaleScreenSettings(layout: SaleScreenLayout.menuLeft),
    );
    await mount(tester);
    service.add(CartLine(jsonRows(service.catalog['products']).first));
    await tester.pumpAndSettle();
    final cart = service.cart.single;
    final order = find.byKey(const ValueKey('sale-order-panel'));
    final catalog = find.byKey(const ValueKey('sale-catalog-panel'));
    expect(
      tester.getRect(order).left,
      greaterThan(tester.getRect(catalog).right),
    );

    final layout = find.byType(DropdownButtonFormField<SaleScreenLayout>);
    bool menuLeftEnabled() => tester
        .widget<DropdownButton<SaleScreenLayout>>(
          find.byType(DropdownButton<SaleScreenLayout>),
        )
        .items!
        .singleWhere((item) => item.value == SaleScreenLayout.menuLeft)
        .enabled;
    Future<void> select<T>(String label) async {
      final field = find.byType(DropdownButtonFormField<T>);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    controller.openScreenSettings();
    await tester.pumpAndSettle();
    await select<SaleCartPosition>('Left');
    expect(
      tester
          .widget<DropdownButtonFormField<SaleScreenLayout>>(layout)
          .initialValue,
      SaleScreenLayout.menuTop,
    );
    expect(menuLeftEnabled(), isFalse);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(tester.getRect(order).right, lessThan(tester.getRect(catalog).left));
    expect(find.byType(CatalogTopMenu), findsOneWidget);
    expect(find.byType(CatalogTree), findsNothing);
    expect(service.cart.single, same(cart));
    await service.loadScreenSettings();
    expect(service.screenSettings.value.cartPosition, SaleCartPosition.left);

    controller.openScreenSettings();
    await tester.pumpAndSettle();
    await select<SaleCartPosition>('Right');
    expect(menuLeftEnabled(), isTrue);
    await select<SaleScreenLayout>('Menu left');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(order).left,
      greaterThan(tester.getRect(catalog).right),
    );
    expect(find.byType(CatalogTree), findsOneWidget);
    expect(service.cart.single, same(cart));
  });

  testWidgets('left menus and order width adapt to compact Khmer screens', (
    tester,
  ) async {
    service.screenSettings.value = const SaleScreenSettings(
      layout: SaleScreenLayout.menuLeft,
      orderProductListWidth: 600,
    );
    await mount(tester, size: const Size(390, 820), language: 'km', scale: 1.4);
    expect(find.byKey(const ValueKey('sale-order-panel')), findsNothing);
    expect(find.byKey(const ValueKey('catalog-open-tree')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('catalog-open-tree')));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogTree), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Drinks'));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogTree), findsNothing);
    expect(controller.section.value, 'drinks');
    expect(tester.takeException(), isNull);
  });

  test(
    'sales controller can initialize before a catalog is available',
    () async {
      await Get.delete<SaleController>();
      register.snapshot.value = {
        'context': {
          'profile': {'config': {}},
        },
      };
      SaleBinding(register).dependencies();
      final historyController = Get.find<SaleController>();
      expect(historyController.section.value, isNull);
      expect(historyController.visibleFolders, isEmpty);
      expect(historyController.visibleProducts, isEmpty);
    },
  );

  testWidgets('failed settings saves keep the draft editable', (tester) async {
    await mount(tester);
    final message = RxnString();
    Get.dialog<void>(
      SaleScreenSettingDialogWidget(
        initialSettings: const SaleScreenSettings(),
        catalogMode: controller.catalogNavigation.mode,
        message: message,
        save: (_) async {
          message.value = 'LOCAL_ERROR';
          return false;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(settingsField('order-product-list-width'), '460');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.byType(SaleScreenSettingDialogWidget), findsOneWidget);
    expect(find.text('LOCAL_ERROR'.tr), findsOneWidget);
    final field = tester.widget<TextFormField>(
      settingsField('order-product-list-width'),
    );
    expect(field.controller!.text, '460');
    expect(field.enabled, isTrue);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(service.screenSettings.value.orderProductListWidth, 350);
  });

  testWidgets('all layouts handle long Khmer labels at larger text sizes', (
    tester,
  ) async {
    final snapshot = catalogSnapshot();
    final catalog = snapshot['catalog'] as Json;
    catalog['nodes'] = [
      for (final node in jsonRows(catalog['nodes']))
        {...node, 'name_km': 'ប្រភេទផលិតផល និងមុខម្ហូបសម្រាប់ភ្ញៀវរបស់យើង'},
    ];
    register.snapshot.value = snapshot;
    await mount(
      tester,
      size: const Size(1280, 900),
      language: 'km',
      scale: 1.6,
    );
    for (final layout in SaleScreenLayout.values) {
      service.screenSettings.value = SaleScreenSettings(layout: layout);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: layout.key);
    }
  });

  testWidgets('a narrow desktop clamps the wide order panel', (tester) async {
    expect(
      const SaleScreenSettings(catalogWidth: 360).effectiveCatalogWidth(480),
      180,
    );
    service.screenSettings.value = const SaleScreenSettings(
      orderProductListWidth: 600,
    );
    await mount(
      tester,
      size: const Size(850, 820),
      body: const Scaffold(body: SellView()),
    );
    final panel = tester.widget<SizedBox>(
      find.byKey(const ValueKey('sale-order-panel')),
    );
    expect(panel.width, 530);
    expect(tester.takeException(), isNull);
  });
}
