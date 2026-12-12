import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:basic_utils/basic_utils.dart' as x509;
import 'package:crypto/crypto.dart';

import 'api_endpoint.dart';
import 'pos_api.dart';
import 'register_history_scope.dart';
import 'register_authority.dart';

String storeSecret() {
  final random = Random.secure();
  return base64UrlEncode(List.generate(32, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

String storeCredentialHash(String credential) =>
    sha256.convert(utf8.encode(credential)).toString();

class StoreCertificate {
  const StoreCertificate(this.pem, this.privateKey);

  final String pem;
  final String privateKey;

  factory StoreCertificate.generate() {
    final keys = x509.CryptoUtils.generateEcKeyPair();
    final secret = keys.privateKey as x509.ECPrivateKey;
    final csr = x509.X509Utils.generateEccCsrPem(
      {'CN': 'eMenu Store Register'},
      secret,
      keys.publicKey as x509.ECPublicKey,
    );
    final pem = x509.X509Utils.generateSelfSignedCertificate(
      secret,
      csr,
      1825,
      extKeyUsage: [x509.ExtendedKeyUsage.SERVER_AUTH],
      notBefore: DateTime.now().toUtc().subtract(const Duration(days: 1)),
    );
    return StoreCertificate(
      pem,
      x509.CryptoUtils.encodeEcPrivateKeyToPem(secret),
    );
  }

  factory StoreCertificate.fromJson(Json data) =>
      StoreCertificate(data['certificate'] as String, data['key'] as String);

  Json toJson() => {'certificate': pem, 'key': privateKey};

  String get fingerprint {
    final lines = const LineSplitter().convert(pem);
    final body = lines.where((line) => !line.startsWith('-----')).join();
    return sha256.convert(base64Decode(body)).toString();
  }

  SecurityContext serverContext() => SecurityContext(withTrustedRoots: false)
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2
    ..useCertificateChainBytes(utf8.encode(pem))
    ..usePrivateKeyBytes(utf8.encode(privateKey));
}

class StoreEndpoint {
  StoreEndpoint(String address, this.fingerprint) : uri = _uri(address) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(fingerprint)) {
      throw invalidPairingCode;
    }
  }

  final Uri uri;
  final String fingerprint;

  static Uri _uri(String input) {
    final uri = Uri.tryParse(input);
    if (uri == null ||
        uri.scheme != 'https' ||
        InternetAddress.tryParse(uri.host)?.type != InternetAddressType.IPv4 ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.hasPort ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.path.isNotEmpty) {
      throw invalidPairingCode;
    }
    return uri;
  }
}

class StoreInvitation {
  const StoreInvitation(this.endpoint, this.secret, {this.setup});

  final StoreEndpoint endpoint;
  final String secret;
  final StorePairingSetup? setup;
  static const maxLength = 2048;

  factory StoreInvitation.parse(String input) {
    final code = input.trim();
    if (code.length > maxLength || !code.startsWith('EMPOS1.')) {
      throw invalidPairingCode;
    }
    try {
      final data = jsonObject(
        jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(code.substring(7)))),
        ),
      );
      final secret = data['secret'] as String;
      if (!isStoreSecret(secret)) throw invalidPairingCode;
      return StoreInvitation(
        StoreEndpoint(data['url'] as String, data['pin'] as String),
        secret,
        setup: data['setup'] == null
            ? null
            : StorePairingSetup.fromJson(jsonObject(data['setup'])),
      );
    } on FormatException {
      throw invalidPairingCode;
    } on TypeError {
      throw invalidPairingCode;
    }
  }

  String encode() {
    final value = jsonEncode({
      'url': endpoint.uri.toString(),
      'pin': endpoint.fingerprint,
      'secret': secret,
      if (setup != null) 'setup': setup!.toJson(),
    });
    return 'EMPOS1.${base64UrlEncode(utf8.encode(value)).replaceAll('=', '')}';
  }
}

/// Discovery hints only: verify these against the authenticated API context.
/// API origins and credentials are deliberately never accepted from a QR.
class StorePairingSetup {
  const StorePairingSetup({
    required this.businessId,
    required this.businessSlug,
    required this.branchId,
    required this.profileId,
  });
  final String businessId;
  final String businessSlug;
  final String branchId;
  final String profileId;

  factory StorePairingSetup.fromJson(Json data) {
    String field(String key) {
      final value = data[key];
      if (value is! String ||
          value.isEmpty ||
          value.length > 128 ||
          value.trim() != value ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
        throw invalidPairingCode;
      }
      return value;
    }

    return StorePairingSetup(
      businessId: field('business_id'),
      businessSlug: field('business_slug'),
      branchId: field('branch_id'),
      profileId: field('profile_id'),
    );
  }
  Json toJson() => {
    'business_id': businessId,
    'business_slug': businessSlug,
    'branch_id': branchId,
    'profile_id': profileId,
  };
}

bool isStoreSecret(String value) =>
    RegExp(r'^[a-zA-Z0-9_-]{43}$').hasMatch(value);

const invalidPairingCode = FormatException('INVALID_PAIRING_CODE');

// Bind both the requesting till and the discovered server certificate to
// the value compared on the two screens before sending a POS session.
String pairingVerification(String pin, String requestHash) {
  final digits = storeCredentialHash('EMPOS-APPROVAL-1:$pin:$requestHash')
      .substring(0, 12).toUpperCase();
  return '${digits.substring(0, 4)} ${digits.substring(4, 8)} ${digits.substring(8)}';
}

/// Every credential is sent only over TLS pinned to the invitation certificate.
class StoreClient {
  StoreClient(this.endpoint)
    : _http = HttpClient(
        context: SecurityContext(withTrustedRoots: false)
          ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2,
      ) {
    _http.findProxy = (_) => 'DIRECT';
    _http.connectionTimeout = const Duration(seconds: 4);
    _http.badCertificateCallback = (cert, host, port) =>
        host == endpoint.uri.host &&
        port == endpoint.uri.port &&
        cert.startValidity.isBefore(DateTime.now()) &&
        cert.endValidity.isAfter(DateTime.now()) &&
        sha256.convert(cert.der).toString() == endpoint.fingerprint;
  }

  final StoreEndpoint endpoint;
  final HttpClient _http;

  Future<void> withPrinterTurn(String deviceCredential, String destination,
      Future<void> Function() write) async {
    final uri = endpoint.uri.replace(scheme: 'wss', path: StoreApiEndpoint.printerTurn,
        queryParameters: {'destination': destination});
    final WebSocket socket;
    try {
      socket = await WebSocket.connect(uri.toString(), customClient: _http,
          headers: {HttpHeaders.authorizationHeader: 'Bearer $deviceCredential'});
    } on IOException {
      throw const FormatException('printer_store_unavailable');
    }
    socket.pingInterval = const Duration(seconds: 10);
    final ready = Completer<void>();
    var disconnected = false;
    void closed() {
      disconnected = true;
      if (!ready.isCompleted) ready.completeError(const FormatException('receipt_print_failed'));
    }
    final messages = socket.listen((message) {
      if (message == 'ready' && !ready.isCompleted) ready.complete();
    }, onDone: closed, onError: (Object _) => closed());
    try {
      await ready.future;
      await write();
      if (disconnected) throw const FormatException('receipt_print_failed');
    } finally {
      await socket.close();
      await messages.cancel();
    }
  }

  Future<Json> approvalStatus(String secret, String label, {bool start = false}) =>
      _request(StoreApiEndpoint.pairingApproval, credential: secret,
          body: {'label': label, 'start': start});

  Future<Json> pair({
    required StoreInvitation invitation,
    required String attemptId,
    required String label,
    required String posToken,
  }) => _request(
    StoreApiEndpoint.pair,
    credential: invitation.secret,
    body: {'attempt_id': attemptId, 'label': label, 'pos_token': posToken},
  );

  Future<Json> enroll(String deviceCredential, String posToken) => _request(
    StoreApiEndpoint.enroll,
    credential: deviceCredential,
    body: {'pos_token': posToken},
  );

  Future<Json> state(
    String staffCredential, {
    String? snapshotVersion,
    bool reloadMenu = false,
    ProfileReload? reload,
  }) => _request(
    StoreApiEndpoint.state,
    credential: staffCredential,
    body: {
      'snapshot_version': snapshotVersion,
      if (reloadMenu) 'reload_menu': true,
      if (reload != null) 'reload_profile': reload.name,
    },
  );

  Future<Json> shiftManagement(String staffCredential, Json input) => _request(
    StoreApiEndpoint.shiftManagement,
    credential: staffCredential,
    body: input,
  );

  Future<Json> therapists(String staffCredential) => _request(
    StoreApiEndpoint.therapists, credential: staffCredential, body: const {},
  );

  Future<Json> customerDirectory(String staffCredential, Json input) =>
      _request(
        StoreApiEndpoint.customerDirectory,
        credential: staffCredential,
        body: input,
      );

  Future<Json> salesHistory(
    String staffCredential, {
    int? serverPage,
    String? saleId,
    List<String>? heldIds,
    HistorySelection? selection,
    List<String>? historyIds,
  }) => _request(
    StoreApiEndpoint.salesHistory,
    credential: staffCredential,
    body: {
      'server_page': ?serverPage,
      'sale_id': ?saleId,
      'held_ids': ?heldIds,
      'history_ids': ?historyIds,
      ...historyParameters(selection),
    },
  );

  Future<Json> command({
    required String staffCredential,
    required String id,
    required RegisterAction action,
    required Json body,
  }) => _request(
    StoreApiEndpoint.command,
    credential: staffCredential,
    body: {'id': id, 'action': action.name, 'payload': body},
  );

  Future<Json> _request(
    String path, {
    required String credential,
    required Json body,
  }) async {
    try {
      return await (() async {
        final request = await _http.postUrl(endpoint.uri.replace(path: path));
        request.followRedirects = false;
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $credential',
        );
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
        final response = await request.close();
        final data = jsonObject(
          jsonDecode(await utf8.decoder.bind(response).join()),
        );
        if (response.statusCode != HttpStatus.ok) {
          throw PosApiError(
            response.statusCode,
            data['code'] as String,
            data['error'] as String,
          );
        }
        return data;
      })().timeout(const Duration(seconds: 20));
    } on HandshakeException {
      throw const PosApiError(
        0,
        'STORE_CERTIFICATE',
        'The store certificate could not be verified.',
      );
    } on IOException {
      throw const PosApiError(
        0,
        'STORE_UNREACHABLE',
        'The store register is unreachable.',
      );
    } on TimeoutException {
      throw const PosApiError(
        0,
        'STORE_UNREACHABLE',
        'The store register did not respond.',
      );
    } on FormatException {
      throw const PosApiError(
        0,
        'STORE_UNREACHABLE',
        'The store register response was interrupted.',
      );
    } on TypeError {
      throw const PosApiError(
        0,
        'STORE_UNREACHABLE',
        'The store register response was invalid.',
      );
    }
  }

  void close() => _http.close(force: true);
}
