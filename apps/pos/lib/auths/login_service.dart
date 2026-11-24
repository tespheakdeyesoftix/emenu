import 'dart:async';

import 'package:get/get.dart';

import '../core/api_endpoint.dart';
import '../core/pos_api.dart';
import '../core/register_database.dart' show RegisterOperator;
import '../features/register/register_controller.dart';
import '../features/sales/sale/sale_service.dart';

/// Owns password discovery, profile enrollment, and offline PIN authentication.
/// Register state stays shared with the sales, shift, and store features.
class LoginService extends GetxService {
  LoginService(this.register, {PosApi Function(String)? apiFactory})
    : _apiFactory = apiFactory ?? PosApi.new;

  final RegisterController register;
  final PosApi Function(String) _apiFactory;
  final profiles = <Json>[].obs;
  PosApi? _discoveryApi;
  String? _discoveryToken;
  String? _email;
  String? _slug;

  Future<void> signIn(
    String origin,
    String slug,
    String identifier,
    String password,
  ) => register.run(() async {
    final setup = register.installation.value;
    final (api, token, email) = await _authenticatePassword(
      origin,
      slug,
      identifier,
      password,
    );
    try {
      final available = await api.pages(
        ApiEndpoint.profiles,
        'profiles',
        token,
      );
      final eligible = available
          .where(
            (profile) =>
                setup == null ||
                (profile['id'] == setup.profileId &&
                    profile['branch_id'] == setup.branchId),
          )
          .toList();
      if (eligible.isEmpty) {
        throw const PosApiError(
          403,
          'NO_PROFILES',
          'No available POS profile.',
        );
      }
      _clearDiscovery();
      _discoveryApi = api;
      _discoveryToken = token;
      _email = email;
      _slug = slug.trim();
      profiles.assignAll(eligible);
      register.stage.value = RegisterStage.selectProfile;
    } catch (_) {
      api.close();
      rethrow;
    }
  });

  Future<(PosApi, String, String)> _authenticatePassword(
    String origin,
    String slug,
    String identifier,
    String password,
  ) async {
    final account = identifier.trim();
    if (slug.trim().isEmpty || account.isEmpty || password.isEmpty) {
      throw const FormatException('FILL_SIGN_IN');
    }
    final setup = register.installation.value;
    final username = account.contains('@') ? null : account;
    if (setup == null && username != null) {
      throw const FormatException('OWNER_REQUIRED');
    }
    final api = _apiFactory(setup?.apiOrigin ?? origin);
    try {
      final email = username == null
          ? account
          : await register.access.resolveStaffEmail(api, username);
      final login = await api.login(
        slug.trim(),
        email,
        password,
        username: username,
      );
      final token = login['token'] as String;
      if (setup != null && login['business_id'] != setup.businessId) {
        throw const PosApiError(
          403,
          'WRONG_PROFILE',
          'This register belongs to another business.',
        );
      }
      return (api, token, email);
    } catch (_) {
      api.close();
      rethrow;
    }
  }

  Future<void> selectProfile(String profileId) => register.run(() async {
    final api = _discoveryApi;
    final discoveryToken = _discoveryToken;
    if (api == null || discoveryToken == null) {
      throw const PosApiError(
        401,
        'SIGN_IN_REQUIRED',
        'Sign in with your password again.',
      );
    }
    await _withProfileSession(
      api,
      discoveryToken,
      profileId,
      email: _email!,
      slug: _slug!,
      finish: (operatorId, firstSignIn, isTill) async {
        register.installation.value = await register.database.installation();
        await register.refreshPinStaff();
        register.pinConfigured.value = await register.access.hasPin(operatorId);
        register.operator.value = await register.database.operatorById(
          operatorId,
        );
        await register.loadUserPermissions(operatorId);
        register.applyProfileSnapshot(
          await register.database.readSnapshot(
            register.installation.value!.profileId,
          ),
        );
        if (register.snapshot.value == null) {
          throw const PosApiError(
            409,
            'SYNC_REQUIRED',
            'Load the store profile.',
          );
        }
        register.online.value = !isTill;
        await register.connectToApi(api.origin.toString());
        if (isTill) await register.refreshRegister();
        await register.sales.loadCart(register.operator.value!);
        register.tab.value = register.landingTab;
        register.offerPinSetup = firstSignIn;
      },
    );
    await _logout(api, discoveryToken);
    _clearDiscovery();
    register.stage.value = RegisterStage.ready;
  });

  Future<void> _withProfileSession(
    PosApi api,
    String discoveryToken,
    String profileId, {
    required String email,
    required String slug,
    Future<void> Function(String operatorId)? beforeEnroll,
    required Future<void> Function(
      String operatorId,
      bool firstSignIn,
      bool isTill,
    )
    finish,
  }) async {
    final session = await api.startSession(discoveryToken, profileId);
    final token = session['token'] as String;
    try {
      final isTill = register.network.isTill;
      final data = isTill
          ? {'context': await api.request(ApiEndpoint.context, token: token)}
          : await register.access.prepareProfile(api, token);
      final operatorId =
          jsonObject(jsonObject(data['context'])['operator'])['id'] as String;
      if (beforeEnroll != null) await beforeEnroll(operatorId);
      final firstSignIn = !await register.access.hasSignedIn(operatorId);
      if (isTill) await register.network.enroll(operatorId, token);
      await register.access.enroll(
        api: api,
        slug: slug,
        email: email,
        session: session,
        snapshot: data,
        updateSnapshot: !isTill,
      );
      await finish(operatorId, firstSignIn, isTill);
    } catch (_) {
      await _logout(api, token);
      rethrow;
    }
  }

  Future<bool> switchWithPassword(String identifier, String password) =>
      _switchUser((checkDraft) async {
        final setup = register.installation.value!;
        final (api, token, email) = await _authenticatePassword(
          setup.apiOrigin,
          setup.businessSlug,
          identifier,
          password,
        );
        try {
          RegisterOperator? next;
          await _withProfileSession(
            api,
            token,
            setup.profileId,
            email: email,
            slug: setup.businessSlug,
            beforeEnroll: checkDraft,
            finish: (id, _, _) async {
              next = await register.database.operatorById(id);
              await register.refreshPinStaff();
            },
          );
          return next!;
        } finally {
          try {
            await _logout(api, token);
          } finally {
            api.close();
          }
        }
      });

  Future<bool> switchWithPin(String operatorId, String pin) =>
      _switchUser((checkDraft) async {
        final next = await register.access.unlock(operatorId, pin);
        await checkDraft(next.id);
        return next;
      });

  Future<bool> _switchUser(
    Future<RegisterOperator> Function(Future<void> Function(String))
    authenticate,
  ) async {
    var switched = false;
    await register.run(() async {
      final actor = register.operator.value;
      final setup = register.installation.value;
      if (register.stage.value != RegisterStage.ready ||
          actor == null ||
          setup == null) {
        throw const FormatException('SIGN_IN_REQUIRED');
      }
      await register.waitForRegisterRefresh();
      if (register.commandPending.value) {
        throw const FormatException('STORE_COMMAND_PENDING');
      }
      final sales = register.sales;
      final tab = register.tab.value;
      final destination =
          tab == RegisterController.sellTab &&
              register.tableMode == 'required' &&
              sales.tableId.value == null
          ? RegisterController.tablesTab
          : tab;
      final keepCart =
          destination == RegisterController.sellTab && sales.hasCartDraft;
      await sales.flushCart(persistCurrent: keepCart);
      final next = await authenticate((operatorId) async {
        if (keepCart && actor.id != operatorId) {
          await register.database.cartDraftForHandoff(
            actor.id,
            operatorId,
            setup.profileId,
          );
        }
      });
      await register.applyOperatorSwitch(
        next,
        destination: destination,
        keepCart: keepCart,
      );
      switched = true;
    });
    if (switched) unawaited(register.refreshRegister());
    return switched;
  }

  Future<void> unlock(String operatorId, String pin) => register.run(() async {
    final current = await register.access.unlock(operatorId, pin);
    final cached = await register.database.readSnapshot(
      register.installation.value!.profileId,
    );
    if (cached == null) {
      throw const PosApiError(
        409,
        'SYNC_REQUIRED',
        'Sign in online to load the profile.',
      );
    }
    register.operator.value = current;
    register.pinConfigured.value = true;
    register.offerPinSetup = false;
    await register.loadUserPermissions(operatorId);
    register.applyProfileSnapshot(cached);
    await register.sales.loadCart(current);
    register.tab.value = register.landingTab;
    register.stage.value = RegisterStage.ready;
    unawaited(register.refreshRegister());
  });

  void cancelSignIn() {
    _clearDiscovery();
    register.message.value = null;
    register.stage.value = register.installation.value == null
        ? RegisterStage.activation
        : RegisterStage.locked;
  }

  Future<void> _logout(PosApi api, String token) async {
    try {
      await api.request(
        ApiEndpoint.currentSession,
        method: 'DELETE',
        token: token,
      );
    } on PosApiError {
      // Discovery tokens expire if logout cannot reach the server.
    }
  }

  void _clearDiscovery() {
    _discoveryApi?.close();
    _discoveryApi = null;
    _discoveryToken = null;
    _email = null;
    _slug = null;
    profiles.clear();
  }

  @override
  void onClose() {
    _clearDiscovery();
    super.onClose();
  }
}
