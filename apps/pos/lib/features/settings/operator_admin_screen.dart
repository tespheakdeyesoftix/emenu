import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/api_endpoint.dart';
import '../../core/pos_api.dart';
import '../../core/register_database.dart' show RegisterInstallation;
import '../register/register_controller.dart';
import 'admin_control_view.dart';

class OperatorAdminScreen extends StatefulWidget {
  const OperatorAdminScreen._(this.register, this.catalogPage);
  final RegisterController register;
  final AdminCatalogPage? catalogPage;

  static bool canOpen(RegisterController register) {
    final actor = register.operator.value;
    return register.stage.value == RegisterStage.ready &&
        actor != null &&
        !actor.accessRevoked &&
        (actor.role == 'owner' || actor.role == 'manager');
  }

  static Future<void> open(
    BuildContext context,
    RegisterController register, {
    AdminCatalogPage? catalogPage,
  }) async {
    bool allowed() =>
        canOpen(register) &&
        (catalogPage == null || register.canManageProducts);
    if (!allowed()) return;
    final actor = register.operator.value!.id;
    final setup = register.installation.value;
    if (setup == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (page) => Scaffold(
          body: SafeArea(
            child: Obx(() {
              final current = register.installation.value;
              if (allowed() &&
                  register.operator.value?.id == actor &&
                  current?.profileId == setup.profileId &&
                  current?.businessId == setup.businessId &&
                  current?.apiOrigin == setup.apiOrigin) {
                return OperatorAdminScreen._(register, catalogPage);
              }
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (page.mounted && ModalRoute.of(page)?.isCurrent == true) {
                  Navigator.of(page).pop();
                }
              });
              return const SizedBox.shrink();
            }),
          ),
        ),
      ),
    );
  }

  @override
  State<OperatorAdminScreen> createState() => _OperatorAdminScreenState();
}

class _OperatorAdminScreenState extends State<OperatorAdminScreen> {
  late final RegisterController register;
  late final RegisterInstallation setup;
  late final String actor;
  late final PosApi api;
  Future<({String code, String token})>? _grant;

  @override
  void initState() {
    super.initState();
    register = widget.register;
    setup = register.installation.value!;
    actor = register.operator.value!.id;
    api = PosApi(setup.apiOrigin);
  }

  bool get _sameOperator {
    final current = register.installation.value;
    return mounted &&
        OperatorAdminScreen.canOpen(register) &&
        register.operator.value?.id == actor &&
        current?.businessId == setup.businessId &&
        current?.profileId == setup.profileId &&
        current?.apiOrigin == setup.apiOrigin &&
        (widget.catalogPage == null || register.canManageProducts);
  }

  Future<({String code, String token})> _request() async {
    final url = AdminControlView.configuredUrl();
    if (url == null) throw const FormatException('admin_control_unconfigured');
    final token = await register.access.passwordSessionForOperator(actor);
    if (!_sameOperator) throw const FormatException('PERMISSION_DENIED');
    if (token == null) throw const FormatException('admin_control_sign_in');
    final Map<String, dynamic> reply;
    try {
      reply = await api.request(
        ApiEndpoint.adminControl,
        method: 'POST',
        token: token,
        body: {
          'origin': url.origin,
          'operator_id': actor,
          'business_id': setup.businessId,
          'profile_id': setup.profileId,
        },
      );
    } on PosApiError catch (error) {
      if (error.status == 401 || error.code == 'PASSWORD_SESSION_REQUIRED') {
        throw const FormatException('admin_control_sign_in');
      }
      rethrow;
    }
    final code = reply['code'];
    if (code is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(code)) {
      throw const FormatException('admin_control_load_failed');
    }
    return (code: code, token: token);
  }

  Future<void> _revoke(Future<({String code, String token})>? issued) async {
    if (issued == null) return;
    try {
      final previous = await issued;
      await api.request(
        ApiEndpoint.adminControl,
        method: 'DELETE',
        token: previous.token,
        body: {'code': previous.code},
      );
    } catch (_) {
      // A failed request may have issued no grant. Offline sessions expire server-side.
    }
  }

  Future<String> _requestCode() async {
    final previous = _grant;
    final issued = _grant = previous == null
        ? _request()
        : _revoke(previous).then((_) => _request());
    final code = (await issued).code;
    if (!_sameOperator) throw const FormatException('PERMISSION_DENIED');
    return code;
  }

  @override
  void dispose() {
    unawaited(_revoke(_grant).whenComplete(api.close));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdminControlView(
    catalogPage: widget.catalogPage,
    requestCode: _requestCode,
    onClose: () => Navigator.of(context).pop(),
  );
}
