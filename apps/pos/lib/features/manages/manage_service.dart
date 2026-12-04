import 'dart:typed_data';

import 'package:get/get.dart';

import '../../core/api_endpoint.dart';
import '../../core/pos_api.dart';
import '../../core/register_database.dart' show RegisterInstallation;
import '../register/register_controller.dart';

/// A management route belongs to the operator and register that opened it.
class ManageService extends GetxService {
  ManageService(this.register)
    : actor = register.operator.value!.id,
      setup = register.installation.value!;
  final RegisterController register;
  final String actor;
  final RegisterInstallation setup;

  bool get allowed =>
      register.canManageProducts &&
      register.operator.value?.id == actor &&
      register.installation.value == setup;

  Future<Json> _request(
    Future<Json> Function(PosApi api, String token) send,
  ) async {
    void check() {
      if (!allowed) throw const FormatException('PERMISSION_DENIED');
    }

    check();
    final api = register.api;
    final result = await register.access.withSession(api, actor, (token) {
      check();
      return send(api, token);
    }, profileId: setup.profileId);
    check();
    return result;
  }

  Future<Json> products(
    int page, {
    String search = '',
    Map<String, String> options = const {},
  }) => _request(
    (api, token) => api.request(
      ApiEndpoint.manageProducts,
      token: token,
      query: {
        'page': '$page',
        'page_size': '20',
        'language': Get.locale?.languageCode == 'en' ? 'en' : 'km',
        if (search.isNotEmpty) 'q': search,
        ...options,
      },
    ),
  );

  Future<Json> productCreateOptions() => _request(
    (api, token) => api.request(ApiEndpoint.manageCategories, token: token),
  );

  Future<Json> categoryManagement() => _request(
    (api, token) => api.request(
      ApiEndpoint.manageCategories,
      token: token,
      query: const {'management': '1'},
    ),
  );

  Future<Json> saveCategory(String? id, Json body, String command) => _request(
    (api, token) => api.request(
      id == null
          ? ApiEndpoint.manageCategories
          : '${ApiEndpoint.manageCategories}/${Uri.encodeComponent(id)}',
      method: id == null ? 'POST' : 'PATCH',
      token: token,
      commandId: command,
      body: body,
    ),
  );

  Future<Json> deleteCategory(String id, String revision, String command) =>
      _request(
        (api, token) => api.request(
          '${ApiEndpoint.manageCategories}/${Uri.encodeComponent(id)}',
          method: 'DELETE',
          token: token,
          commandId: command,
          body: {'revision': revision},
        ),
      );

  Future<List<Json>> productPriceLists() async {
    final catalog = await _request(
      (api, token) => api.request(
        ApiEndpoint.catalog,
        token: token,
        query: const {'page': '1', 'page_size': '1'},
      ),
    );
    final rows = catalog['price_lists'];
    if (rows is! List) throw const FormatException('pd_load_price_lists');
    return jsonRows(rows);
  }

  Future<String> upload(Uint8List bytes) async =>
      (await _request(
            (api, token) => api.uploadProductPhoto(token, bytes),
          ))['id']
          as String;

  Future<Json> productDetail(String id) => _request(
    (api, token) => api.request(
      '${ApiEndpoint.manageProducts}/${Uri.encodeComponent(id)}',
      token: token,
    ),
  );

  Future<Json> updateProduct(String id, Json body, String command) => _request(
    (api, token) => api.request(
      '${ApiEndpoint.manageProducts}/${Uri.encodeComponent(id)}',
      method: 'PATCH',
      token: token,
      commandId: command,
      body: body,
    ),
  );

  Future<Json> deleteProduct(String id, String revision, String command) =>
      _request(
        (api, token) => api.request(
          '${ApiEndpoint.manageProducts}/${Uri.encodeComponent(id)}',
          method: 'DELETE',
          token: token,
          commandId: command,
          body: {'revision': revision},
        ),
      );

  Future<Json> create(Json product, String command) => _request(
    (api, token) => api.request(
      ApiEndpoint.manageProducts,
      method: 'POST',
      token: token,
      commandId: command,
      body: product,
    ),
  );
}

String manageError(Object error) => switch (error) {
  PosApiError(status: 0) => 'online_internet_required'.tr,
  PosApiError() => error.message,
  FormatException() => error.message.tr,
  _ => 'LOCAL_ERROR'.tr,
};
