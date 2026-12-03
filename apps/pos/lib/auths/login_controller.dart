import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:get/get.dart';

import '../core/register_database.dart' show RegisterOperator;
import '../features/register/register_controller.dart';
import 'login_service.dart';

class LoginController extends GetxController {
  LoginController(this.service);

  static const pinLength = 6;

  final LoginService service;
  final activationBusiness = RxnString();
  final _businessNames = <String, String>{}.obs;
  final _businessNamesLoading = <String>{};
  final account = TextEditingController();
  final password = TextEditingController();
  final pin = TextEditingController();
  final staffId = RxnString();
  final profileId = RxnString();
  final usePassword = false.obs;
  Worker? _stageWorker;
  Worker? _installationWorker;
  String? _staffBusinessId;
  String? _accountBusinessId;
  int _staffRevision = 0;
  int _methodRevision = 0;
  int _accountRevision = 0;
  bool _unlocking = false;
  String _previousPin = '';

  RegisterController get register => service.register;
  bool get busy => register.busy.value;
  String? get businessSlug =>
      register.installation.value?.businessSlug ??
      register.pendingBusiness?.slug ??
      register.businessRegisters?.slug;

  String? get _businessId =>
      register.installation.value?.businessId ?? register.pendingBusiness?.id;

  bool get _canPrefillAccount =>
      register.stage.value == RegisterStage.locked ||
      register.stage.value == RegisterStage.activation;

  bool get canSwitchBusiness =>
      register.openBusiness != null && businessSlug != null && !choosingProfile;

  String businessLabel(String slug) => _businessNames[slug] ?? slug;

  void _loadBusinessNames() {
    for (final slug in {
      if (businessSlug case final String current) current,
      ...?register.businessRegisters?.alternatives,
    }) {
      if (_businessNamesLoading.add(slug)) unawaited(_loadBusinessName(slug));
    }
  }

  Future<void> _loadBusinessName(String slug) async {
    try {
      final name = await service.businessDisplayName(slug);
      if (name != null && !isClosed) _businessNames[slug] = name;
    } catch (_) {
      // The slug remains available when the display name cannot be loaded.
    } finally {
      _businessNamesLoading.remove(slug);
    }
  }

  Future<void> switchBusiness(
    String slug, {
    String? identifier,
    String? password,
  }) async {
    final registers = register.businessRegisters;
    final current = businessSlug;
    final open = register.openBusiness;
    if (busy ||
        !canSwitchBusiness ||
        registers == null ||
        current == null ||
        open == null) {
      return;
    }
    final origin =
        register.installation.value?.apiOrigin ??
        register.pendingBusiness?.apiOrigin ??
        registers.origin ??
        service.activationOrigin;
    register.busy.value = true;
    register.message.value = null;
    late final RegisterController target;
    try {
      final next = await registers.resolve(slug, current, origin);
      target = registers.isActive(next.key)
          ? register
          : await open(next.key, next.slug, origin);
    } catch (error) {
      if (!isClosed) register.showError(error);
      return;
    } finally {
      if (!isClosed) register.busy.value = false;
    }
    if (identifier == null ||
        password == null ||
        target.isClosed ||
        target.busy.value) {
      return;
    }
    if (!const {
      RegisterStage.locked,
      RegisterStage.activation,
      RegisterStage.needsPosProfile,
    }.contains(target.stage.value)) {
      return;
    }
    final login = identical(target, register)
        ? this
        : Get.find<LoginController>();
    if (!identical(login.register, target)) return;
    login._methodRevision++;
    login.usePassword.value = true;
    login.account.text = identifier;
    login.password.clear();
    login.resetBusinessSelection();
    await login._signIn(identifier, password);
  }

  bool get choosingProfile =>
      register.stage.value == RegisterStage.selectProfile;
  bool get needsPosProfile =>
      register.stage.value == RegisterStage.needsPosProfile;
  bool get showPassword =>
      register.installation.value == null ||
      usePassword.value ||
      pinStaff.isEmpty;
  List<RegisterOperator> get pinStaff =>
      register.staff.where((user) => user.role != 'owner').toList();
  String get title => needsPosProfile
      ? 'setup_no_profiles'
      : choosingProfile
      ? 'select_profile'
      : register.installation.value == null
      ? 'activate'
      : 'sign_in';

  String? get selectedStaffId {
    final selected = staffId.value;
    final staff = pinStaff;
    return staff.any((user) => user.id == selected)
        ? selected
        : staff.firstOrNull?.id;
  }

  String? get selectedProfileId {
    final selected = profileId.value ?? register.installation.value?.profileId;
    return service.profiles.any((profile) => profile['id'] == selected)
        ? selected
        : service.profiles.firstOrNull?['id'] as String?;
  }

  @override
  void onInit() {
    super.onInit();
    _resetForm(prefill: true);
    _loadBusinessNames();
    pin.addListener(_pinChanged);
    unawaited(_loadLoginMethod());
    _installationWorker = ever(register.installation, (_) {
      unawaited(_loadSelectedStaff());
      _loadBusinessNames();
      if (_canPrefillAccount && _businessId != _accountBusinessId) {
        _accountBusinessId = _businessId;
        _accountRevision++;
        account.clear();
        password.clear();
        unawaited(_prefillAccount());
      }
    });
    unawaited(_loadSelectedStaff());
    _stageWorker = ever(register.stage, (stage) {
      if (stage == RegisterStage.ready) {
        _resetForm();
      } else if (stage == RegisterStage.locked ||
          stage == RegisterStage.activation) {
        _resetForm(prefill: true);
        _loadBusinessNames();
      } else if (stage == RegisterStage.selectProfile) {
        profileId.value = null;
      } else if (stage == RegisterStage.needsPosProfile) {
        _loadBusinessNames();
      }
    });
  }

  Future<void> _loadLoginMethod() async {
    final revision = _methodRevision;
    try {
      final saved = await service.prefersPasswordLogin();
      if (!isClosed && revision == _methodRevision) usePassword.value = saved;
    } catch (_) {
      // PIN remains the default when a preference has not been stored yet.
    }
  }

  void _rememberLoginMethod(bool password) {
    _methodRevision++;
    unawaited(
      service.rememberLoginMethod(password: password).catchError((
        Object error,
      ) {
        if (!isClosed) register.showError(error);
      }),
    );
  }

  void _pinChanged() {
    final entered = pin.text;
    if (_previousPin == entered) return;
    _previousPin = entered;
    if (!RegExp(r'^\d{6}$').hasMatch(entered)) return;
    final selected = selectedStaffId;
    scheduleMicrotask(() {
      if (!isClosed &&
          !_unlocking &&
          !busy &&
          !showPassword &&
          register.stage.value == RegisterStage.locked &&
          selectedStaffId == selected &&
          pin.text == entered) {
        unawaited(unlock());
      }
    });
  }

  void resetBusinessSelection() {
    activationBusiness.value = null;
    service.activationBusinesses.clear();
  }

  void accountChanged(String _) {
    _accountRevision++;
    if (register.installation.value == null) resetBusinessSelection();
  }

  static const _registrationPage = 'https://angkor-emenu.pages.dev/#register';

  Future<void> openRegistration() => _openPublicPage(
    const String.fromEnvironment(
      'POS_REGISTER_URL',
      defaultValue: _registrationPage,
    ),
  );

  Future<void> openLoginHelp() => _openPublicPage(
    const String.fromEnvironment(
      'POS_REGISTER_URL',
      defaultValue: kDebugMode ? 'http://localhost:5175' : _registrationPage,
    ),
    loginHelp: true,
  );

  Future<void> _openPublicPage(String address, {bool loginHelp = false}) async {
    final uri = Uri.tryParse(address.trim());
    final local = const {'localhost', '127.0.0.1', '::1'}.contains(uri?.host);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        !(uri.scheme == 'https' || (local && uri.scheme == 'http'))) {
      register.message.value = loginHelp
          ? 'LOGIN_HELP_UNAVAILABLE'
          : 'REGISTRATION_URL_INVALID';
      return;
    }
    final destination = loginHelp ? uri.resolve('/help') : uri;
    final openError = loginHelp
        ? 'LOGIN_HELP_UNAVAILABLE'
        : 'REGISTRATION_BROWSER_FAILED';
    try {
      final opened = await launchUrl(
        destination,
        mode: LaunchMode.externalApplication,
      );
      if (!opened && !isClosed) {
        register.message.value = openError;
      }
    } catch (_) {
      if (!isClosed) register.message.value = openError;
    }
  }

  Future<void> signIn() => _signIn(account.text, password.text);

  Future<void> _signIn(String identifier, String secret) async {
    if (busy) return;
    final setup = register.installation.value;
    final businessSlug =
        setup?.businessSlug ??
        activationBusiness.value ??
        register.pendingBusiness?.slug ??
        register.businessRegisters?.slug ??
        '';
    if (service.activationBusinesses.isNotEmpty && businessSlug.isEmpty) return;
    await service.signIn(
      setup?.apiOrigin ??
          register.pendingBusiness?.apiOrigin ??
          register.businessRegisters?.origin ??
          service.activationOrigin,
      businessSlug,
      identifier,
      secret,
    );
    if (!isClosed && service.activationBusinesses.isEmpty) password.clear();
  }

  Future<void> selectProfile() async {
    final selected = selectedProfileId;
    if (busy || selected == null) return;
    await service.selectProfile(selected);
  }

  Future<void> changeSetupBusiness() async {
    await service.changeSetupBusiness();
    if (!isClosed && register.pendingBusiness == null) _resetForm();
  }

  void cancelProfileSelection() {
    if (busy) return;
    profileId.value = null;
    pin.clear();
    service.cancelSignIn();
  }

  void selectStaff(String? id) {
    if (busy || id == null || !pinStaff.any((user) => user.id == id)) {
      return;
    }
    _staffRevision++;
    pin.clear();
    staffId.value = id;
    final businessId = register.installation.value?.businessId;
    if (businessId != null) {
      unawaited(
        service.rememberSelectedStaff(businessId, id).catchError((
          Object error,
        ) {
          if (!isClosed) register.showError(error);
        }),
      );
    }
  }

  Future<void> _loadSelectedStaff() async {
    final businessId = register.installation.value?.businessId;
    if (_staffBusinessId == businessId) return;
    _staffBusinessId = businessId;
    final revision = ++_staffRevision;
    pin.clear();
    staffId.value = null;
    if (businessId == null) return;
    try {
      final saved = await service.lastSelectedStaff(businessId);
      if (!isClosed && revision == _staffRevision && pin.text.isEmpty) {
        staffId.value = saved;
      }
    } catch (_) {
      // The picker defaults to the first available staff member.
    }
  }

  void selectProfileId(String? id) {
    if (!busy) profileId.value = id;
  }

  void showPasswordLogin() {
    if (busy) return;
    pin.clear();
    usePassword.value = true;
    _rememberLoginMethod(true);
  }

  void showPinLogin() {
    if (busy) return;
    password.clear();
    usePassword.value = false;
    _rememberLoginMethod(false);
  }

  Future<void> unlock() async {
    final selected = selectedStaffId;
    if (busy ||
        _unlocking ||
        selected == null ||
        !RegExp(r'^\d{6}$').hasMatch(pin.text)) {
      return;
    }
    _unlocking = true;
    try {
      await service.unlock(selected, pin.text);
    } finally {
      if (!isClosed) pin.clear();
      _unlocking = false;
    }
  }

  void editPin(String? digit) {
    if (busy || selectedStaffId == null) return;
    if (digit != null && !RegExp(r'^\d$').hasMatch(digit)) return;
    final value = pin.value;
    final selection = value.selection;
    var start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    if (digit == null && start == end && start > 0) start--;
    final replacement = digit ?? '';
    final next = value.text.replaceRange(start, end, replacement);
    if (next.length > pinLength) return;
    pin.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + replacement.length),
    );
  }

  void _resetForm({bool prefill = false}) {
    _accountRevision++;
    _accountBusinessId = _businessId;
    resetBusinessSelection();
    for (final input in [account, password, pin]) {
      input.clear();
    }
    profileId.value = null;
    if (prefill) unawaited(_prefillAccount());
  }

  Future<void> _prefillAccount() async {
    final businessId = _accountBusinessId;
    if (businessId == null || !_canPrefillAccount) return;
    final revision = _accountRevision;
    try {
      final saved = await service.lastPasswordAccount(businessId);
      if (!isClosed &&
          revision == _accountRevision &&
          _businessId == businessId &&
          _canPrefillAccount &&
          account.text.isEmpty &&
          saved != null) {
        account.value = TextEditingValue(
          text: saved,
          selection: TextSelection.collapsed(offset: saved.length),
        );
      }
    } catch (_) {
      // The account field remains editable when storage is unavailable.
    }
  }

  @override
  void onClose() {
    _stageWorker?.dispose();
    _installationWorker?.dispose();
    pin.removeListener(_pinChanged);
    for (final input in [account, password, pin]) {
      input.dispose();
    }
    super.onClose();
  }
}
