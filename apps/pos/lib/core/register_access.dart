import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_endpoint.dart';
import 'document_numbers.dart';
import 'pin_derivation.dart';
import 'pos_api.dart';
import 'pos_device_key.dart';
import 'register_database.dart';

class RegisterVault {
  const RegisterVault(this.storage, this.prefix);

  final FlutterSecureStorage storage;
  final String prefix;

  Future<String?> read({required String key}) =>
      storage.read(key: '$prefix$key');
  Future<void> write({required String key, required String? value}) =>
      storage.write(key: '$prefix$key', value: value);
  Future<void> delete({required String key}) =>
      storage.delete(key: '$prefix$key');
}

class RegisterAccess {
  RegisterAccess(
    this.database, {
    FlutterSecureStorage vault = const FlutterSecureStorage(),
    String vaultPrefix = '',
  }) : vault = RegisterVault(vault, vaultPrefix);

  final RegisterDatabase database;
  final RegisterVault vault;
  Future<PosDeviceKey>? _deviceKey;
  final _sessionWrites = <String, Future<void>>{};
  static const _rememberedSignInKey = 'emenu.pos.login.session';

  Future<void> saveRememberedSignIn(
    RegisterInstallation setup,
    String operatorId,
    DateTime expiresAt,
  ) => vault.write(
    key: _rememberedSignInKey,
    value: jsonEncode({
      'operator_id': operatorId,
      'business_id': setup.businessId,
      'profile_id': setup.profileId,
      'api_origin': setup.apiOrigin,
      'expires_at': expiresAt.toUtc().toIso8601String(),
    }),
  );

  Future<({String operatorId, DateTime expiresAt})?> rememberedSignIn(
    RegisterInstallation setup,
  ) async {
    final raw = await vault.read(key: _rememberedSignInKey);
    if (raw == null) return null;
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (data is! Map ||
        data['business_id'] != setup.businessId ||
        data['profile_id'] != setup.profileId ||
        data['api_origin'] != setup.apiOrigin ||
        data['operator_id'] is! String ||
        data['expires_at'] is! String) {
      return null;
    }
    final expiresAt = DateTime.tryParse(data['expires_at'] as String);
    return expiresAt == null
        ? null
        : (operatorId: data['operator_id'] as String, expiresAt: expiresAt);
  }

  Future<void> forgetRememberedSignIn() =>
      vault.delete(key: _rememberedSignInKey);

  String _key(String operatorId) => 'emenu.pos.operator.$operatorId';
  static const _sessionHomeKey = 'emenu.pos.session.home-profile';
  String _passwordKey(String id, String profile) =>
      'emenu.pos.password.session.$id.$profile';

  Future<String?> _sessionHome() async =>
      await vault.read(key: _sessionHomeKey) ??
      (await database.installation())?.profileId;
  String _deviceSessionKey(String id, [String? otherProfile]) =>
      'emenu.pos.device.session.$id${otherProfile == null ? '' : '.$otherProfile'}';
  String _pairedSessionKey(String id, String? otherProfile) =>
      'emenu.pos.store.session.$id${otherProfile == null ? '' : '.$otherProfile'}';

  Future<Json> prepareProfile(
    PosApi api,
    String token, {
    Json? context,
    bool enablingStore = false,
  }) async {
    final profileContext = await _readProfileContext(api, token, context);
    final profile = jsonObject(profileContext['profile']);
    final config = jsonObject(profile['config'] ?? {});
    final selectedIds = config['selected_ids'] as List?;
    // The unscoped request still respects the menus assigned to the profile.
    final menuId = selectedIds != null && selectedIds.length > 1
        ? null
        : defaultCatalogMenuId(profileContext);
    final responses = await Future.wait<Object>([
      api.catalog(token, menuId: menuId),
      api.pages(ApiEndpoint.tables, 'tables', token),
      api.pages(ApiEndpoint.customers, 'customers', token),
    ]);
    await _refreshProfileNumbering(
      api,
      token,
      profileContext,
      enablingStore: enablingStore,
    );
    return _normalizeProfile(api, {
      'context': profileContext,
      'catalog': responses[0],
      'tables': responses[1],
      'customers': responses[2],
    });
  }

  Future<Json> prepareProfileReload(
    PosApi api,
    String token,
    ProfileReload scope,
  ) async {
    if (scope == ProfileReload.catalog) {
      return {'catalog': await api.catalog(token)};
    }
    final context = await _readProfileContext(api, token, null);
    final tables = await api.pages(ApiEndpoint.tables, 'tables', token);
    await _refreshProfileNumbering(api, token, context);
    return _normalizeProfile(api, {'context': context, 'tables': tables});
  }

  Future<Json> _readProfileContext(
    PosApi api,
    String token,
    Json? context,
  ) async {
    var profileContext =
        context ?? await api.request(ApiEndpoint.context, token: token);
    final receipt = (profileContext['profile'] as Map?)?['config']?['pos_receipt'];
    if (receipt is Map && profileContext['read_only'] != true &&
        {'owner','manager'}.contains(profileContext['operator']?['role']) &&
        [receipt,...jsonRows(receipt['variants'])].any((row) =>
            row['logo_png'] is String || row['bank_qr_png'] is String)) {
      // Keep the fetched legacy snapshot usable offline if migration is interrupted.
      try {
        await api.request('${ApiEndpoint.posReceiptSettings}/migrate-images', method:'POST',token:token);
        profileContext = await api.request(ApiEndpoint.context,token:token);
      } on PosApiError catch (error) {
        if (error.status == 409) {
          profileContext = await api.request(ApiEndpoint.context, token: token);
        } else if (!error.transient && error.status != 404 && error.status != 403) {
          rethrow;
        }
      }
    }
    return profileContext;
  }

  Future<void> _refreshProfileNumbering(
    PosApi api,
    String token,
    Json profileContext, {
    bool enablingStore = false,
  }) async {
    if ((profileContext['document_numbering'] as Map?)?['series'] != null &&
        (enablingStore || await database.storeOperatingState() != null)) {
      await refreshDocumentRanges(
        database,
        api,
        token,
        profileContext,
        storeOperations: true,
      );
    }
  }

  Future<Json> _normalizeProfile(PosApi api, Json snapshot) =>
      database.normalizeReceiptSnapshot(snapshot, assetScope: {
        '_api_origin': api.origin.origin,
        '_business_id': snapshot['context']?['business']?['id'],
      });

  Future<void> enroll({
    required PosApi api,
    required String slug,
    required String email,
    String? pin,
    required Json session,
    required Json snapshot,
    bool updateSnapshot = true,
    bool allowProfileSwitch = false,
  }) async {
    if (pin != null && !RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const FormatException('Enter a 6-digit PIN.');
    }
    final context = jsonObject(snapshot['context']);
    final business = jsonObject(context['business']);
    final profile = jsonObject(context['profile']);
    final operator = jsonObject(context['operator']);
    final role = operator['role'] as String;
    final installation = await database.installation();
    if (installation == null && role != 'owner') {
      throw const PosApiError(
        403,
        'OWNER_REQUIRED',
        'The business owner must set up this register.',
      );
    }
    if (installation != null &&
        (business['id'] != installation.businessId ||
            (!allowProfileSwitch && profile['id'] != installation.profileId) ||
            profile['branch_id'] != installation.branchId)) {
      throw const PosApiError(
        403,
        'WRONG_PROFILE',
        'Select the profile configured on this register.',
      );
    }

    final profileId = profile['id'] as String;
    // Keep legacy credentials tied to their original profile after switching.
    if (await vault.read(key: _sessionHomeKey) == null) {
      await vault.write(
        key: _sessionHomeKey,
        value: installation?.profileId ?? profileId,
      );
    }
    final otherProfile = await _otherProfile(profileId);

    final operatorId = operator['id'] as String;
    if (updateSnapshot && _supportsDeviceSessions(context)) {
      await _enrollDevice(
        api,
        operatorId,
        session['token'] as String,
        session,
        otherProfile: otherProfile,
      );
    }
    final key = _key(operatorId);
    final previous = await vault.read(key: key);
    final existing = previous == null ? null : jsonObject(jsonDecode(previous));
    final legacyProfile =
        existing?['profile_id'] as String? ?? await _sessionHome();
    if (existing != null &&
        legacyProfile != null &&
        legacyProfile != profileId) {
      final legacyKey = _passwordKey(operatorId, legacyProfile);
      if (await vault.read(key: legacyKey) == null) {
        await vault.write(
          key: legacyKey,
          value: jsonEncode({
            'token': existing['token'],
            'expires_at': existing['expires_at'],
          }),
        );
      }
    }
    final passwordKey = _passwordKey(operatorId, profileId);
    final previousPassword = await vault.read(key: passwordKey);
    final pinSecret = pin == null
        ? {
            if (existing?['salt'] case final String salt) 'salt': salt,
            if (existing?['verifier'] case final String hash) 'verifier': hash,
          }
        : await _pinSecret(pin);
    await vault.write(
      key: key,
      value: jsonEncode({
        ...pinSecret,
        'token': session['token'],
        'expires_at': session['expires_at'],
        'profile_id': profileId,
      }),
    );
    try {
      await vault.write(
        key: passwordKey,
        value: jsonEncode({
          'token': session['token'],
          'expires_at': session['expires_at'],
        }),
      );
      await database.transaction(() async {
        if (installation == null) {
          await database
              .into(database.registerInstallations)
              .insert(
                RegisterInstallationsCompanion.insert(
                  apiOrigin: api.origin.toString(),
                  businessSlug: slug,
                  businessId: business['id'] as String,
                  branchId: profile['branch_id'] as String,
                  profileId: profile['id'] as String,
                ),
              );
          await database.clearPendingBusiness();
        } else if (installation.profileId != profileId) {
          // Pin legacy records to the old profile before changing the active one.
          await (database.update(
            database.storeDevices,
          )..where((row) => row.profileId.isNull())).write(
            StoreDevicesCompanion(profileId: Value(installation.profileId)),
          );
          await (database.update(
            database.registerCommands,
          )..where((row) => row.profileId.isNull())).write(
            RegisterCommandsCompanion(profileId: Value(installation.profileId)),
          );
          await (database.update(
            database.storeOperatingEvents,
          )..where((row) => row.profileId.isNull())).write(
            StoreOperatingEventsCompanion(
              profileId: Value(installation.profileId),
            ),
          );
          await (database.update(
            database.registerInstallations,
          )..where((row) => row.id.equals(installation.id))).write(
            RegisterInstallationsCompanion(profileId: Value(profileId)),
          );
        }
        await database
            .into(database.registerOperators)
            .insertOnConflictUpdate(
              RegisterOperatorsCompanion.insert(
                id: operatorId,
                email: email.trim().toLowerCase(),
                displayName: operator['name'] as String,
                role: role,
                failedPins: const Value(0),
                blockedUntil: const Value(null),
                accessRevoked: const Value(false),
              ),
            );
        await database.saveOperatorPermissions(
          profile['id'] as String,
          operator,
        );
        if (updateSnapshot) {
          await database.saveSnapshot(profile['id'] as String, snapshot);
        }
        await database.retryAfterSignIn(
          operatorId,
          profileId: profile['id'] as String,
        );
      });
    } catch (_) {
      if (previousPassword == null) {
        await vault.delete(key: passwordKey);
      } else {
        await vault.write(key: passwordKey, value: previousPassword);
      }
      if (previous == null) {
        await vault.delete(key: key);
      } else {
        await vault.write(key: key, value: previous);
      }
      rethrow;
    }
  }

  Future<Json> _pinSecret(String pin) async {
    final random = Random.secure();
    final salt = List<int>.generate(32, (_) => random.nextInt(256));
    return {
      'salt': base64Encode(salt),
      'verifier': base64Encode(await deriveRegisterPin(pin, salt)),
    };
  }

  Future<bool> hasSignedIn(String operatorId) async =>
      await _secret(operatorId) != null;

  Future<bool> hasPin(String operatorId) async {
    final secret = await _secret(operatorId);
    return secret?['salt'] is String && secret?['verifier'] is String;
  }

  Future<void> configurePin(String operatorId, String pin) async {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const FormatException('PIN_MATCH');
    }
    final key = _key(operatorId);
    final previous = await vault.read(key: key);
    if (previous == null) throw _signInRequired;
    await vault.write(
      key: key,
      value: jsonEncode({
        ...jsonObject(jsonDecode(previous)),
        ...await _pinSecret(pin),
      }),
    );
    await (database.update(
      database.registerOperators,
    )..where((row) => row.id.equals(operatorId))).write(
      const RegisterOperatorsCompanion(
        failedPins: Value(0),
        blockedUntil: Value(null),
      ),
    );
  }

  Future<Json?> _secret(String operatorId) async {
    final raw = await vault.read(key: _key(operatorId));
    return raw == null ? null : jsonObject(jsonDecode(raw));
  }

  Future<String?> passwordSessionForOperator(String operatorId) async {
    final profile = (await database.installation())?.profileId;
    return profile == null
        ? _validToken(await _secret(operatorId))
        : _passwordToken(operatorId, profile);
  }

  Future<String?> _passwordToken(String id, String profile) async {
    final stored = await vault.read(key: _passwordKey(id, profile));
    if (stored != null) return _validToken(jsonObject(jsonDecode(stored)));
    final legacy = await _secret(id);
    return (legacy?['profile_id'] ?? await _sessionHome()) == profile
        ? _validToken(legacy)
        : null;
  }

  Future<bool> hasProfileAccess(String id) async {
    final profile = (await database.installation())?.profileId;
    if (profile == null) return false;
    final device = await vault.read(
      key: _deviceSessionKey(id, await _otherProfile(profile)),
    );
    if (device != null && jsonObject(jsonDecode(device))['revoked'] == true) {
      return false;
    }
    if (await vault.read(key: _passwordKey(id, profile)) != null) return true;
    final legacy = await _secret(id);
    return legacy != null &&
        (legacy['profile_id'] ?? await _sessionHome()) == profile;
  }

  Future<String> resolveStaffEmail(PosApi api, String username) async {
    final operators = await database.operators();
    for (final actor in operators) {
      if (actor.accessRevoked ||
          (actor.role != 'owner' && actor.role != 'manager')) {
        continue;
      }
      try {
        return await withSession(
          api,
          actor.id,
          (token) => api.resolveUsername(username, token),
        );
      } on PosApiError catch (error) {
        if (error.status == 404) {
          throw const PosApiError(
            401,
            'INVALID_CREDENTIALS',
            'Check the staff username and password.',
          );
        }
        if (error.status != 401 && error.status != 403) rethrow;
      }
    }
    throw const PosApiError(
      401,
      'USERNAME_SETUP_SIGN_IN',
      'An owner or manager must sign in with a password on this till.',
    );
  }

  Future<void> adoptDeviceSession(
    PosApi api,
    String operatorId,
    Json context,
  ) async {
    final otherProfile = await _otherProfile(null);
    if (!_supportsDeviceSessions(context) ||
        await vault.read(key: _deviceSessionKey(operatorId, otherProfile)) !=
            null) {
      return;
    }
    final token = await passwordSessionForOperator(operatorId);
    if (token != null) {
      await _enrollDevice(
        api,
        operatorId,
        token,
        null,
        otherProfile: otherProfile,
      );
    }
  }

  Future<void> rememberPairedSession(
    PosApi api,
    Json context,
    String token,
  ) async {
    final operatorId = jsonObject(context['operator'])['id'] as String;
    final profileId = jsonObject(context['profile'])['id'] as String;
    final otherProfile = await _otherProfile(profileId);
    if (_supportsDeviceSessions(context)) {
      await _enrollDevice(
        api,
        operatorId,
        token,
        null,
        otherProfile: otherProfile,
      );
    } else {
      await vault.write(
        key: _pairedSessionKey(operatorId, otherProfile),
        value: token,
      );
    }
    await database.retryAfterSignIn(operatorId, profileId: profileId);
  }

  Future<String?> _otherProfile(String? profileId) async {
    final selected = profileId ?? (await database.installation())?.profileId;
    return selected == await _sessionHome() ? null : selected;
  }

  Future<String?> tokenForOperator(
    PosApi api,
    String operatorId, {
    String? rejectedToken,
    String? profileId,
  }) async {
    final otherProfile = await _otherProfile(profileId);
    final key = _deviceSessionKey(operatorId, otherProfile);
    return _serializeSession(key, () async {
      final stored = await vault.read(key: key);
      if (stored == null) {
        final legacy =
            await _passwordToken(
              operatorId,
              (otherProfile ?? await _sessionHome())!,
            ) ??
            await vault.read(key: _pairedSessionKey(operatorId, otherProfile));
        return legacy == rejectedToken ? null : legacy;
      }
      final session = jsonObject(jsonDecode(stored));
      if (session['revoked'] == true) return null;
      final cached = _validToken(session);
      final fresh = _validToken(session, minimum: const Duration(minutes: 2));
      if (fresh != null && fresh != rejectedToken) return fresh;
      final credential = session['credential_id'] as String;
      try {
        final response = await api.request(
          ApiEndpoint.deviceSession,
          method: 'POST',
          body: await (await _signingKey()).proof(credential),
        );
        final setup = await database.installation();
        if (setup == null ||
            response['profile_id'] != (otherProfile ?? await _sessionHome()) ||
            response['user_id'] != operatorId) {
          throw const PosApiError(
            409,
            'WRONG_REGISTER_SESSION',
            'Wrong device session.',
          );
        }
        await vault.write(
          key: key,
          value: jsonEncode({...response, 'credential_id': credential}),
        );
        return response['token'] as String;
      } on PosApiError catch (error) {
        if (error.code == 'INVALID_DEVICE_CREDENTIAL') {
          await _revokeAccess(operatorId, otherProfile, session);
          return null;
        }
        if (cached != null && cached != rejectedToken && error.transient) {
          return cached;
        }
        rethrow;
      }
    });
  }

  Future<T> withSession<T>(
    PosApi api,
    String operatorId,
    Future<T> Function(String token) request, {
    String? profileId,
  }) async {
    final token = await tokenForOperator(api, operatorId, profileId: profileId);
    if (token == null) throw _signInRequired;
    try {
      try {
        return await request(token);
      } on PosApiError catch (error) {
        if (error.status != 401) rethrow;
        final renewed = await tokenForOperator(
          api,
          operatorId,
          rejectedToken: token,
          profileId: profileId,
        );
        if (renewed == null) throw _signInRequired;
        return await request(renewed);
      }
    } on PosApiError catch (error) {
      if (error.code == 'PROFILE_ACCESS_REVOKED') {
        final otherProfile = await _otherProfile(profileId);
        await _serializeSession(
          _deviceSessionKey(operatorId, otherProfile),
          () => _revokeAccess(operatorId, otherProfile),
        );
      }
      rethrow;
    }
  }

  Future<void> _revokeAccess(
    String id,
    String? otherProfile, [
    Json? session,
  ]) async {
    await database.revokeOperatorAccess(
      id,
      profileId: otherProfile ?? await _sessionHome(),
    );
    await vault.write(
      key: _deviceSessionKey(id, otherProfile),
      value: jsonEncode({...?session, 'revoked': true}),
    );
  }

  Future<void> _enrollDevice(
    PosApi api,
    String id,
    String token,
    Json? localSession, {
    String? otherProfile,
  }) => _serializeSession(_deviceSessionKey(id, otherProfile), () async {
    final reply = await api.request(
      ApiEndpoint.devices,
      method: 'POST',
      token: token,
      body: await (await _signingKey()).descriptor(
        'ePOS ${Platform.operatingSystem}',
      ),
    );
    if (reply['user_id'] != id || reply['id'] is! String) {
      throw const PosApiError(
        409,
        'WRONG_REGISTER_SESSION',
        'Wrong device credential.',
      );
    }
    await vault.write(
      key: _deviceSessionKey(id, otherProfile),
      value: jsonEncode({
        'credential_id': reply['id'],
        'token': localSession?['token'],
        'expires_at': localSession?['expires_at'],
      }),
    );
  });

  Future<PosDeviceKey> _signingKey() async {
    try {
      return await (_deviceKey ??= _loadSigningKey());
    } catch (_) {
      _deviceKey = null;
      rethrow;
    }
  }

  Future<PosDeviceKey> _loadSigningKey() async {
    const vaultKey = 'emenu.pos.device.signing';
    final previous = await vault.read(key: vaultKey);
    if (previous != null) {
      return PosDeviceKey.fromJson(jsonObject(jsonDecode(previous)));
    }
    final device = PosDeviceKey.generate();
    await vault.write(key: vaultKey, value: jsonEncode(device.toJson()));
    return device;
  }

  Future<T> _serializeSession<T>(String id, Future<T> Function() work) {
    final next = (_sessionWrites[id] ?? Future<void>.value()).then(
      (_) => work(),
    );
    final tail = next.then<void>((_) {}, onError: (Object _) {});
    _sessionWrites[id] = tail;
    unawaited(
      tail.whenComplete(() {
        if (identical(_sessionWrites[id], tail)) _sessionWrites.remove(id);
      }),
    );
    return next;
  }

  bool _supportsDeviceSessions(Json context) =>
      (context['capabilities'] as Map?)?['device_sessions'] == true;

  String? _validToken(Json? session, {Duration minimum = Duration.zero}) {
    final expires = DateTime.tryParse(session?['expires_at'] as String? ?? '');
    final token = session?['token'] as String?;
    return expires?.isAfter(DateTime.now().add(minimum)) == true ? token : null;
  }

  Future<RegisterOperator> unlock(String operatorId, String pin) async {
    final operator = await database.operatorById(operatorId);
    if (operator == null || !RegExp(r'^\d{6}$').hasMatch(pin)) {
      throw const FormatException('Enter a 6-digit PIN.');
    }
    if (operator.accessRevoked || !await hasProfileAccess(operatorId)) {
      throw _signInRequired;
    }
    if (operator.blockedUntil?.isAfter(DateTime.now()) ?? false) {
      throw const PosApiError(
        403,
        'PIN_LOCKED',
        'Wait before retrying, or sign in with your password.',
      );
    }
    final data = await _secret(operatorId);
    if (data?['salt'] is! String || data?['verifier'] is! String) {
      throw const PosApiError(
        401,
        'SIGN_IN_REQUIRED',
        'Sign in with your password again.',
      );
    }
    final expected = base64Decode(data!['verifier'] as String);
    final actual = await deriveRegisterPin(pin, base64Decode(data['salt'] as String));
    var difference = expected.length ^ actual.length;
    for (var i = 0; i < expected.length && i < actual.length; i++) {
      difference |= expected[i] ^ actual[i];
    }
    final attempts = difference == 0 ? 0 : operator.failedPins + 1;
    await (database.update(
      database.registerOperators,
    )..where((row) => row.id.equals(operatorId))).write(
      RegisterOperatorsCompanion(
        failedPins: Value(attempts >= 5 ? 0 : attempts),
        blockedUntil: Value(
          attempts >= 5
              ? DateTime.now().toUtc().add(const Duration(minutes: 5))
              : null,
        ),
      ),
    );
    if (difference != 0) {
      throw const PosApiError(401, 'INVALID_PIN', 'Incorrect PIN.');
    }
    return operator;
  }

  static const _signInRequired = PosApiError(
    401,
    'SIGN_IN_REQUIRED',
    'Sign in with your password again.',
  );
}
