import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'store_transport.dart';

/// A nearby address is only a hint. The scanned invitation still pins TLS.
class NearbyStore {
  const NearbyStore(this.name, this.endpoint);

  final String name;
  final StoreEndpoint endpoint;

  StoreInvitation useAddress(StoreInvitation invitation) {
    if (invitation.endpoint.fingerprint != endpoint.fingerprint) {
      throw const FormatException('pairing_server_mismatch');
    }
    return StoreInvitation(
      endpoint,
      invitation.secret,
      setup: invitation.setup,
    );
  }
}

class StoreDiscovery {
  static const port = 8879;
  static const _query = 'EMPOS-DISCOVER-1';
  static const _reply = 'EMPOS-STORE-1';

  static final Future<bool> _androidEmulator = _isAndroidEmulator();

  static Future<bool> _isAndroidEmulator() async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await Process.run('/system/bin/getprop', ['ro.kernel.qemu']);
      return result.exitCode == 0 && result.stdout.toString().trim() == '1';
    } on ProcessException {
      return false;
    }
  }

  static Future<List<NearbyStore>> find({
    InternetAddress? target,
    int discoveryPort = port,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final nonce = storeSecret();
    final query = utf8.encode('$_query $nonce');
    final results = <String, NearbyStore>{};
    final destinations = [
      target ?? InternetAddress('255.255.255.255'),
      // The Android emulator routes this address to the host's loopback.
      // Its virtual network may not forward the LAN broadcast to that host.
      if (target == null && await _androidEmulator) InternetAddress('10.0.2.2'),
    ];
    final subscription = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      while (true) {
        final packet = socket.receive();
        if (packet == null) break;
        if (packet.port != discoveryPort || packet.data.length > 512) continue;
        try {
          final data = jsonDecode(utf8.decode(packet.data));
          if (data is! Map ||
              data['type'] != _reply ||
              data['nonce'] != nonce) {
            continue;
          }
          final name = data['name'];
          final port = data['port'];
          final pin = data['pin'];
          if (name is! String ||
              !_validName(name) ||
              port is! int ||
              pin is! String) {
            continue;
          }
          final endpoint = StoreEndpoint(
            'https://${packet.address.address}:$port',
            pin,
          );
          if (results.length < 32) {
            results.putIfAbsent(pin, () => NearbyStore(name, endpoint));
          }
        } on FormatException {
          // The LAN is untrusted. Ignore incomplete or unrelated replies.
        }
      }
    }, onError: (Object _) {});
    try {
      socket.broadcastEnabled = true;
      for (var attempt = 0; attempt < 2; attempt++) {
        for (final destination in destinations) {
          try {
            socket.send(query, destination, discoveryPort);
          } on SocketException {
            // A route may be unavailable while another route still works.
          }
        }
        await Future<void>.delayed(timeout ~/ 2);
      }
      return results.values.toList();
    } finally {
      socket.close();
      await subscription.cancel();
    }
  }

  static Future<RawDatagramSocket> serve({
    required Future<String?> Function() activeServerName,
    required int tlsPort,
    required String fingerprint,
    InternetAddress? address,
    int discoveryPort = port,
  }) async {
    final socket = await RawDatagramSocket.bind(
      address ?? InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: false,
    );
    var responding = false;
    var closed = false;
    socket.listen(
      (event) async {
        if (event != RawSocketEvent.read) return;
        final packet = socket.receive();
        if (packet == null ||
            responding ||
            packet.data.length != _query.length + 44) {
          return;
        }
        final request = utf8.decode(packet.data, allowMalformed: true);
        if (!request.startsWith('$_query ')) return;
        final nonce = request.substring(_query.length + 1);
        if (!isStoreSecret(nonce)) return;
        responding = true;
        try {
          final name = await activeServerName();
          if (closed || name == null || !_validName(name)) return;
          socket.send(
            utf8.encode(
              jsonEncode({
                'type': _reply,
                'nonce': nonce,
                'name': name,
                'port': tlsPort,
                'pin': fingerprint,
              }),
            ),
            packet.address,
            packet.port,
          );
        } on Exception {
          // Discovery is optional and must never interrupt the register.
        } finally {
          responding = false;
        }
      },
      onDone: () => closed = true,
      onError: (Object _) {},
    );
    return socket;
  }

  static bool _validName(String value) =>
      value.isNotEmpty &&
      value.length <= 128 &&
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch(value);
}
