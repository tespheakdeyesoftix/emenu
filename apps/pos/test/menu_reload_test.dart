import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_access.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/store_host.dart';
import 'package:emenu_pos/core/store_transport.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_screen_settings_menu.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Value;
import 'package:uuid/uuid.dart';

Json menuSnapshot(String menu, {bool categories = false}) => {
  'context': {
    'business': {
      'id': 'store',
      'currency': 'USD',
      'secondary_exchange_rate': '4000',
    },
    'profile': {
      'id': 'profile',
      'branch_id': 'branch',
      'config': {
        'catalog_mode': categories ? 'category' : 'menu',
        'selected_ids': [menu],
        'default_menu_id': categories ? null : menu,
        'prompt_guest_cover': menu == 'old',
        'table_mode': 'disabled',
        'tax_mode': 'disabled',
      },
    },
    'operator': {'id': 'owner', 'name': 'Owner', 'role': 'owner'},
    'payment_types': [],
    'printers': [
      {
        'id': '$menu-kitchen',
        'printer_type': 'KOT Printer',
        'group_item_by': 'Quantity',
        'printer_name': 'Kitchen',
      },
    ],
  },
  'catalog': {
    'mode': categories ? 'category' : 'menu',
    'nodes': [
      {'id': menu, 'name': menu, 'parent_id': null},
    ],
    'products': [
      {
        'id': '$menu-product',
        'name': '$menu product',
        'price_minor': 100,
        if (categories) 'category_id': menu else 'menu_ids': [menu],
        'allow_send_to_kitchen': true,
        'printers': [
          {'id': '$menu-kitchen'},
        ],
      },
    ],
  },
  'tables': [],
  'customers': [],
};

Future<void> prepareDatabase(
  RegisterDatabase database, {
  bool categories = false,
}) async {
  await database
      .into(database.registerInstallations)
      .insert(
        RegisterInstallationsCompanion.insert(
          apiOrigin: 'https://pos.example.test',
          businessSlug: 'store',
          businessId: 'store',
          branchId: 'branch',
          profileId: 'profile',
        ),
      );
  await database
      .into(database.registerOperators)
      .insert(
        RegisterOperatorsCompanion.insert(
          id: 'owner',
          email: 'owner@example.test',
          displayName: 'Owner',
          role: 'owner',
        ),
      );
  await database.saveSnapshot(
    'profile',
    menuSnapshot('old', categories: categories),
  );
}

class ReloadAccess extends RegisterAccess {
  ReloadAccess(super.database, this.origin);

  final String origin;

  @override
  Future<T> withSession<T>(
    PosApi api,
    String operatorId,
    Future<T> Function(String token) request, {
    String? profileId,
  }) => request('token');

  @override
  Future<Json> prepareProfile(
    PosApi api,
    String token, {
    Json? context,
    bool enablingStore = false,
  }) async {
    final localApi = PosApi(origin);
    try {
      return await super.prepareProfile(
        localApi,
        token,
        context: context,
        enablingStore: enablingStore,
      );
    } finally {
      localApi.close();
    }
  }

  @override
  Future<void> adoptDeviceSession(
    PosApi api,
    String operatorId,
    Json context,
  ) async {}
}

class ReloadMenuRegister extends RegisterController {
  ReloadMenuRegister(super.database);

  final reloads = <ProfileReload>[];

  @override
  Future<bool> reloadProfileSection(ProfileReload scope) async {
    reloads.add(scope);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null; // Exercise the loopback register server.
    addTearDown(() => HttpOverrides.global = previous);
  });

  testWidgets('phone Reload menu offers separate settings and catalog cards', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    addTearDown(Get.reset);
    final register = ReloadMenuRegister(db)
      ..snapshot.value = menuSnapshot('old');
    Get.put(SaleController(register.sales));
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: const Scaffold(body: SaleScreenSettingsMenu()),
      ),
    );
    for (final (label, scope) in [
      ('Reload Setting', ProfileReload.settings),
      ('Reload Catalog', ProfileReload.catalog),
    ]) {
      await tester.tap(find.byKey(const ValueKey('sale-screen-settings-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reload menu'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(Card), findsNWidgets(2));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(register.reloads.last, scope);
    }
    expect(register.reloads, ProfileReload.values);
  });

  test('scoped reloads fetch and store only settings or catalog', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await prepareDatabase(db);
    await db.saveSnapshot('profile', {
      ...menuSnapshot('old'),
      'customers': [
        {'id': 'customer', 'name': 'Existing customer'},
      ],
    });
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final origin = 'http://127.0.0.1:${server.port}';
    final requests = <String>[];
    final validators = <String?>[];
    var catalogRevision = 1;
    String getEtag() => '"catalog-$catalogRevision"';
    server.listen((request) async {
      final path = request.uri.path.substring(ApiEndpoint.prefix.length);
      requests.add(path);
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (path == ApiEndpoint.catalog) {
        final validator = request.headers.value(HttpHeaders.ifNoneMatchHeader);
        validators.add(validator);
        response.headers
          ..set(HttpHeaders.etagHeader, getEtag())
          ..set('x-catalog-revision', '$catalogRevision');
        if (validator == getEtag()) {
          response.statusCode = 304;
        } else {
          final menu = catalogRevision == 1 ? 'new' : 'newer';
          response.write(
            jsonEncode({
              ...jsonObject(menuSnapshot(menu)['catalog']),
              'default_menu_id': menu,
              'selected_ids': [menu],
            }),
          );
        }
      } else if (path == ApiEndpoint.context) {
        response.headers.set(
          HttpHeaders.cacheControlHeader,
          'private, no-store',
        );
        final context = jsonObject(menuSnapshot('new')['context']);
        final dineIn = {
          'code': 'dine_in',
          'name': 'Dine In',
          'require_table': true,
        };
          context['business'] = {
            ...jsonObject(context['business']),
            'sale_types': [dineIn],
          };
        context['allowed_sale_types'] = [dineIn];
        context['profile']['config']['allowed_sale_types'] = ['dine_in'];
        response.write(jsonEncode(context));
      } else if (path == ApiEndpoint.tables) {
        response.write(
          jsonEncode({
            'tables': [
              {'id': 'table', 'status': 'available'},
            ],
            'has_more': false,
          }),
        );
      } else {
        response.statusCode = 500;
      }
      await response.close();
    });
    final register = RegisterController(db, access: ReloadAccess(db, origin));
    addTearDown(register.stop);
    register.installation.value = await db.installation();
    register.operator.value = await db.operatorById('owner');
    register.snapshot.value = await db.readSnapshot('profile');
    await register.connectToApi(origin);
    register.add(CartLine(register.sales.products.single));
    await register.sales.flushCart();
    final draft = (await db.cartDraft('owner', 'profile'))!.payload;

    expect(await register.reloadProfileSection(ProfileReload.settings), isTrue);
    expect(requests, [ApiEndpoint.context, ApiEndpoint.tables]);
    expect(register.sales.saleTypes.allows('dine_in'), isTrue);
    expect(register.tables.single['id'], 'table');
    expect(register.config['default_menu_id'], 'new');
    expect(register.sales.rootMenuId, 'old');
    expect(register.sales.products.single['id'], 'old-product');

    requests.clear();
    for (var index = 0; index < 2; index++) {
      expect(
        await register.reloadProfileSection(ProfileReload.catalog),
        isTrue,
      );
      expect(register.sales.rootMenuId, 'new');
      expect(register.sales.products.single['id'], 'new-product');
    }
    expect(validators, [null, getEtag()]);
    catalogRevision++;
    expect(await register.reloadProfileSection(ProfileReload.catalog), isTrue);
    expect(requests, List.filled(3, ApiEndpoint.catalog));
    expect(register.sales.rootMenuId, 'newer');
    expect(register.sales.products.single['id'], 'newer-product');
    expect(register.config['default_menu_id'], 'new');
    expect(register.sales.saleTypes.allows('dine_in'), isTrue);
    expect(register.customers.single['id'], 'customer');
    expect((await db.cartDraft('owner', 'profile'))!.payload, draft);
  });
  for (final scenario in [
    'success',
    'failure',
    'during poll',
    'role changed',
    'category selection',
    'catalog source',
  ]) {
    test(
      'reload menu $scenario fetches fresh config and preserves the order',
      () async {
        final database = RegisterDatabase(NativeDatabase.memory());
        final categories =
            scenario == 'category selection' || scenario == 'catalog source';
        await prepareDatabase(
          database,
          categories: scenario == 'category selection',
        );
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final requests = <Uri>[];
        final pollStarted = Completer<void>();
        final finishPoll = Completer<void>();
        var contextCalls = 0;
        server.listen((request) async {
          requests.add(request.uri);
          final path = request.uri.path.substring(ApiEndpoint.prefix.length);
          final menu = scenario == 'during poll' && contextCalls == 1
              ? 'poll'
              : 'new';
          Object data;
          if (path == ApiEndpoint.context) {
            contextCalls++;
            if (scenario == 'during poll' && contextCalls == 1) {
              pollStarted.complete();
              await finishPoll.future;
            }
            final context = jsonObject(
              menuSnapshot(
                scenario == 'during poll' && contextCalls == 1 ? 'poll' : 'new',
                categories: categories,
              )['context'],
            );
            if (scenario == 'role changed') {
              context['operator']['role'] = 'editor';
            }
            data = context;
          } else if (path == ApiEndpoint.catalog) {
            if (scenario == 'failure') {
              request.response.statusCode = 503;
              data = {'code': 'OFFLINE', 'error': 'Try again'};
            } else {
              final selected = request.uri.queryParameters['menu_id'];
              data = {
                ...jsonObject(
                  menuSnapshot(
                    selected ?? 'new',
                    categories: categories,
                  )['catalog'],
                ),
                'has_more': false,
              };
            }
          } else if (path == ApiEndpoint.tables) {
            data = {'tables': [], 'has_more': false};
          } else if (path == ApiEndpoint.customers) {
            data = {'customers': [], 'has_more': false};
          } else {
            throw StateError('Unexpected path $path ($menu)');
          }
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(data));
          await request.response.close();
        });
        final register = RegisterController(
          database,
          access: ReloadAccess(database, 'http://127.0.0.1:${server.port}'),
        );
        final sell = SaleController(register.sales);
        try {
          register.installation.value = await database.installation();
          register.operator.value = await database.operatorById('owner');
          register.snapshot.value = await database.readSnapshot('profile');
          await register.connectToApi('https://pos.example.test');
          sell.onInit();
          final line = CartLine(
            jsonRows(
              jsonObject(register.snapshot.value!['catalog'])['products'],
            ).single,
          );
          register.add(line);
          final cartLine = register.cart.single;
          await register.sales.flushCart();
          final draft = (await database.cartDraft('owner', 'profile'))!.payload;
          if (scenario == 'role changed') {
            register.stage.value = RegisterStage.ready;
            register.selectTab(RegisterController.manageTab);
            expect(register.tab.value, RegisterController.manageTab);
          }

          Future<void>? poll;
          if (scenario == 'during poll') {
            poll = register.refreshRegister();
            await pollStarted.future;
          }
          final reload = sell.reloadMenu();
          if (poll != null) {
            await Future<void>.delayed(Duration.zero);
            expect(contextCalls, 1);
            expect(register.busy.value, isTrue);
            finishPoll.complete();
            await poll;
          }
          final success = scenario != 'failure';
          await reload;
          if (scenario == 'role changed') {
            expect(register.canManageProducts, isFalse);
            expect(register.tab.value, register.landingTab);
            expect((await database.operatorById('owner'))!.role, 'editor');
          }
          expect(
            register.config['default_menu_id'],
            categories
                ? null
                : success
                ? 'new'
                : 'old',
          );
          expect(
            register.config['catalog_mode'],
            categories ? 'category' : 'menu',
          );
          expect(register.config['selected_ids'], [success ? 'new' : 'old']);
          expect(sell.visibleProducts.map((product) => product['id']), [
            success ? 'new-product' : 'old-product',
          ]);
          if (categories) {
            expect(sell.visibleFolders.map((folder) => folder['id']), ['new']);
          }
          expect(register.sales.promptGuestCover, !success);
          expect(register.message.value, success ? 'MENU_RELOADED' : 'OFFLINE');
          expect(register.busy.value, isFalse);
          expect(register.cart.single, same(cartLine));
          expect(
            (await database.cartDraft('owner', 'profile'))!.payload,
            draft,
          );
          final saved = (await database.readSnapshot('profile'))!;
          final cachedMenu = success ? 'new' : 'old';
          expect(
            saved['context']['printers'].single['id'],
            '$cachedMenu-kitchen',
          );
          final cachedProduct = saved['catalog']['products'].single;
          expect(cachedProduct['allow_send_to_kitchen'], true);
          expect(cachedProduct['printers'].single['id'], '$cachedMenu-kitchen');
          expect(
            jsonObject(
              jsonObject(saved['context'])['profile'],
            )['config']['default_menu_id'],
            categories
                ? null
                : success
                ? 'new'
                : 'old',
          );
          expect(
            requests
                .where((uri) => uri.path.endsWith(ApiEndpoint.catalog))
                .map((uri) => uri.queryParameters['menu_id']),
            scenario == 'during poll'
                ? ['poll', 'new']
                : [categories ? null : 'new'],
          );
        } finally {
          sell.onClose();
          await register.stop();
          await server.close(force: true);
          await database.close();
        }
      },
    );
  }

  test(
    'reload applies the effective profile while preserving the local shift',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await prepareDatabase(database);
      final original = menuSnapshot('old');
      final originalProfile = jsonObject(
        jsonObject(original['context'])['profile'],
      );
      originalProfile['config'] = {
        ...jsonObject(originalProfile['config']),
        'tax_mode': 'exclusive',
        'tax_rate_bps': 1000,
      };
      await database.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
      await database
          .update(database.storeOperatingStates)
          .write(
            StoreOperatingStatesCompanion(
              activity: Value(
                jsonEncode({
                  'profiles': {
                    'profile': {
                      'profile': originalProfile,
                      'cashier_shift': {'id': 'shift'},
                      'payment_types': [],
                    },
                  },
                }),
              ),
            ),
          );
      final effective = await database.saveSnapshot(
        'profile',
        menuSnapshot('new'),
      );
      final config = jsonObject(
        jsonObject(jsonObject(effective['context'])['profile'])['config'],
      );
      expect(config['default_menu_id'], 'new');
      expect(config['prompt_guest_cover'], false);
      expect(config['tax_mode'], 'disabled');
      expect(config['tax_rate_bps'], isNull);
      expect(jsonObject(effective['context'])['cashier_shift']['id'], 'shift');
    },
  );

  test('paired reload authenticates, fetches once, and retains cached menu on failure', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await prepareDatabase(database);
    final table = {'id': 'table', 'status': 'available'};
    final snapshot = {
      ...menuSnapshot('old'),
      'tables': [table],
    };
    await database.saveSnapshot('profile', snapshot);
    var reloads = 0;
    var offline = false;
    final host = StoreHost(
      RegisterAuthority(database),
      StoreCertificate.generate(),
      verifyPosSession: (_) async => jsonObject(menuSnapshot('old')['context']),
      reloadProfile: (operatorId, profileId, {scope}) async {
        expect(operatorId, 'owner');
        expect(profileId, 'profile');
        reloads++;
        if (offline) throw const PosApiError(503, 'OFFLINE', 'Try again');
        if (scope == null) {
          await database.saveSnapshot(profileId, menuSnapshot('new'));
        } else {
          await database.saveProfileReload(
            profileId,
            scope,
            menuSnapshot(scope.name),
          );
        }
      },
    );
    await host.start(address: InternetAddress.loopbackIPv4, port: 0);
    addTearDown(host.close);
    final invite = host.invitation('127.0.0.1');
    final client = StoreClient(invite.endpoint);
    addTearDown(client.close);
    final grant = await client.pair(
      invitation: invite,
      attemptId: const Uuid().v4(),
      label: 'Till',
      posToken: 'owner',
    );
    final credential = grant['staff_credential'] as String;
    final first = await client.state(credential);
    expect(reloads, 0);
    expect(
      (await client.state(
        credential,
        snapshotVersion: first['snapshot_version'] as String,
      ))['snapshot'],
      isNull,
    );
    final cached = (await database.profileSnapshot('profile'))!.payload;
    final booked = {
      ...table,
      'status': 'booked',
      'booking': {'id': 'BK-1234567890ABCDEF', 'status': 'confirmed'},
    };
    await database.saveSnapshot('profile', {
      ...snapshot,
      'tables': [booked],
    });
    expect((await database.profileSnapshot('profile'))!.payload, cached);
    final bookingUpdate = await client.state(
      credential,
      snapshotVersion: first['snapshot_version'] as String,
    );
    expect(
      jsonRows(bookingUpdate['snapshot']['tables']).single['booking'],
      booked['booking'],
    );
    final fresh = await client.state(
      credential,
      snapshotVersion: first['snapshot_version'] as String,
      reloadMenu: true,
    );
    expect(reloads, 1);
    expect(fresh['menu_reloaded'], isTrue);
    expect(
      fresh['snapshot']['context']['profile']['config']['default_menu_id'],
      'new',
    );
    final unchanged = await client.state(
      credential,
      snapshotVersion: fresh['snapshot_version'] as String,
      reloadMenu: true,
    );
    expect(unchanged['snapshot'], isNotNull);
    offline = true;
    await expectLater(
      client.state(credential, reloadMenu: true),
      throwsA(isA<PosApiError>().having((e) => e.code, 'code', 'OFFLINE')),
    );
    expect(
      (await client.state(
        credential,
      ))['snapshot']['context']['profile']['config']['default_menu_id'],
      'new',
    );
    offline = false;
    final settings = await client.state(
      credential,
      reload: ProfileReload.settings,
    );
    expect(settings['profile_reloaded'], 'settings');
    expect(
      jsonObject(settings['snapshot']).keys,
      unorderedEquals(['context', 'tables']),
    );
    final catalog = await client.state(
      credential,
      reload: ProfileReload.catalog,
    );
    expect(catalog['profile_reloaded'], 'catalog');
    expect(jsonObject(catalog['snapshot']).keys, ['catalog']);
    expect(
      catalog['snapshot']['catalog']['products'].single['id'],
      'catalog-product',
    );
    final previousReloads = reloads;
    await expectLater(
      client.state(storeSecret(), reloadMenu: true),
      throwsA(isA<PosApiError>().having((e) => e.status, 'status', 401)),
    );
    expect(reloads, previousReloads);
  });
}
