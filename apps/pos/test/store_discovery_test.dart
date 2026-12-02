import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/store_discovery.dart';
import 'package:emenu_pos/core/store_host.dart';
import 'package:emenu_pos/core/store_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('discovery lists an active server and stops after release', () async {
    final address = InternetAddress.loopbackIPv4;
    String? active;
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final host = StoreHost(
      RegisterAuthority(db),
      StoreCertificate.generate(),
      verifyPosSession: (_) async => {},
      discoveryName: () async => active,
    );
    addTearDown(host.close);
    await host.start(address: address, port: 0);
    final port = host.port!;
    Future<List<NearbyStore>> find() => StoreDiscovery.find(
      target: address,
      discoveryPort: port,
      timeout: const Duration(milliseconds: 300),
    );

    expect(await find(), isEmpty);
    active = 'main-pos';
    final found = (await find()).single;
    expect(found.name, active);
    expect(found.endpoint.uri.toString(), 'https://127.0.0.1:$port');
    expect(found.endpoint.fingerprint, host.certificate.fingerprint);
    active = null;
    expect(await find(), isEmpty);
    active = 'main-pos';
    await host.close();
    expect(await find(), isEmpty);
  });

  test('nearby address can only replace the address of a matching QR', () {
    const setup = StorePairingSetup(
      businessId: 'shop',
      businessSlug: 'shop',
      branchId: 'branch',
      profileId: 'register',
    );
    final invite = StoreInvitation(
      StoreEndpoint('https://192.168.1.10:8879', 'a' * 64),
      'b' * 43,
      setup: setup,
    );
    final address = NearbyStore(
      'shop',
      StoreEndpoint('https://192.168.1.11:8879', 'a' * 64),
    );
    final wrong = NearbyStore(
      'shop',
      StoreEndpoint('https://192.168.1.11:8879', 'c' * 64),
    );
    expect(() => wrong.useAddress(invite), throwsFormatException);
    final verified = address.useAddress(invite);
    expect(verified.endpoint.uri.host, '192.168.1.11');
    expect(verified.endpoint.fingerprint, invite.endpoint.fingerprint);
    expect(verified.secret, invite.secret);
    expect(verified.setup, setup);
  });
}
