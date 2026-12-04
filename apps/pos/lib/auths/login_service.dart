import 'dart:async';

import 'package:get/get.dart';

import '../core/api_endpoint.dart';
import '../core/pos_api.dart';
import '../core/register_database.dart' show RegisterOperator;
import '../core/store_transport.dart';
import '../features/register/register_controller.dart';
import '../features/sales/sale/sale_service.dart';

/// Owns password discovery, profile enrollment, and offline PIN authentication.
/// Register state stays shared with the sales, shift, and store features.
class LoginService extends GetxService {
  LoginService(
    this.register, {
    PosApi Function(String)? apiFactory,
    this.activationOrigin = const String.fromEnvironment(
      'POS_API_ORIGIN',
      defaultValue: 'http://127.0.0.1:8787',
    ),
  }) : _apiFactory = apiFactory ?? PosApi.new;

  final RegisterController register;
  final String activationOrigin;

  final activationBusinesses = <Json>[].obs;

  static const _loginMethodKey = 'emenu.pos.login.method';
  Future<void> _loginPreferenceWrites = Future.value();

  Future<bool> prefersPasswordLogin() async {
    await _loginPreferenceWrites;
    return await register.access.vault.read(key: _loginMethodKey) == 'password';
  }

  Future<void> rememberLoginMethod({required bool password}) =>
      _saveLoginPreference(_loginMethodKey, password ? 'password' : 'pin');

  Future<String?> lastSelectedStaff(String businessId) async {
    await _loginPreferenceWrites;
    return register.access.vault.read(key: 'emenu.pos.login.staff.$businessId');
  }

  Future<void> rememberSelectedStaff(String businessId, String staffId) =>
      _saveLoginPreference('emenu.pos.login.staff.$businessId', staffId);

  static String _accountKey(String businessId) =>
      'emenu.pos.login.account.$businessId';

  Future<String?> lastPasswordAccount(String businessId) async {
    await _loginPreferenceWrites;
    return register.access.vault.read(key: _accountKey(businessId));
  }

  Future<void> _saveLoginPreference(String key, String value) {
    final write = _loginPreferenceWrites.then(
      (_) => register.access.vault.write(key: key, value: value),
    );
    // Keep subsequent preference writes usable after a storage failure.
    _loginPreferenceWrites = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  final PosApi Function(String) _apiFactory;

  Future<String?> businessDisplayName(String slug) async {
    final registers = register.businessRegisters;
    final setup = register.installation.value;
    String? displayName(Object? business) {
      if (business is! Map || business['name'] is! String) return null;
      final name = (business['name'] as String).trim();
      return name.isEmpty ? null : name;
    }

    String? snapshotName(Json? snapshot) {
      final context = snapshot?['context'];
      final business = context is Map ? context['business'] : null;
      return business is Map && business['id'] == setup?.businessId
          ? displayName(business)
          : null;
    }

    if (setup != null && setup.businessSlug == slug) {
      final name =
          snapshotName(register.snapshot.value) ??
          snapshotName(
            await register.database
                .readSnapshot(setup.profileId)
                .catchError((Object _) => null),
          );
      if (name != null) {
        await registers?.rememberBusinessName(slug, name);
        return name;
      }
    }
    if (registers == null) return null;
    final saved = await registers.savedBusinessName(slug);
    if (saved != null) return saved;

    final origin =
        setup?.apiOrigin ??
        register.pendingBusiness?.apiOrigin ??
        registers.origin;
    if (origin == null) return null;
    final api = _apiFactory(origin);
    try {
      final response = await api.request(
        ApiEndpoint.lookupBusiness,
        query: {'slug': slug},
      );
      final name = displayName(response['business']);
      if (name != null) await registers.rememberBusinessName(slug, name);
      return name;
    } finally {
      api.close();
    }
  }

  final profiles = <Json>[].obs;
  final switchProfiles = <Json>[].obs;
  String? _switchScope;

  String get _currentScope =>
      '${register.installation.value?.profileId}:${register.operator.value?.id}';

  /// Never carry one operator's profile grants into another operator's menu.
  List<Json> get availableSwitchProfiles =>
      _switchScope == _currentScope ? switchProfiles.toList() : const [];

  Future<void> refreshSwitchProfiles() async {
    final setup = register.installation.value;
    final actor = register.operator.value;
    final scope = _currentScope;
    if (setup == null ||
        actor == null ||
        register.stage.value != RegisterStage.ready) {
      return;
    }
    if (_switchScope != scope) switchProfiles.clear();
    final api = _apiFactory(setup.apiOrigin);
    try {
      final available = await register.access.withSession(
        api,
        actor.id,
        (token) => api.pages(ApiEndpoint.profiles, 'profiles', token),
      );
      if (_currentScope != scope) return;
      _switchScope = scope;
      switchProfiles.assignAll(
        available.where((row) => row['branch_id'] == setup.branchId),
      );
    } catch (_) {
      if (_currentScope == scope) switchProfiles.clear();
    } finally {
      api.close();
    }
  }

  Future<bool> switchProfile(String profileId, {String? password}) async {
    var switched = false;
    await register.run(() async {
      final setup = register.installation.value;
      final actor = register.operator.value;
      final scope = _currentScope;
      if (setup == null ||
          actor == null ||
          register.stage.value != RegisterStage.ready) {
        throw const FormatException('SIGN_IN_REQUIRED');
      }
      if (setup.profileId == profileId) {
        switched = true;
        return;
      }
      if (register.network.isTill) {
        throw const FormatException('PROFILE_PAIRED_TILL');
      }
      if (register.sales.hasTableMove) {
        throw const FormatException('SUBMIT_TABLE_CHANGE_FIRST');
      }
      PosApi? api;
      String? discovery;
      try {
        String token;
        if (password != null) {
          final authenticated = await _authenticatePassword(
            setup.apiOrigin,
            setup.businessSlug,
            actor.email,
            password,
          );
          api = authenticated.$1;
          discovery = token = authenticated.$2['token'] as String;
        } else {
          api = _apiFactory(setup.apiOrigin);
          final saved = await register.access.passwordSessionForOperator(
            actor.id,
          );
          if (saved == null) {
            throw const FormatException('PASSWORD_SESSION_REQUIRED');
          }
          token = saved;
        }
        final available = await api.pages(
          ApiEndpoint.profiles,
          'profiles',
          token,
        );
        if (_currentScope != scope) {
          throw const FormatException('SIGN_IN_REQUIRED');
        }
        final eligible = available
            .where((row) => row['branch_id'] == setup.branchId)
            .toList();
        _switchScope = scope;
        switchProfiles.assignAll(eligible);
        if (!eligible.any((row) => row['id'] == profileId)) {
          throw const FormatException('NO_PROFILES');
        }
        await _activateProfile(
          api,
          token,
          profileId,
          email: actor.email,
          slug: setup.businessSlug,
          expectedOperatorId: actor.id,
          destination: register.tab.value,
          keepSignInDeadline: password == null,
        );
        switched = true;
      } on PosApiError catch (error) {
        if (error.status == 401 && password == null) {
          throw const FormatException('PASSWORD_SESSION_REQUIRED');
        }
        rethrow;
      } finally {
        if (api != null) {
          if (discovery != null) await _logout(api, discovery);
          api.close();
        }
      }
    });
    return switched;
  }

  PosApi? _discoveryApi;
  String? _discoveryToken;
  String? _email;
  String? _slug;
  String? _loginIdentifier;

  /// Activate and join a store from a fresh login screen. Never trust QR
  /// metadata for authorization or use it to choose the authentication server.
  Future<void> pairFromLogin({required String code, required String label,
    required String identifier, required String password}) async {
    if (register.installation.value != null || register.network.isTill ||
        register.network.host != null) {
      throw const FormatException('STORE_ALREADY_CONFIGURED');
    }
    final invite = StoreInvitation.parse(code);
    final setup = invite.setup;
    if (setup == null) throw const FormatException('pairing_new_qr_required');
    if (label.trim().isEmpty || label.trim().length > 64) {
      throw const FormatException('pairing_name_required');
    }
    final selectedSlug = register.pendingBusiness?.slug ??
        register.businessRegisters?.slug;
    if (selectedSlug != null && selectedSlug != setup.businessSlug) {
      throw const FormatException('WRONG_PROFILE');
    }
    final (api, login, email) = await _authenticatePassword(
      activationOrigin, setup.businessSlug, identifier, password);
    final discovery = login['token'] as String?;
    try {
      if (login['business_id'] != setup.businessId ||
          login['business_slug'] != setup.businessSlug || discovery == null) {
        throw const FormatException('WRONG_PROFILE');
      }
      final available = await api.pages(ApiEndpoint.profiles, 'profiles', discovery);
      if (!available.any((p) => p['id'] == setup.profileId &&
          p['branch_id'] == setup.branchId)) {
        throw const FormatException('WRONG_PROFILE');
      }
      await _activateProfile(
        api,
        discovery,
        setup.profileId,
        email: email,
        slug: setup.businessSlug,
        loginIdentifier: identifier.trim(),
        pairing: invite,
        pairingLabel: label.trim(),
      );
      _clearDiscovery();
    } finally {
      if (discovery != null) await _logout(api, discovery);
      api.close();
    }
  }

  Future<void> signIn(
    String origin,
    String slug,
    String identifier,
    String password,
  ) => register.run(() async {
    final setup = register.installation.value;
    final (api, login, email) = await _authenticatePassword(
      origin,
      slug,
      identifier,
      password,
    );
    try {
      if (setup == null && login['businesses'] is List) {
        activationBusinesses.assignAll(jsonRows(login['businesses']));
        api.close();
        return;
      }
      final token = login['token'] as String;
      final businessSlug =
          setup?.businessSlug ?? login['business_slug'] as String;
      final available = await api.pages(
        ApiEndpoint.profiles,
        'profiles',
        token,
      );
      final eligible = available
          .where(
            (profile) =>
                setup == null || profile['branch_id'] == setup.branchId,
          )
          .toList();
      if (eligible.isEmpty && setup != null) {
        throw const PosApiError(
          403,
          'NO_PROFILES',
          'No available POS profile.',
        );
      }
      if (eligible.isEmpty) {
        final business = (
          id: login['business_id'] as String,
          slug: businessSlug,
          apiOrigin: api.origin.toString(),
        );
        await register.database.savePendingBusiness(business);
        register.pendingBusiness = business;
      }
      _clearDiscovery();
      _discoveryApi = api;
      _discoveryToken = token;
      _email = email;
      _slug = businessSlug;
      _loginIdentifier = identifier.trim();
      if (eligible.isEmpty) {
        register.stage.value = RegisterStage.needsPosProfile;
        return;
      }
      await _continueWithProfiles(eligible, remembered: setup?.profileId);
    } catch (_) {
      if (!identical(_discoveryApi, api)) api.close();
      rethrow;
    }
  });

  Future<void> _continueWithProfiles(
    List<Json> eligible, {
    String? remembered,
  }) async {
    profiles.assignAll(eligible);
    final automatic = eligible.any((profile) => profile['id'] == remembered)
        ? remembered
        : eligible.length == 1
        ? eligible.single['id'] as String
        : null;
    if (automatic == null) {
      register.stage.value = RegisterStage.selectProfile;
    } else {
      try {
        await _selectProfile(automatic);
      } catch (_) {
        // Keep discovery usable so an enrollment failure can be retried.
        register.stage.value = RegisterStage.selectProfile;
        rethrow;
      }
    }
  }

  bool get hasDiscoverySession => _discoveryToken != null;

  Future<void> _closingSetupAdmin = Future.value();

  Future<String?> setupAdminCode(String origin) async {
    await _closingSetupAdmin;
    final api = _discoveryApi;
    final token = _discoveryToken;
    if (api == null ||
        token == null ||
        register.stage.value != RegisterStage.needsPosProfile) {
      return null;
    }
    try {
      final grant = await api.request(
        ApiEndpoint.setupAdmin,
        method: 'POST',
        token: token,
        body: {'origin': origin},
      );
      final code = grant['code'];
      if (token == _discoveryToken &&
          code is String &&
          RegExp(r'^[a-f0-9]{64}$').hasMatch(code)) {
        return code;
      }
    } on PosApiError {
      // Expired activation or an older server: use Admin Control's own login.
    }
    return null;
  }

  Future<void> closeSetupAdmin() => _closingSetupAdmin = _revokeSetupAdmin();

  Future<void> _revokeSetupAdmin() async {
    final api = _discoveryApi;
    final token = _discoveryToken;
    if (api == null || token == null) return;
    try {
      await api.request(ApiEndpoint.setupAdmin, method: 'DELETE', token: token);
    } on PosApiError {
      // The server also bounds this admin session by the activation expiry.
    }
  }

  Future<void> checkForProfiles() => register.run(() async {
    final api = _discoveryApi;
    final token = _discoveryToken;
    if (api == null || token == null) {
      register.stage.value = RegisterStage.activation;
      return;
    }
    try {
      final available = await api.pages(
        ApiEndpoint.profiles,
        'profiles',
        token,
      );
      if (available.isEmpty) {
        register.message.value = 'setup_profiles_still_empty';
        return;
      }
      await _continueWithProfiles(available);
    } on PosApiError catch (error) {
      if (error.status != 401) rethrow;
      _clearDiscovery();
      register.stage.value = RegisterStage.activation;
      register.message.value = 'SIGN_IN_REQUIRED';
    }
  });

  Future<void> changeSetupBusiness() => register.run(() async {
    await register.database.clearPendingBusiness();
    final api = _discoveryApi;
    final token = _discoveryToken;
    try {
      if (api != null && token != null) await _logout(api, token);
    } finally {
      register.pendingBusiness = null;
      cancelSignIn();
    }
  });

  Future<(PosApi, Json, String)> _authenticatePassword(
    String origin,
    String slug,
    String identifier,
    String password,
  ) async {
    final account = identifier.trim();
    if (account.isEmpty || password.isEmpty) {
      throw const FormatException('FILL_SIGN_IN');
    }
    final setup = register.installation.value;
    final normalized = PosApi.normalizeAccount(account);
    final username = PosApi.isRegisteredIdentifier(normalized) ? null : account;
    if (setup == null && username != null) {
      throw const FormatException('OWNER_REQUIRED');
    }
    final api = _apiFactory(setup?.apiOrigin ?? origin);
    try {
      var email = username == null
          ? normalized
          : await register.access.resolveStaffEmail(api, username);
      Json login;
      try {
        login = await api.login(
          slug.trim(),
          email,
          password,
          username: username,
          activating: setup == null,
        );
      } on PosApiError catch (error) {
        // A staff username on an existing register can also look like a phone.
        if (setup == null ||
            username != null ||
            !normalized.startsWith('+') ||
            error.code != 'INVALID_CREDENTIALS') {
          rethrow;
        }
        email = await register.access.resolveStaffEmail(api, account);
        login = await api.login(
          slug.trim(),
          email,
          password,
          username: account,
        );
      }
      final expectedBusiness = setup?.businessId ?? register.pendingBusiness?.id;
      if (expectedBusiness != null && login['business_id'] != expectedBusiness) {
        throw const PosApiError(
          403,
          'WRONG_PROFILE',
          'This register belongs to another business.',
        );
      }
      return (api, login, email);
    } catch (_) {
      api.close();
      rethrow;
    }
  }

  Future<void> selectProfile(String profileId, {bool recoverPairing = false}) =>
      register.run(() => _selectProfile(profileId, recoverPairing: recoverPairing));

  Future<void> _selectProfile(String profileId, {bool recoverPairing = false}) async {
    final api = _discoveryApi;
    final discoveryToken = _discoveryToken;
    if (api == null || discoveryToken == null) {
      throw const PosApiError(
        401,
        'SIGN_IN_REQUIRED',
        'Sign in with your password again.',
      );
    }
    if (!profiles.any((profile) => profile['id'] == profileId)) {
      throw const FormatException('NO_PROFILES');
    }
    await _activateProfile(
      api,
      discoveryToken,
      profileId,
      email: _email!,
      slug: _slug!,
      loginIdentifier: _loginIdentifier,
      loginSelection: true,
      recoverPairing: recoverPairing,
    );
    await _logout(api, discoveryToken);
    _clearDiscovery();
    register.stage.value = RegisterStage.ready;
  }

  Future<void> _activateProfile(
    PosApi api,
    String token,
    String profileId, {
    required String email,
    required String slug,
    String? loginIdentifier,
    String? expectedOperatorId,
    int? destination,
    bool loginSelection = false,
    bool recoverPairing = false,
    StoreInvitation? pairing,
    String? pairingLabel,
    bool keepSignInDeadline = false,
  }) async {
    final previous = register.installation.value;
    final changingProfile = previous != null && previous.profileId != profileId;
    if (changingProfile) {
      if (register.network.isTill) {
        throw const FormatException('PROFILE_PAIRED_TILL');
      }
      await register.waitForRegisterRefresh();
      if (register.commandPending.value) {
        throw const FormatException('STORE_COMMAND_PENDING');
      }
      await register.sales.flushCart(persistCurrent: true);
    }
    final passwordExpiresAt = await _withProfileSession(
      api,
      token,
      profileId,
      email: email,
      slug: slug,
      pairing: pairing,
      pairingLabel: pairingLabel,
      loginSelection: loginSelection,
      recoverPairing: recoverPairing,
      beforeEnroll: (operatorId) async {
        if (expectedOperatorId != null &&
            (operatorId != expectedOperatorId ||
                register.operator.value?.id != expectedOperatorId ||
                register.installation.value?.profileId !=
                    previous?.profileId)) {
          throw const FormatException('WRONG_REGISTER_SESSION');
        }
      },
      finish: (operatorId, firstSignIn, isTill) async {
        final nextInstallation = await register.database.installation();
        final nextOperator = await register.database.operatorById(operatorId);
        final nextSnapshot = await register.database.readSnapshot(profileId);
        if (nextInstallation == null ||
            nextOperator == null ||
            nextSnapshot == null) {
          throw const PosApiError(
            409,
            'SYNC_REQUIRED',
            'Load the store profile.',
          );
        }
        if (changingProfile) {
          register.stage.value = RegisterStage.loading;
          register.sales.clearSession();
          register.pending.clear();
          register.heldBills.clear();
        }
        register.installation.value = nextInstallation;
        register.pendingBusiness = null;
        register.operator.value = nextOperator;
        register.applyProfileSnapshot(nextSnapshot);
        try {
          await register.refreshPinStaff();
          register.pinConfigured.value = await register.access.hasPin(
            operatorId,
          );
          await register.loadUserPermissions(operatorId);
          register.online.value = !isTill;
          await register.connectToApi(api.origin.toString());
          if (isTill) await register.refreshRegister();
          await register.sales.loadCart(register.operator.value!);
          register.tab.value = destination == null
              ? register.landingTab
              : destination == RegisterController.tablesTab &&
                    register.tableMode == 'disabled'
              ? RegisterController.sellTab
              : destination == RegisterController.sellTab &&
                    register.sales.needsTableSelection
              ? RegisterController.tablesTab
              : destination;
          register.offerPinSetup = firstSignIn;
        } finally {
          // Enrollment has committed a valid profile snapshot and credentials.
          // A later connection failure must not strand the register loading.
          if (changingProfile) register.stage.value = RegisterStage.ready;
        }
      },
    );
    if (loginIdentifier != null) {
      final businessId = register.installation.value!.businessId;
      try {
        await _saveLoginPreference(_accountKey(businessId), loginIdentifier);
      } catch (_) {
        // Sign-in succeeds even if the device cannot save the preference.
      }
    }
    await register.rememberSignIn(
      passwordExpiresAt: passwordExpiresAt,
      keepExistingDeadline: keepSignInDeadline,
    );
    register.stage.value = RegisterStage.ready;
  }

  Future<DateTime?> _withProfileSession(
    PosApi api,
    String discoveryToken,
    String profileId, {
    required String email,
    required String slug,
    Future<void> Function(String operatorId)? beforeEnroll,
    StoreInvitation? pairing,
    String? pairingLabel,
    bool loginSelection = false,
    bool recoverPairing = false,
    required Future<void> Function(
      String operatorId,
      bool firstSignIn,
      bool isTill,
    )
    finish,
  }) async {
    final session = await api.startSession(discoveryToken, profileId);
    final token = session['token'] as String;
    var enrolled = false;
    try {
      var isTill = register.network.isTill;
      var data = isTill
          ? {'context': await api.request(ApiEndpoint.context, token: token)}
          : await register.access.prepareProfile(api, token);
      if (jsonObject(jsonObject(data['context'])['profile'])['id'] !=
          profileId) {
        throw const FormatException('WRONG_PROFILE');
      }
      final operatorId =
          jsonObject(jsonObject(data['context'])['operator'])['id'] as String;
      if (pairing != null) {
        final expected = pairing.setup!;
        final context = jsonObject(data['context']);
        if (jsonObject(context['operator'])['role'] != 'owner') {
          throw const FormatException('OWNER_REQUIRED');
        }
        if (jsonObject(context['business'])['id'] != expected.businessId ||
            jsonObject(context['profile'])['branch_id'] != expected.branchId ||
            profileId != expected.profileId) {
          throw const FormatException('WRONG_PROFILE');
        }
      }
      if (beforeEnroll != null) await beforeEnroll(operatorId);
      final firstSignIn = !await register.access.hasSignedIn(operatorId);
      var forgetPairing = false;
      if (isTill) {
        try {
          await register.network.enroll(operatorId, token);
        } on PosApiError catch (error) {
          if (!loginSelection || error.status != 401 ||
              error.code != 'STORE_ACCESS_REQUIRED') {
            rethrow;
          }
          final context = jsonObject(data['context']);
          final setup = register.installation.value!;
          if (context['operator']['role'] != 'owner') {
            throw const FormatException('TILL_DISCONNECTED_OWNER_REQUIRED');
          }
          if (context['business']['id'] != setup.businessId ||
              context['profile']['branch_id'] != setup.branchId ||
              profileId != setup.profileId) {
            throw const FormatException('WRONG_PROFILE');
          }
          if (!recoverPairing) throw const FormatException('TILL_PAIRING_REJECTED');
          await register.network.checkDetachedTillCommands();
          data = await register.access.prepareProfile(api, token, context: context);
          isTill = false;
          forgetPairing = true;
        }
      }
      Future<void> enroll() => register.access.enroll(
        api: api,
        slug: slug,
        email: email,
        session: session,
        snapshot: data,
        updateSnapshot: !isTill,
        allowProfileSwitch: !isTill,
      );
      if (forgetPairing) {
        await register.database.transaction(() async {
          await register.network.checkDetachedTillCommands();
          await enroll();
          await register.network.removeTillSettings();
        });
        register.network.closeDetachedTill();
      } else if (pairing == null) {
        await enroll();
      } else {
        // A failed/expired invitation must not leave a standalone installation
        // behind. The DB setup and LAN pairing commit together.
        await register.database.transaction(() async {
          await enroll();
          await register.network.pair(code: pairing.encode(),
            label: pairingLabel!, operatorId: operatorId, posToken: token);
        });
        isTill = true;
      }
      enrolled = true;
      await finish(operatorId, firstSignIn, isTill);
      final expiresAt = session['expires_at'];
      return expiresAt is String ? DateTime.tryParse(expiresAt) : null;
    } catch (_) {
      if (!enrolled) await _logout(api, token);
      rethrow;
    }
  }

  /// Verifies the active cashier without switching users or replacing sessions.
  Future<void> verifyCurrentOperator({String? pin, String? password}) async {
    final actor = register.operator.value;
    final setup = register.installation.value;
    if (register.stage.value != RegisterStage.ready ||
        actor == null || actor.accessRevoked || setup == null) {
      throw const FormatException('SIGN_IN_REQUIRED');
    }
    if (pin != null) {
      await register.access.unlock(actor.id, pin);
    } else {
      final (api, login, _) = await _authenticatePassword(
        setup.apiOrigin, setup.businessSlug, actor.email, password ?? '',
      );
      final discovery = login['token'] as String;
      String? token;
      try {
        final session = await api.startSession(discovery, setup.profileId);
        token = session['token'] as String;
        final context = await api.request(ApiEndpoint.context, token: token);
        if (context['operator']?['id'] != actor.id ||
            context['business']?['id'] != setup.businessId ||
            context['profile']?['id'] != setup.profileId) {
          throw const FormatException('WRONG_REGISTER_SESSION');
        }
      } finally {
        try {
          if (token != null) await _logout(api, token);
        } finally {
          try {
            await _logout(api, discovery);
          } finally {
            api.close();
          }
        }
      }
    }
    if (register.stage.value != RegisterStage.ready ||
        register.operator.value?.id != actor.id ||
        register.operator.value?.accessRevoked != false ||
        register.installation.value != setup) {
      throw const FormatException('WRONG_REGISTER_SESSION');
    }
  }

  Future<bool> switchWithPassword(String identifier, String password) =>
      _switchUser((checkDraft) async {
        final setup = register.installation.value!;
        final (api, login, email) = await _authenticatePassword(
          setup.apiOrigin,
          setup.businessSlug,
          identifier,
          password,
        );
        final token = login['token'] as String;
        try {
          RegisterOperator? next;
          final expiresAt = await _withProfileSession(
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
          return (operator: next!, passwordExpiresAt: expiresAt);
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
        return (operator: next, passwordExpiresAt: null);
      });

  Future<bool> _switchUser(
    Future<({RegisterOperator operator, DateTime? passwordExpiresAt})> Function(
      Future<void> Function(String),
    )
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
          tab == RegisterController.sellTab && sales.needsTableSelection
          ? RegisterController.tablesTab
          : tab;
      final keepCart =
          destination == RegisterController.sellTab && sales.hasCartDraft;
      await sales.flushCart(persistCurrent: keepCart);
      final authenticated = await authenticate((operatorId) async {
        if (keepCart && actor.id != operatorId) {
          await register.database.cartDraftForHandoff(
            actor.id,
            operatorId,
            setup.profileId,
          );
        }
      });
      await register.applyOperatorSwitch(
        authenticated.operator,
        destination: destination,
        keepCart: keepCart,
      );
      await register.rememberSignIn(
        passwordExpiresAt: authenticated.passwordExpiresAt,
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
    await register.loadSignedInOperator(current, cached);
    await register.rememberSignIn();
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
    _loginIdentifier = null;
    profiles.clear();
    activationBusinesses.clear();
  }

  @override
  void onClose() {
    _clearDiscovery();
    super.onClose();
  }
}
