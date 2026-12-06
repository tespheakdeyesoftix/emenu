import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

import 'api_endpoint.dart';

typedef Json = Map<String, dynamic>;

enum ProfileReload { settings, catalog }

/// Older catalog responses use the scope from their accompanying snapshot.
Json catalogWithProfileScope(Json catalog, Json context) {
  if (catalog.containsKey('default_menu_id')) return catalog;
  final config = jsonObject(context['profile']?['config'] ?? {});
  return {
    ...catalog,
    'mode': catalog['mode'] ?? config['catalog_mode'],
    'selected_ids': config['selected_ids'],
    'default_menu_id': config['default_menu_id'],
  };
}

/// Category catalogs do not accept menu_id.
String? defaultCatalogMenuId(Json context) {
  final config = jsonObject(jsonObject(context['profile'])['config'] ?? {});
  final id = config['default_menu_id'];
  return config['catalog_mode'] == 'menu' && id is String && id.isNotEmpty
      ? id
      : null;
}

Json jsonObject(Object? value) => Map<String, dynamic>.from(value as Map);
Json jsonObjectFromString(String value) => jsonObject(jsonDecode(value));
List<Json> jsonRows(Object? value) =>
    (value as List? ?? const []).map(jsonObject).toList(growable: false);

bool allowsCashFloat(Json paymentType) =>
    (paymentType['allow_cash_float'] as bool?) ?? paymentType['kind'] == 'cash';

class PosApiError implements Exception {
  const PosApiError(
    this.status,
    this.code,
    this.message, {
    this.retryAfter,
    this.requestId,
  });

  final int status;
  final String code;
  final String message;
  final Duration? retryAfter;
  final String? requestId;

  bool get transient =>
      status == 0 ||
      status == 429 ||
      status >= 500 ||
      code == 'DEVICE_PROOF_EXPIRED';

  @override
  String toString() => message;
}

class PosApi {
  PosApi(String origin, {http.Client? client})
    : origin = parseOrigin(origin),
      _client = client ?? http.Client();

  static const authVersion = 'client-pbkdf2-sha256-v1';
  final Uri origin;
  final http.Client _client;
  final _snapshots = <String, ({String token, String filters, String etag, String json})>{};

  static Uri parseOrigin(String input) {
    final uri = Uri.tryParse(input.trim());
    final loopback =
        uri != null &&
        const ['localhost', '127.0.0.1', '::1'].contains(uri.host);
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && !(uri.scheme == 'http' && loopback)) ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const FormatException('Enter the API origin with HTTPS.');
    }
    return uri.replace(path: '');
  }

  // Match the identifier used as the password-proof salt at SaaS registration.
  static String normalizeAccount(String input) {
    final value = input.trim().toLowerCase();
    if (value.contains('@')) return value;
    var phone = value.replaceAllMapped(
      RegExp(r'[០-៩]'),
      (m) => (m[0]!.codeUnitAt(0) - 0x17e0).toString(),
    );
    if (!RegExp(r'^(?:\+|00)?[\d\s().-]+$').hasMatch(phone)) return value;
    phone = phone.replaceAll(RegExp(r'[\s().-]'), '');
    if (phone.startsWith('00')) return '+${phone.substring(2)}';
    if (phone.startsWith('0')) return '+855${phone.substring(1)}';
    return phone.startsWith('855') ? '+$phone' : phone;
  }

  static bool isRegisteredIdentifier(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$|^\+[1-9]\d{7,14}$').hasMatch(value);

  static Future<String> passwordProof(String email, String password) async {
    final salt = utf8.encode(
      'angkor-emenu:$authVersion:${normalizeAccount(email)}',
    );
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 120000,
      bits: 256,
    ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
    return (await key.extractBytes())
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<Json> login(
    String slug,
    String email,
    String password, {
    String? username,
    bool activating = false,
  }) async {
    final normalizedEmail = normalizeAccount(email);
    return request(
      activating ? ApiEndpoint.activate : ApiEndpoint.login,
      method: 'POST',
      body: {
        if (!activating || slug.isNotEmpty) 'business_slug': slug,
        'email': normalizedEmail,
        'username': ?username,
        'password_proof': await passwordProof(normalizedEmail, password),
        'auth_version': authVersion,
      },
    );
  }

  Future<String> resolveUsername(String username, String managerToken) async {
    final resolved = await request(
      ApiEndpoint.resolveUsername,
      method: 'POST',
      token: managerToken,
      body: {'username': username},
    );
    return resolved['email'] as String;
  }

  Future<Json> startSession(String token, String profileId) => request(
    ApiEndpoint.sessions,
    method: 'POST',
    token: token,
    body: {'profile_id': profileId},
  );

  Future<List<Json>> pages(String path, String collection, String token) async {
    if (path == ApiEndpoint.customers || path == ApiEndpoint.customerGroups) {
      final result = await _readCollection(path, collection, token, 'x-directory-revision');
      return jsonRows(result[collection]);
    }
    final rows = <Json>[];
    for (var page = 1; ; page++) {
      final result = await request(
        path,
        token: token,
        query: {'page': '$page', 'page_size': '100'},
      );
      rows.addAll(jsonRows(result[collection]));
      if (result['has_more'] != true) return rows;
    }
  }

  Future<Json> catalog(String token, {String? menuId}) => _readCollection(
    ApiEndpoint.catalog,
    'products',
    token,
    'x-catalog-revision',
    filters: {'menu_id': ?menuId},
    slot: menuId == null ? null : 'menu-catalog',
  );

  Future<Json> onlineOrderPages(String token, String branchId, String date, {required bool earlierPending}) =>
      _readCollection(ApiEndpoint.onlineOrders, 'orders', token, 'x-orders-revision',
        slot: earlierPending ? 'earlier-orders' : 'current-orders',
        filters: {'branch_id': branchId, 'include_total': '0',
          if (earlierPending) ...{'status': 'submitted', 'posting_date_before': date}
          else 'posting_date_from': date});

  Future<Json> _readCollection(String path, String collection, String token, String revisionHeader,
      {Map<String, String> filters = const {}, String? slot}) async {
    final key = slot ?? path;
    final scope = jsonEncode(filters);
    final saved = _snapshots[key];
    final previous = saved != null && saved.token == token && saved.filters == scope ? saved : null;
    // An edit can land while later pages are in flight.
    for (var attempt = 0; attempt < 2; attempt++) {
      final rows = <Json>[];
      String? revision;
      String? etag;
      for (var page = 1; ; page++) {
        final uri = origin.replace(
          path: '${ApiEndpoint.prefix}$path',
          queryParameters: {'page': '$page', 'page_size': '100', ...filters},
        );
        final request = http.Request('GET', uri)
          ..followRedirects = false
          ..headers.addAll({'Accept': 'application/json', 'Authorization': 'Bearer $token'});
        if (page == 1 && previous != null) request.headers['If-None-Match'] = previous.etag;
        final response = await _sendResponse(request);
        if (page == 1 && previous != null && response.statusCode == 304 &&
            response.headers['etag'] == previous.etag) {
          return jsonObjectFromString(previous.json);
        }
        final result = _decodeResponse(response);
        final current = response.headers[revisionHeader];
        if (page == 1) {
          revision = current;
          etag = response.headers['etag'];
        } else if (current != revision) {
          break;
        }
        rows.addAll(jsonRows(result[collection]));
        if (result['has_more'] != true) {
          final snapshot = {...result, collection: rows};
          if (revision != null && etag != null) {
            _snapshots[key] = (token: token, filters: scope, etag: etag, json: jsonEncode(snapshot));
          } else {
            _snapshots.remove(key);
          }
          return snapshot;
        }
        if (path == ApiEndpoint.onlineOrders && page >= 1000) {
          throw const FormatException('Too many online orders. Narrow the business scope.');
        }
      }
    }
    throw const PosApiError(503, 'COLLECTION_CHANGED', 'The records changed during download. Refresh and try again.');
  }

  Future<Json> activeSalesPage(
    String token,
    int page, {
    Map<String, String> filters = const {},
  }) => request(
    ApiEndpoint.sales,
    token: token,
    query: {
      'history': 'active',
      'page': '$page',
      'page_size': '20',
      if (page == 1) 'overview': '1',
      ...filters,
    },
  );

  Future<Json> request(
    String path, {
    String method = 'GET',
    String? token,
    String? commandId,
    Json? body,
    Map<String, String>? query,
  }) async {
    final request = http.Request(
      method,
      origin.replace(
        path: '${ApiEndpoint.prefix}$path',
        queryParameters: query,
      ),
    )..followRedirects = false;
    request.headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (commandId != null) request.headers['Idempotency-Key'] = commandId;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }

    return _send(request);
  }

  Future<Json> uploadReceiptImage(String token, String kind, List<int> bytes) {
    if (!{'logo', 'bank_qr'}.contains(kind) || bytes.length > 160 * 1024) {
      throw const FormatException('receipt_image_invalid');
    }
    final request =
        http.MultipartRequest(
            'POST',
            origin.resolve(
              '${ApiEndpoint.prefix}${ApiEndpoint.posReceiptSettings}/images',
            ),
          )
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer $token'
          ..fields['kind'] = kind
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: '$kind.png',
              contentType: http.MediaType('image', 'png'),
            ),
          );
    return _send(request, expectedStatus: 201);
  }

  Future<Uint8List?> assignmentEmployeePhoto(String token, String id) async {
    final path = ApiEndpoint.assignmentEmployeePhotoFor(id);
    final request = http.Request('GET', origin.replace(path: '${ApiEndpoint.prefix}$path'))
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'image/*';
    final response = await _sendResponse(request);
    if (response.statusCode == 204) return null;
    if (response.statusCode == 200 &&
        response.headers['content-type']?.startsWith('image/') == true) {
      return response.bodyBytes;
    }
    _decodeResponse(response, expectedStatus: 200);
    return null;
  }

  Future<Json> uploadCustomerDisplayMedia(String token, String filename, String mime, List<int> bytes) {
    return _uploadFile(ApiEndpoint.customerDisplayMedia, token, filename, mime, bytes);
  }

  Future<Json> uploadProductPhoto(String token, List<int> bytes) =>
      _uploadFile(ApiEndpoint.manageProductPhoto, token, 'product.png', 'image/png', bytes);

  Future<Json> _uploadFile(String path, String token, String filename, String mime, List<int> bytes) {
    final request = http.MultipartRequest('POST', origin.resolve('${ApiEndpoint.prefix}$path'))
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename, contentType: http.MediaType.parse(mime)));
    return _send(request, expectedStatus: 201, timeout: const Duration(minutes: 2));
  }

  Future<Json> _send(http.BaseRequest request, {int? expectedStatus, Duration timeout = const Duration(seconds: 15)}) async =>
      _decodeResponse(await _sendResponse(request, timeout: timeout), expectedStatus: expectedStatus);

  Future<http.Response> _sendResponse(http.BaseRequest request, {Duration timeout = const Duration(seconds: 15)}) async {
    try {
      return await (() async {
        return http.Response.fromStream(await _client.send(request));
      })().timeout(timeout);
    } on TimeoutException {
      throw const PosApiError(
        0,
        'TIMEOUT',
        'The server took too long to respond.',
      );
    } on http.ClientException {
      throw const PosApiError(0, 'OFFLINE', 'The server is unreachable.');
    }
  }

  Json _decodeResponse(http.Response response, {int? expectedStatus}) {
    Json? data;
    try {
      data = jsonObject(jsonDecode(utf8.decode(response.bodyBytes)));
    } on FormatException {
      // A gateway can return a non-JSON error while the network recovers.
    } on TypeError {
      // Successful responses must be JSON objects.
    }
    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        (expectedStatus == null || response.statusCode == expectedStatus) &&
        data != null) {
      return data;
    }
    final retrySeconds = int.tryParse(response.headers['retry-after'] ?? '');
    final requestId = data?['request_id'];
    throw PosApiError(
      response.statusCode,
      data?['code'] as String? ?? 'UNEXPECTED_RESPONSE',
      data?['error'] as String? ??
          'The server returned an unexpected response.',
      retryAfter: retrySeconds == null ? null : Duration(seconds: retrySeconds),
      requestId: requestId is String ? requestId : null,
    );
  }

  void close() {
    _snapshots.clear();
    _client.close();
  }
}
