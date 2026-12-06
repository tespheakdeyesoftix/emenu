import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/auths/login_binding.dart';
import 'package:emenu_pos/auths/login_controller.dart';
import 'package:emenu_pos/auths/login_screen.dart';
import 'package:emenu_pos/auths/login_service.dart';
import 'package:emenu_pos/auths/widgets/login_profile_form.dart';
import 'package:emenu_pos/auths/widgets/profile_switch_button.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/features/sale_list/sale_list_controller.dart';
import 'package:emenu_pos/features/sales/table/table_plan_view.dart';
import 'package:emenu_pos/features/sales/sale/sell_view.dart';
import 'package:timezone/data/latest_all.dart' as timezones;
import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/business_registers.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_access.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/store_host.dart';
import 'package:emenu_pos/core/store_transport.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'register_test.dart' as fixtures;

const _installation = RegisterInstallation(
  id: 1,
  apiOrigin: 'https://pos.example.test',
  businessSlug: 'shop',
  businessId: 'business',
  branchId: 'branch',
  profileId: 'profile',
);

class _LoginRegister extends RegisterController {
  _LoginRegister(super.database, {super.now});

  String? connectedOrigin;
  Future<void>? profileConnection;
  Future<void>? signInPersistence;

  @override
  Future<void> connectToApi(String origin) async {
    connectedOrigin = origin;
    await profileConnection;
  }

  @override
  Future<void> rememberSignIn({
    DateTime? passwordExpiresAt,
    bool keepExistingDeadline = false,
  }) async {
    await signInPersistence;
    await super.rememberSignIn(
      passwordExpiresAt: passwordExpiresAt,
      keepExistingDeadline: keepExistingDeadline,
    );
  }
}

class _LoginClient extends MockClient {
  _LoginClient(super.handler);

  bool closed = false;

  @override
  void close() {
    closed = true;
    super.close();
  }
}

class _RealHttp extends HttpOverrides {}

class _DelayedPinService extends LoginService {
  _DelayedPinService(super.register);
  final validation = Completer<void>();
  int attempts = 0;
  @override
  Future<void> unlock(String operatorId, String pin) async {
    attempts++;
    await validation.future;
    register.message.value = 'INVALID_PIN';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(timezones.initializeTimeZones);

  late RegisterDatabase database;
  late bool registerStopped;
  late bool databaseClosed;
  late _LoginRegister register;
  late LoginService service;
  late _LoginClient client;
  late List<http.Request> requests;
  late List<Json> profiles;
  late String businessId;
  late String role;
  late String selectedProfile;
  late Map<String, String> tableModes;
  late DateTime signInClock;
  late Duration passwordLifetime;
  String? failCatalog;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    database = RegisterDatabase(NativeDatabase.memory());
    registerStopped = databaseClosed = false;
    signInClock = DateTime.now().toUtc();
    passwordLifetime = const Duration(hours: 12);
    register = _LoginRegister(database, now: () => signInClock);
    register.stage.value = RegisterStage.activation;
    requests = [];
    profiles = [
      {
        'id': 'profile',
        'branch_id': 'branch',
        'name': 'Till',
        'branch_name': 'HQ',
      },
    ];
    businessId = 'business';
    role = 'owner';
    selectedProfile = 'profile';
    tableModes = {};
    failCatalog = null;
    client = _LoginClient((request) async {
      requests.add(request);
      final path = request.url.path.substring(ApiEndpoint.prefix.length);
      if (path == ApiEndpoint.sessions) {
        selectedProfile =
            jsonObject(jsonDecode(request.body))['profile_id'] as String;
      }
      if (path == ApiEndpoint.catalog && selectedProfile == failCatalog) {
        return http.Response(
          jsonEncode({'code': 'TEST_UNAVAILABLE', 'error': 'Unavailable'}),
          503,
        );
      }
      final body = switch (path) {
        ApiEndpoint.activate || ApiEndpoint.login => {
          if (path == ApiEndpoint.activate) 'business_slug': 'shop',
          'token': 'discovery-token',
          'business_id': businessId,
        },
        ApiEndpoint.profiles => {'profiles': profiles, 'has_more': false},
        ApiEndpoint.sessions => {
          'token': '$selectedProfile-token',
          'expires_at': signInClock.add(passwordLifetime).toIso8601String(),
        },
        ApiEndpoint.context => {
          'business': {
            'id': 'business',
            'currency': 'USD',
            'secondary_exchange_rate': '4000',
            'timezone': 'Asia/Phnom_Penh',
          },
          'profile': {
            'id': selectedProfile,
            'name': selectedProfile == 'food-cart' ? 'Food Cart' : 'Till',
            'branch_id': 'branch',
            'config': {
              'table_mode': tableModes[selectedProfile] ?? 'disabled',
              'tax_mode': 'disabled',
            },
          },
          'operator': {'id': 'owner', 'name': 'Owner', 'role': role},
        },
        ApiEndpoint.catalog => {
          'products': [
            {
              'id': '$selectedProfile-product',
              'name': '$selectedProfile product',
              'price_minor': 500,
            },
          ],
          'has_more': false,
        },
        ApiEndpoint.tables => {
          'tables': tableModes[selectedProfile] == 'required'
              ? [
                  {
                    'id': '$selectedProfile-table',
                    'label': 'Table for $selectedProfile',
                    'status': 'available',
                  },
                ]
              : [],
          'has_more': false,
        },
        ApiEndpoint.customers => {'customers': [], 'has_more': false},
        ApiEndpoint.currentSession => <String, dynamic>{},
        _ => throw StateError('Unexpected request: ${request.method} $path'),
      };
      return http.Response(
        jsonEncode(body),
        200,
        headers: {'Content-Type': 'application/json'},
      );
    });
    service = LoginService(
      register,
      activationOrigin: 'https://pos.example.test',
      apiFactory: (origin) => PosApi(origin, client: client),
    );
  });

  tearDown(() async {
    Get.reset();
    service.onClose();
    client.close();
    if (!registerStopped) await register.stop();
    if (!databaseClosed) await database.close();
  });

  const pairingSetup = StorePairingSetup(businessId: 'business',
    businessSlug: 'shop', branchId: 'branch', profileId: 'profile');
  StoreInvitation setupInvite({StorePairingSetup? setup = pairingSetup}) =>
      StoreInvitation(StoreEndpoint('https://127.0.0.1:8879', 'a' * 64),
        'b' * 43, setup: setup);
  Future<void> pair(StoreInvitation invite) => service.pairFromLogin(
    code: invite.encode(), label: 'Order phone',
    identifier: 'owner@example.test', password: 'secret');

  Future<void> signIn() => service.signIn(
    _installation.apiOrigin,
    'shop',
    'owner@example.test',
    'secret',
  );

  test('password sign-in survives restart and logout clears it', () async {
    await signIn();
    final setup = register.installation.value!;
    final saved = (await register.access.rememberedSignIn(setup))!;
    expect(saved.operatorId, 'owner');
    expect(saved.expiresAt, signInClock.add(const Duration(hours: 12)));
    await register.stop();

    signInClock = signInClock.add(const Duration(hours: 11));
    final restarted = _LoginRegister(database, now: () => signInClock);
    addTearDown(restarted.stop);
    await restarted.initializeRegister();
    expect(restarted.stage.value, RegisterStage.ready);
    expect(restarted.operator.value?.id, 'owner');
    expect(await restarted.access.rememberedSignIn(setup), saved);

    await restarted.lock();
    final loggedOut = _LoginRegister(database, now: () => signInClock);
    addTearDown(loggedOut.stop);
    await loggedOut.initializeRegister();
    expect(loggedOut.stage.value, RegisterStage.locked);
    expect(loggedOut.operator.value, isNull);
    expect(await loggedOut.access.rememberedSignIn(setup), isNull);
    expect(
      await service.lastPasswordAccount(setup.businessId),
      'owner@example.test',
    );
  });

  test('expired password sign-in is cleared at startup', () async {
    passwordLifetime = const Duration(hours: 2);
    await signIn();
    await register.stop();
    signInClock = signInClock.add(passwordLifetime);

    final restarted = _LoginRegister(database, now: () => signInClock);
    addTearDown(restarted.stop);
    await restarted.initializeRegister();
    expect(restarted.stage.value, RegisterStage.locked);
    expect(restarted.operator.value, isNull);
    expect(restarted.message.value, 'register_session_expired');
    expect(
      await restarted.access.rememberedSignIn(restarted.installation.value!),
      isNull,
    );
  });

  test('PIN starts a new 12-hour session and expiry keeps the draft', () async {
    await signIn();
    await register.configurePin('123456');
    await register.lock();
    signInClock = signInClock.add(const Duration(hours: 13));
    await service.unlock('owner', '123456');

    final setup = register.installation.value!;
    final deadline = signInClock.add(const Duration(hours: 12));
    expect((await register.access.rememberedSignIn(setup))?.expiresAt, deadline);
    register.add(CartLine(register.products.single));
    expect(register.cart, hasLength(1));
    signInClock = deadline.subtract(const Duration(seconds: 1));
    await register.checkSignInExpiry();
    expect(register.stage.value, RegisterStage.ready);

    signInClock = deadline;
    await register.checkSignInExpiry();
    expect(register.stage.value, RegisterStage.locked);
    expect(register.message.value, 'register_session_expired');
    expect(await register.access.rememberedSignIn(setup), isNull);
    expect(await database.cartDraft('owner', setup.profileId), isNotNull);
  });

  test('first-open pairing rejects legacy QR before authentication', () async {
    await expectLater(pair(setupInvite(setup: null)), throwsFormatException);
    expect(requests, isEmpty);
    expect(await database.installation(), isNull);
  });

  test('first-open pairing verifies QR business and profile before enrollment', () async {
    businessId = 'another-business';
    await expectLater(pair(setupInvite()), throwsFormatException);
    expect(await database.installation(), isNull);
    businessId = 'business';
    profiles.single['branch_id'] = 'another-branch';
    await expectLater(pair(setupInvite()), throwsFormatException);
    expect(await database.installation(), isNull);
    expect(requests.any((r) => r.url.path.endsWith(ApiEndpoint.sessions)), isFalse);
    expect(requests.every((r) => r.url.origin == 'https://pos.example.test'), isTrue);
  });

  test('first-open pairing requires owner even when context returns a staff user', () async {
    role = 'cashier';
    await expectLater(pair(setupInvite()), throwsA(isA<FormatException>()
      .having((e) => e.message, 'message', 'OWNER_REQUIRED')));
    expect(await database.installation(), isNull);
    expect(register.stage.value, RegisterStage.activation);
  });

  test('first-open pairing rolls back an invalid code and retries over real TLS', () => HttpOverrides.runWithHttpOverrides(() async {
    final hostDb = RegisterDatabase(NativeDatabase.memory());
    await hostDb.into(hostDb.registerInstallations).insert(
      RegisterInstallationsCompanion.insert(apiOrigin: 'https://pos.example.test',
        businessSlug: 'shop', businessId: 'business', branchId: 'branch',
        profileId: 'profile'));
    final context = <String, dynamic>{
      'business': {'id': 'business', 'currency': 'USD', 'timezone': 'Asia/Phnom_Penh'},
      'profile': {'id': 'profile', 'branch_id': 'branch', 'config': {'table_mode': 'disabled'}},
      'operator': {'id': 'owner', 'name': 'Owner', 'role': 'owner'},
    };
    await hostDb.saveSnapshot('profile', {'context': context,
      'catalog': {'products': []}, 'tables': [], 'customers': []});
    final host = StoreHost(RegisterAuthority(hostDb), StoreCertificate.generate(),
      verifyPosSession: (_) async => context);
    await host.start(address: InternetAddress.loopbackIPv4, port: 0);
    try {
      final stale = host.invitation('127.0.0.1', setup: pairingSetup);
      final valid = host.invitation('127.0.0.1', setup: pairingSetup);
      await expectLater(pair(stale), throwsA(isA<PosApiError>()));
      expect(await database.installation(), isNull);
      expect(await database.operatorById('owner'), isNull);
      expect(await database.networkSettings(), isNull);
      expect(register.stage.value, RegisterStage.activation);
      expect(register.network.isTill, isFalse);
      await pair(valid);
      expect(register.stage.value, RegisterStage.ready);
      expect(register.network.isTill, isTrue);
      expect(register.installation.value?.businessId, 'business');
      expect(register.installation.value?.profileId, 'profile');
      expect((await database.networkSettings())?.mode, 'till');
      expect((await host.devices()).single.name, 'Order phone');
      final state = await register.network.state('owner');
      expect(state.snapshot?['context']?['business']?['id'], 'business');
      await host.revoke((await host.devices()).single.id);
      await database.into(database.registerOperators).insert(
        RegisterOperatorsCompanion.insert(id: 'other', email: 'other@example.test',
          displayName: 'Other cashier', role: 'cashier'),
      );
      await database.saveCartDraft(operatorId: 'other', profileId: 'profile',
          billId: null, payload: '{"note":"keep"}');
      await service.signIn(_installation.apiOrigin, 'shop', 'owner@example.test', 'secret');
      expect(register.stage.value, RegisterStage.selectProfile);
      expect(register.message.value, 'TILL_PAIRING_REJECTED');
      expect(register.network.isTill, isTrue);

      await database.into(database.tillCommands).insert(const TillCommand(
        operatorId: 'other', commandId: 'pending', action: 'checkout', payload: '{}',
      ));
      await service.selectProfile('profile', recoverPairing: true);
      expect(register.message.value, 'TILL_RECOVERY_PENDING');
      expect((await database.networkSettings())?.mode, 'till');
      await database.removeTillCommand('pending');
      await service.selectProfile('profile', recoverPairing: true);
      expect(register.message.value, isNull);
      expect(register.stage.value, RegisterStage.ready);
      expect(register.network.isTill, isFalse);
      expect(await database.networkSettings(), isNull);
      expect((await database.cartDraft('other', 'profile'))?.payload, '{"note":"keep"}');
    } finally {
      await host.close();
      await hostDb.close();
    }
  }, _RealHttp()));

  test('action password verification preserves the active session and cart', () async {
    await service.signIn('https://pos.example.test', 'shop', 'owner@example.test', 'secret');
    final actor = register.operator.value;
    final snapshot = register.snapshot.value;
    final session = await register.access.passwordSessionForOperator(actor!.id);
    register.sales.cart.add(CartLine({'id': 'coffee', 'name': 'Coffee', 'price_minor': 500}));
    requests.clear();

    await service.verifyCurrentOperator(password: 'secret');

    expect(register.operator.value, same(actor));
    expect(register.snapshot.value, same(snapshot));
    expect(register.sales.cart, hasLength(1));
    expect(await register.access.passwordSessionForOperator(actor.id), session);
    expect(requests.where((request) => request.method == 'DELETE').map(
      (request) => request.headers['Authorization'],
    ), ['Bearer profile-token', 'Bearer discovery-token']);
    expect(client.closed, isTrue);
  });

  test('action verification rejects credentials for a different operator', () async {
    await service.signIn('https://pos.example.test', 'shop', 'owner@example.test', 'secret');
    register.operator.value = register.operator.value!.copyWith(id: 'other');
    await expectLater(service.verifyCurrentOperator(password: 'secret'),
      throwsA(isA<FormatException>().having((error) => error.message,
        'message', 'WRONG_REGISTER_SESSION')));
    expect(register.operator.value!.id, 'other');
  });

  test('action verification rejects a locked register', () async {
    await expectLater(service.verifyCurrentOperator(password: 'secret'),
      throwsA(isA<FormatException>().having((error) => error.message,
        'message', 'SIGN_IN_REQUIRED')));
    expect(requests, isEmpty);
  });

  Future<void> readyToSwitch() async {
    await service.signIn(
      'https://pos.example.test',
      'shop',
      'owner@example.test',
      'secret',
    );
    profiles.add({
      'id': 'food-cart',
      'branch_id': 'branch',
      'name': 'Food Cart',
    });
    profiles.add({
      'id': 'other-branch',
      'branch_id': 'elsewhere',
      'name': 'Other branch',
    });
    await service.refreshSwitchProfiles();
  }

  test('header switching reloads profile data, remembers selection and preserves each draft', () async {
    await readyToSwitch();
    expect(service.availableSwitchProfiles.map((p) => p['id']), [
      'profile',
      'food-cart',
    ]);
    register.sales.add(
      const CartLine({'id': 'coffee', 'name': 'Coffee', 'price_minor': 200}),
    );
    register.tab.value = RegisterController.shiftTab;
    await database.holdBill(
      id: 'old-bill',
      profileId: 'profile',
      payload: {'total_minor': 200},
    );
    tableModes['food-cart'] = 'required';
    expect(await service.switchProfile('food-cart'), isTrue);
    expect(register.installation.value?.profileId, 'food-cart');
    expect((await database.installation())?.profileId, 'food-cart');
    expect(register.context['profile']['name'], 'Food Cart');
    expect(register.tableMode, 'required');
    expect(register.sales.tables.single['id'], 'food-cart-table');
    expect(register.sales.products.single['id'], 'food-cart-product');
    expect(register.sales.cart, isEmpty);
    expect(register.tab.value, RegisterController.shiftTab);
    expect(await database.heldBill('profile', 'old-bill'), isNotNull);
    expect(await database.cartDraft('owner', 'profile'), isNotNull);
    register.tab.value = RegisterController.tablesTab;
    expect(await service.switchProfile('profile'), isTrue);
    expect(register.sales.cart.single.name('en'), 'Coffee');
    expect(register.sales.tables, isEmpty);
    expect(register.sales.products.single['id'], 'profile-product');
    expect(register.tab.value, RegisterController.sellTab);
    await register.sales.flushCart();
  });

  test('profile switches recheck grants and leave the old profile intact when preparation fails', () async {
    await readyToSwitch();
    register.sales.add(
      const CartLine({'id': 'coffee', 'name': 'Keep me', 'price_minor': 200}),
    );
    profiles.removeWhere((p) => p['id'] == 'food-cart');
    expect(await service.switchProfile('food-cart'), isFalse);
    expect(register.message.value, 'NO_PROFILES');
    expect(register.installation.value?.profileId, 'profile');
    expect(register.sales.cart.single.name('en'), 'Keep me');
    profiles.add({
      'id': 'food-cart',
      'branch_id': 'branch',
      'name': 'Food Cart',
    });
    failCatalog = 'food-cart';
    expect(await service.switchProfile('food-cart'), isFalse);
    expect(register.installation.value?.profileId, 'profile');
    expect((await database.installation())?.profileId, 'profile');
    expect(register.stage.value, RegisterStage.ready);
    expect(register.sales.cart.single.name('en'), 'Keep me');
    expect(register.context['profile']['id'], 'profile');
    await register.sales.flushCart();
  });

  test('expired password session requires authentication without changing the profile', () async {
    await readyToSwitch();
    await register.access.vault.write(
      key: 'emenu.pos.password.session.owner.profile',
      value: jsonEncode({
        'token': 'expired',
        'expires_at': '2000-01-01T00:00:00Z',
      }),
    );
    expect(await service.switchProfile('food-cart'), isFalse);
    expect(register.message.value, 'PASSWORD_SESSION_REQUIRED');
    expect(register.installation.value?.profileId, 'profile');
    expect(
      await service.switchProfile('food-cart', password: 'secret'),
      isTrue,
    );
    expect(register.installation.value?.profileId, 'food-cart');
  });

  testWidgets(
    'profile header shows only allowed choices and hides for one profile or another user',
    (tester) async {
      await tester.runAsync(readyToSwitch);
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(
            body: ProfileSwitchButton(service: service, name: 'Till'),
          ),
        ),
      );
      await tester.runAsync(service.refreshSwitchProfiles);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('profile-switch-button')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('profile-switch-button')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Food Cart'), findsOneWidget);
      expect(find.text('Other branch'), findsNothing);
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      profiles.removeWhere((p) => p['id'] == 'food-cart');
      await tester.runAsync(service.refreshSwitchProfiles);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-switch-button')), findsNothing);
      register.operator.value = null;
      await tester.pumpAndSettle();
      expect(service.availableSwitchProfiles, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'header switch renders the selected table profile and returns to counter sales',
    (tester) async {
      await tester.runAsync(readyToSwitch);
      tableModes['food-cart'] = 'required';
      register.offerPinSetup = false;
      Get.put<LoginService>(service);
      await tester.binding.setSurfaceSize(const Size(1280, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Obx(
            () => register.stage.value == RegisterStage.ready
                ? RegisterShell(register)
                : const Scaffold(body: SizedBox()),
          ),
        ),
      );
      await tester.runAsync(service.refreshSwitchProfiles);
      await tester.pumpAndSettle();
      expect(find.byType(SellView), findsOneWidget);
      Future<void> choose(String id) async {
        await tester.tap(find.byKey(const ValueKey('profile-switch-button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('switch-profile-$id')));
        // Native SQLite and the loading overlay both need to advance.
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
        }
        await tester.pumpAndSettle();
      }

      await choose('food-cart');
      expect(register.installation.value?.profileId, 'food-cart');
      expect(find.byType(TablePlanView), findsOneWidget);
      expect(find.byType(SellView), findsNothing);
      expect(find.text('Food Cart'), findsOneWidget);
      expect(find.text('Table for food-cart'), findsOneWidget);
      await choose('profile');
      expect(find.byType(SellView), findsOneWidget);
      expect(find.byType(TablePlanView), findsNothing);
      expect(find.text('Till'), findsOneWidget);
      expect(find.text('Table for food-cart'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await tester.runAsync(register.stop);
    },
  );

  testWidgets('sales search stays usable through repeated profile switches', (
    tester,
  ) async {
    await tester.runAsync(readyToSwitch);
    register.offerPinSetup = false;
    register.tab.value = RegisterController.historyTab;
    Get.put<LoginService>(service);
    await tester.binding.setSurfaceSize(const Size(1280, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: Obx(
          () => register.stage.value == RegisterStage.ready
              ? RegisterShell(register)
              : const Scaffold(body: SizedBox()),
        ),
      ),
    );
    Future<void> pumpUntil(bool Function() ready) async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (ready()) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      fail('The profile switch did not reach the expected stage');
    }

    final search = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText == 'history_search'.tr,
    );
    try {
      for (final id in ['food-cart', 'profile', 'food-cart', 'profile']) {
        final previous = Get.find<SaleListController>();
        await pumpUntil(() => search.hitTestable().evaluate().isNotEmpty);
        await tester.enterText(search, 'search before $id');
        final switchButton = find.byKey(const ValueKey('profile-switch-button'));
        await pumpUntil(() => switchButton.hitTestable().evaluate().isNotEmpty);
        await tester.tap(switchButton);
        final choice = find.byKey(ValueKey('switch-profile-$id'));
        await pumpUntil(() => choice.hitTestable().evaluate().isNotEmpty);
        await tester.pump(const Duration(milliseconds: 300));

        final connected = Completer<void>();
        final saved = Completer<void>();
        register.profileConnection = connected.future;
        register.signInPersistence = saved.future;
        try {
          await tester.tap(choice);
          await pumpUntil(
            () =>
                register.stage.value == RegisterStage.loading &&
                find.byType(RegisterShell).evaluate().isEmpty,
          );
          expect(previous.isClosed, isTrue);
          connected.complete();
          await pumpUntil(
            () =>
                register.stage.value == RegisterStage.ready &&
                search.evaluate().isNotEmpty,
          );
          // The new shell renders while the profile switch loading dialog is active.
          expect(register.busy.value, isTrue);
          saved.complete();
          await pumpUntil(() => !register.busy.value);
          await pumpUntil(() => search.hitTestable().evaluate().isNotEmpty);
        } finally {
          if (!connected.isCompleted) connected.complete();
          if (!saved.isCompleted) saved.complete();
        }

        expect(register.installation.value?.profileId, id);
        expect(register.tab.value, RegisterController.historyTab);
        expect(Get.find<SaleListController>().isClosed, isFalse);
        expect(tester.widget<TextField>(search).controller?.text, isEmpty);
        await tester.enterText(search, 'search after $id');
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<TextField>(search).controller?.text,
          'search after $id',
        );
      }
    } finally {
      await tester.pumpWidget(const SizedBox());
      // Finish closing the history streams before the widget test stops pumping.
      unawaited(register.stop().then<void>((_) async {
        registerStopped = true;
        await database.close();
        databaseClosed = true;
      }));
      await pumpUntil(() => databaseClosed);
    }
    expect(Get.isRegistered<SaleListController>(), isFalse);
  });

  testWidgets('sign-in app bar switches businesses and opens Add another business', (tester) async {
    final businesses = BusinessRegisters(Directory.systemTemp);
    await businesses.select('other', 'other-shop', _installation.apiOrigin);
    await businesses.select('', _installation.businessSlug, _installation.apiOrigin);
    await businesses.rememberBusinessName('other-shop', 'Other Shop');
    await tester.runAsync(
      () => database.saveSnapshot(_installation.profileId, {
        'context': {
          'business': {
            'id': _installation.businessId,
            'name': 'Pheakdey Bakery and Café',
          },
          'profile': {
            'id': _installation.profileId,
            'config': <String, dynamic>{},
          },
        },
      }),
    );
    late final RegisterController loginRegister;
    loginRegister = RegisterController(
      database,
      businessRegisters: businesses,
      openBusiness: (key, slug, origin) async {
        await businesses.select(key, slug, origin);
        loginRegister.installation.value = _installation.copyWith(
          businessSlug: slug,
          businessId: 'other-business',
        );
        return loginRegister;
      },
    );
    loginRegister.installation.value = _installation.copyWith(
      businessSlug: 'long-business-slug-for-a-small-screen',
    );
    loginRegister.stage.value = RegisterStage.locked;
    addTearDown(loginRegister.network.close);
    final loginService = LoginService(loginRegister);
    addTearDown(loginService.onClose);
    Get.put(LoginController(loginService));
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      locale: const Locale('en'),
      translations: PosTranslations(),
      home: const LoginScreen(),
    ));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Pheakdey Bakery and Café'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Business slug:'), findsNothing);
    await tester.tap(find.byTooltip('Switch business'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add another business'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AlertDialog,'Add another business'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Business slug'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch business'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other Shop'));
    await tester.pumpAndSettle();
    expect(loginRegister.installation.value?.businessSlug, 'other-shop');
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Other Shop'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('owners are hidden from PIN sign-in and can use the password form', (tester) async {
    const staff = RegisterOperator(id: 'staff', email: 'staff@example.test',
        displayName: 'Staff member', role: 'manager', failedPins: 0, accessRevoked: false);
    final owner = staff.copyWith(id: 'owner', displayName: 'Business owner', role: 'owner');
    register.staff.assignAll([owner, staff]);
    register.installation.value = _installation;
    register.stage.value = RegisterStage.locked;
    final login = Get.put(LoginController(service));
    await tester.pumpWidget(GetMaterialApp(
      locale: const Locale('en'),
      translations: PosTranslations(),
      home: const LoginScreen(),
    ));
    await tester.pumpAndSettle();
    login.staffId.value = owner.id;
    await tester.pumpAndSettle();
    expect(login.selectedStaffId, staff.id);
    await tester.tap(find.text('Staff member'));
    await tester.pumpAndSettle();
    expect(find.text('Business owner'), findsNothing);
    Navigator.of(tester.element(find.byType(LoginScreen))).pop();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign in with password'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in with password'));
    await tester.pumpAndSettle();
    expect(find.text('username_or_email'.tr), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    register.staff.assignAll([owner]);
    login.usePassword.value = false;
    await tester.pumpAndSettle();
    expect(find.text('username_or_email'.tr), findsOneWidget);
    expect(find.text('Log in using PIN'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('login method persists across controller recreation and falls back without PIN staff', () async {
    register.installation.value = _installation.copyWith(
      apiOrigin: 'http://127.0.0.1:8787',
      businessSlug: 'pheakdey-backery',
    );
    register.stage.value = RegisterStage.locked;
    register.staff.add(
      const RegisterOperator(
        id: 'staff',
        email: 'staff@example.test',
        displayName: 'Staff',
        role: 'editor',
        failedPins: 0,
        accessRevoked: false,
      ),
    );
    var controller = Get.put(LoginController(service));
    await Future<void>.delayed(Duration.zero);
    controller.showPasswordLogin();
    expect(await service.prefersPasswordLogin(), isTrue);
    await Get.delete<LoginController>();
    controller = Get.put(LoginController(service));
    await Future<void>.delayed(Duration.zero);
    expect(controller.showPassword, isTrue);
    controller.showPinLogin();
    expect(await service.prefersPasswordLogin(), isFalse);
    register.stage.value = RegisterStage.ready;
    register.stage.value = RegisterStage.locked;
    expect(controller.showPassword, isFalse);
    await Get.delete<LoginController>();
    final restartedService = LoginService(register);
    controller = Get.put(LoginController(restartedService));
    await Future<void>.delayed(Duration.zero);
    expect(controller.showPassword, isFalse);
    register.staff.clear();
    expect(controller.showPassword, isTrue);
    expect(await restartedService.prefersPasswordLogin(), isFalse);
    restartedService.onClose();
  });

  test('PIN login remembers the selected user after lock and restart for each business', () async {
    const first = RegisterOperator(id: 'first', email: 'first@example.test',
        displayName: 'First', role: 'staff', failedPins: 0, accessRevoked: false);
    final second = first.copyWith(id: 'second', displayName: 'Second');
    register.staff.assignAll([first, second]);
    register.installation.value = _installation;
    register.stage.value = RegisterStage.locked;
    var controller = Get.put(LoginController(service));
    controller.selectStaff(second.id);
    await Future<void>.delayed(Duration.zero);
    expect(controller.selectedStaffId, second.id);
    expect(await service.lastSelectedStaff(_installation.businessId), second.id);
    register.stage.value = RegisterStage.ready;
    register.stage.value = RegisterStage.locked;
    expect(controller.selectedStaffId, second.id);

    await Get.delete<LoginController>();
    final restarted = LoginService(register);
    controller = Get.put(LoginController(restarted));
    await Future<void>.delayed(Duration.zero);
    expect(controller.selectedStaffId, second.id);
    expect(controller.pin.text, isEmpty);
    register.installation.value = _installation.copyWith(businessId: 'another-business');
    await Future<void>.delayed(Duration.zero);
    expect(controller.selectedStaffId, first.id);
    register.installation.value = _installation;
    await Future<void>.delayed(Duration.zero);
    expect(controller.selectedStaffId, second.id);
    register.staff.removeWhere((user) => user.id == second.id);
    expect(controller.selectedStaffId, first.id);
    restarted.onClose();
  });

  test('six-digit PIN validates once even with repeated submit and selection changes', () async {
    register.installation.value = _installation;
    register.stage.value = RegisterStage.locked;
    register.staff.add(
      const RegisterOperator(
        id: 'staff',
        email: 'staff@example.test',
        displayName: 'Staff',
        role: 'editor',
        failedPins: 0,
        accessRevoked: false,
      ),
    );
    final delayed = _DelayedPinService(register);
    final controller = Get.put(LoginController(delayed));
    await Future<void>.delayed(Duration.zero);
    controller.pin.text = '012345';
    controller.pin.selection = const TextSelection.collapsed(offset: 3);
    await Future<void>.delayed(Duration.zero);
    expect(delayed.attempts, 1);
    await controller.unlock();
    expect(delayed.attempts, 1);
    delayed.validation.complete();
    await Future<void>.delayed(Duration.zero);
    expect(controller.pin.text, isEmpty);
    expect(delayed.attempts, 1);
    delayed.onClose();
  });

  test('activation sends the registered phone and saves the returned slug', () async {
    const phone = '០១២ ៣៤៥ ៦៧៨';
    await service.signIn('https://pos.example.test', '', phone, 'secret');
    final body = jsonObject(jsonDecode(requests.first.body));
    expect(requests.first.url.path, '${ApiEndpoint.prefix}${ApiEndpoint.activate}');
    expect(body['email'], '+85512345678');
    expect(body['password_proof'], await PosApi.passwordProof('+85512345678', 'secret'));
    expect(body.containsKey('business_slug'), isFalse);
    expect((await database.installation())?.businessSlug, 'shop');
    expect(await service.lastPasswordAccount('business'), phone);

    await register.lock();
    final restarted = LoginService(register);
    final controller = Get.put(LoginController(restarted));
    await Future<void>.delayed(Duration.zero);
    expect(controller.account.text, phone);
    expect(controller.password.text, isEmpty);

    register.installation.value = _installation.copyWith(businessId: 'other');
    await Future<void>.delayed(Duration.zero);
    expect(controller.account.text, isEmpty);
    register.installation.value = _installation;
    await Future<void>.delayed(Duration.zero);
    expect(controller.account.text, phone);

    final rejected = LoginService(register, apiFactory: (origin) => PosApi(
      origin,
      client: MockClient((_) async => http.Response(
        '{"code":"INVALID_CREDENTIALS","error":"Invalid credentials"}',
        401,
      )),
    ));
    await rejected.signIn(
      _installation.apiOrigin,
      'shop',
      'other@example.test',
      'invalid',
    );
    expect(register.stage.value, RegisterStage.locked);
    expect(await service.lastPasswordAccount('business'), phone);
    restarted.onClose();
    rejected.onClose();
  });

  test('activation validates required fields and rejects staff usernames', () async {
    await service.signIn('https://pos.example.test', '', '', '');
    expect(register.message.value, 'FILL_SIGN_IN');
    await service.signIn(
      'https://pos.example.test',
      'shop',
      'cashier',
      'secret',
    );
    expect(register.message.value, 'OWNER_REQUIRED');
    expect(requests, isEmpty);
    expect(register.busy.value, isFalse);
  });

  test(
    'first login with one allowed profile skips selection and enrolls it',
    () async {
      Get.put<LoginService>(service);
      LoginBinding(register).dependencies();
      final controller = Get.find<LoginController>();
      controller.account.text = ' owner@example.test ';
      controller.password.text = 'secret';

      await controller.signIn();
      expect(register.stage.value, RegisterStage.ready);
      expect(controller.password.text, isEmpty);
      final loginRequest = requests.firstWhere((r) => r.url.path.endsWith(ApiEndpoint.activate));
      final loginBody = jsonObject(jsonDecode(loginRequest.body));
      expect(loginBody.containsKey('business_slug'), isFalse);
      expect(register.installation.value?.businessSlug, 'shop');
      expect(loginBody['email'], 'owner@example.test');

      expect(register.stage.value, RegisterStage.ready);
      expect(register.installation.value?.profileId, 'profile');
      expect(register.operator.value?.id, 'owner');
      expect(register.offerPinSetup, isTrue);
      expect(register.pinConfigured.value, isFalse);
      expect(register.connectedOrigin, 'https://pos.example.test');
      expect(
        await register.access.passwordSessionForOperator('owner'),
        'profile-token',
      );
      expect(controller.account.text, isEmpty);
      expect(client.closed, isTrue);
      expect(service.profiles, isEmpty);
      final logout = requests.singleWhere(
        (request) => request.method == 'DELETE',
      );
      expect(logout.headers['Authorization'], 'Bearer discovery-token');
      await register.lock();
      await Future<void>.delayed(Duration.zero);
      expect(controller.account.text, 'owner@example.test');
      expect(controller.password.text, isEmpty);
    },
  );

  test(
    'switching profiles preserves bills, drafts and the original sync session',
    () async {
      Future<void> login(String profile) async {
        // When access changes, the saved profile must not override API grants.
        profiles = [
          {'id': profile, 'branch_id': 'branch', 'name': profile},
        ];
        await service.signIn(
          'https://pos.example.test',
          'shop',
          'owner@example.test',
          'secret',
        );
        expect(register.message.value, isNull);
        expect(register.stage.value, RegisterStage.ready);
        expect(register.installation.value?.profileId, profile);
      }

      profiles.add({
        'id': 'food-cart',
        'branch_id': 'branch',
        'name': 'Food Cart',
      });
      await login('profile');
      await register.access.configurePin('owner', '123456');
      final line = const CartLine({
        'id': 'coffee',
        'name': 'Coffee',
        'price_minor': 200,
      });
      register.sales.add(line);
      await register.lock();
      final originalDraft = (await database.cartDraft(
        'owner',
        'profile',
      ))!.payload;
      await database.holdBill(
        id: 'bakery-bill',
        profileId: 'profile',
        payload: {'total_minor': 200},
      );
      await fixtures.enqueue(database);

      // Upgrade a pre-switching install whose password token was unscoped.
      final vault = register.access.vault;
      final oldSecret = jsonObject(
        jsonDecode((await vault.read(key: 'emenu.pos.operator.owner'))!),
      )..remove('profile_id');
      await vault.write(
        key: 'emenu.pos.operator.owner',
        value: jsonEncode(oldSecret),
      );
      await vault.delete(key: 'emenu.pos.password.session.owner.profile');
      await vault.delete(key: 'emenu.pos.session.home-profile');
      final api = PosApi('https://pos.example.test', client: client);
      final bakerySnapshot = (await database.readSnapshot('profile'))!;
      await register.access.enroll(
        api: api,
        slug: 'shop',
        email: 'bakery-only@example.test',
        pin: '654321',
        session: {
          'token': 'bakery-only-token',
          'expires_at': DateTime.now()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        },
        snapshot: {
          ...bakerySnapshot,
          'context': {
            ...jsonObject(bakerySnapshot['context']),
            'operator': {
              'id': 'bakery-only',
              'name': 'Bakery only',
              'role': 'staff',
            },
          },
        },
      );

      await login('food-cart');
      expect(register.sales.cart, isEmpty);
      expect(await register.access.hasProfileAccess('owner'), isTrue);
      expect(
        await register.access.passwordSessionForOperator('owner'),
        'food-cart-token',
      );
      expect(await register.access.hasProfileAccess('bakery-only'), isFalse);
      expect(register.staff.any((actor) => actor.id == 'bakery-only'), isFalse);
      await expectLater(
        register.access.unlock('bakery-only', '654321'),
        throwsA(isA<PosApiError>()),
      );
      expect(
        await register.access.tokenForOperator(
          api,
          'owner',
          profileId: 'profile',
        ),
        'profile-token',
      );
      expect(
        await register.access.tokenForOperator(
          api,
          'owner',
          profileId: 'food-cart',
        ),
        'food-cart-token',
      );
      expect(
        (await database.cartDraft('owner', 'profile'))!.payload,
        originalDraft,
      );
      expect(await database.heldBill('profile', 'bakery-bill'), isNotNull);
      expect((await database.nextJob())?.saleId, 'local_sale');
      expect(await database.readSnapshot('profile'), isNotNull);
      expect(await database.readSnapshot('food-cart'), isNotNull);

      // A new access instance must resolve the same profile-scoped credentials.
      final restarted = RegisterAccess(database);
      expect(
        await restarted.tokenForOperator(api, 'owner', profileId: 'profile'),
        'profile-token',
      );
      expect(
        await restarted.passwordSessionForOperator('owner'),
        'food-cart-token',
      );
      await register.lock();
      await login('profile');
      expect(await register.access.hasProfileAccess('bakery-only'), isTrue);
      expect(register.sales.cart.single.name('en'), 'Coffee');
      expect(
        await register.access.tokenForOperator(
          api,
          'owner',
          profileId: 'food-cart',
        ),
        'food-cart-token',
      );
      await register.lock();
    },
  );

  test(
    'revoked remembered profile shows authorized choices in its branch',
    () async {
      register.installation.value = _installation;
      register.stage.value = RegisterStage.locked;
      profiles = [
        {'id': 'other-profile', 'branch_id': 'branch'},
        {'id': 'profile', 'branch_id': 'other-branch'},
        {'id': 'food-cart', 'branch_id': 'branch'},
      ];
      await service.signIn(
        'https://unused.example.test',
        'shop',
        'owner@example.test',
        'secret',
      );
      expect(register.stage.value, RegisterStage.selectProfile);
      expect(service.profiles, [
        {'id': 'other-profile', 'branch_id': 'branch'},
        {'id': 'food-cart', 'branch_id': 'branch'},
      ]);
      expect(LoginController(service).selectedProfileId, 'other-profile');
      expect(
        requests.where(
          (request) => request.url.path.endsWith(ApiEndpoint.sessions),
        ),
        isEmpty,
      );
      expect(
        requests.every((request) => request.url.host == 'pos.example.test'),
        isTrue,
      );

      service.cancelSignIn();
      expect(register.stage.value, RegisterStage.locked);
      expect(service.profiles, isEmpty);
      expect(client.closed, isTrue);
    },
  );

  test('first multiple-profile selection is saved locally and reused after restart', () async {
    profiles.add({
      'id': 'food-cart',
      'branch_id': 'branch',
      'name': 'Food Cart',
    });
    await service.signIn(
      'https://pos.example.test',
      'shop',
      'owner@example.test',
      'secret',
    );
    expect(register.stage.value, RegisterStage.selectProfile);
    expect(
      requests.where(
        (request) => request.url.path.endsWith(ApiEndpoint.sessions),
      ),
      isEmpty,
    );
    await service.selectProfile('food-cart');
    expect(register.stage.value, RegisterStage.ready);
    expect((await database.installation())!.profileId, 'food-cart');
    await register.lock();

    final restartedRegister = _LoginRegister(database);
    restartedRegister.installation.value = await database.installation();
    restartedRegister.stage.value = RegisterStage.locked;
    final restarted = LoginService(
      restartedRegister,
      apiFactory: (origin) => PosApi(origin, client: client),
    );
    addTearDown(restarted.onClose);
    requests.clear();
    final stages = <RegisterStage>[];
    final subscription = restartedRegister.stage.listen(stages.add);
    addTearDown(subscription.cancel);
    await restarted.signIn(
      'https://pos.example.test',
      'shop',
      'owner@example.test',
      'secret',
    );
    expect(restartedRegister.stage.value, RegisterStage.ready);
    expect(stages, isNot(contains(RegisterStage.selectProfile)));
    expect(selectedProfile, 'food-cart');
    expect(
      requests.any(
        (request) => request.url.path.endsWith(ApiEndpoint.profiles),
      ),
      isTrue,
    );
    await restartedRegister.lock();
  });

  testWidgets('profile dropdown shows both authorized registers', (
    tester,
  ) async {
    profiles.add({
      'id': 'food-cart',
      'branch_id': 'branch',
      'name': 'Food Cart',
      'branch_name': 'HQ',
    });
    await tester.runAsync(
      () => service.signIn(
        'https://pos.example.test',
        'shop',
        'owner@example.test',
        'secret',
      ),
    );
    Get.put(LoginController(service));
    await tester.pumpWidget(
      const GetMaterialApp(home: Scaffold(body: LoginProfileForm())),
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Till · HQ').hitTestable(), findsOneWidget);
    expect(find.text('Food Cart · HQ').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Food Cart · HQ').hitTestable());
    await tester.pumpAndSettle();
    expect(Get.find<LoginController>().selectedProfileId, 'food-cart');
    await tester.pumpWidget(const SizedBox());
  });

  for (final (failure, wrongBusiness) in [
    ('WRONG_PROFILE', true),
    ('NO_PROFILES', false),
  ]) {
    test(
      'failed profile discovery reports $failure and closes the client',
      () async {
        register.installation.value = _installation;
        register.stage.value = RegisterStage.locked;
        if (wrongBusiness) {
          businessId = 'other-business';
        } else {
          profiles.clear();
        }
        await service.signIn(
          'https://pos.example.test',
          'shop',
          'owner@example.test',
          'secret',
        );
        expect(register.message.value, failure);
        expect(register.stage.value, RegisterStage.locked);
        expect(register.busy.value, isFalse);
        expect(client.closed, isTrue);
        expect(service.profiles, isEmpty);
      },
    );
  }

  test(
    'failed enrollment signs out its profile session and allows retry',
    () async {
      role = 'staff';
      await service.signIn(
        'https://pos.example.test',
        'shop',
        'owner@example.test',
        'secret',
      );
      expect(register.message.value, 'OWNER_REQUIRED');
      expect(register.stage.value, RegisterStage.selectProfile);
      expect(client.closed, isFalse);
      final logout = requests.singleWhere(
        (request) => request.method == 'DELETE',
      );
      expect(logout.headers['Authorization'], 'Bearer profile-token');

      role = 'owner';
      await service.selectProfile('profile');
      expect(register.stage.value, RegisterStage.ready);
      expect(register.message.value, isNull);
      expect(client.closed, isTrue);
    },
  );

  test(
    'bindings share the service and dispose controller state when recreated',
    () async {
      Get.put<LoginService>(service);
      LoginBinding(register).dependencies();
      final first = Get.find<LoginController>();
      first.account.text = 'owner@example.test';
      first.password.text = 'secret';
      first.profileId.value = 'stale-profile';
      service.profiles.assignAll(profiles);
      expect(first.selectedProfileId, 'profile');
      LoginBinding(register).dependencies();
      expect(Get.find<LoginController>(), same(first));

      await Get.delete<LoginController>();
      final second = Get.find<LoginController>();
      expect(first.isClosed, isTrue);
      expect(second, isNot(same(first)));
      expect(second.service, same(service));
      expect(second.account.text, isEmpty);
      expect(second.password.text, isEmpty);
    },
  );
}
