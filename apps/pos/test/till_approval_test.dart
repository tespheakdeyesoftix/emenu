import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/store_host.dart';
import 'package:emenu_pos/core/store_transport.dart';
import 'package:flutter_test/flutter_test.dart';

import 'register_authority_test.dart' as fixture;

void main() {
  test(
    'only an approved matching request can enroll an Owner over TLS',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await fixture.prepare(db);
      final host = StoreHost(
        RegisterAuthority(db),
        StoreCertificate.generate(),
        discoveryName: () async => 'Store',
        verifyPosSession: (role) async => {
          'business': {'id': 'store'},
          'profile': {'id': fixture.profileId, 'branch_id': 'branch'},
          'operator': {'id': role, 'role': role, 'name': role},
        },
      );
      await host.start(address: InternetAddress.loopbackIPv4, port: 0);
      addTearDown(host.close);
      final qr = host.invitation('127.0.0.1');
      final client = StoreClient(qr.endpoint);
      addTearDown(client.close);
      final secret = storeSecret();
      final invitation = StoreInvitation(qr.endpoint, secret);
      const setup = StorePairingSetup(
        businessId: 'store',
        businessSlug: 'store',
        branchId: 'branch',
        profileId: fixture.profileId,
      );
      Future<Json> pair(String token, String label) => client.pair(
        invitation: invitation,
        attemptId: '00000000-0000-4000-8000-000000000001',
        label: label,
        posToken: token,
      );
      Matcher fails(String code) =>
          throwsA(isA<PosApiError>().having((e) => e.code, 'code', code));
      expect(
        (await client.approvalStatus(secret, 'Android', start: true))['status'],
        'pending',
      );
      await expectLater(pair('owner', 'Android'), fails('PAIRING_EXPIRED'));
      final first = host.pendingApprovals.single;
      expect(
        first.verification,
        pairingVerification(
          qr.endpoint.fingerprint,
          storeCredentialHash(secret),
        ),
      );
      expect(
        first.verification,
        isNot(pairingVerification('0' * 64, storeCredentialHash(secret))),
      );
      final denied = storeSecret();
      await client.approvalStatus(denied, 'Other', start: true);
      host.decideApproval(
        host.pendingApprovals.last,
        allow: false,
        setup: setup,
      );
      expect(
        (await client.approvalStatus(denied, 'Other'))['status'],
        'denied',
      );
      host.decideApproval(first, allow: true, setup: setup);
      final reply = await client.approvalStatus(secret, 'Android');
      expect(reply['status'], 'approved');
      expect(reply['setup'], setup.toJson());
      await expectLater(
        pair('owner', 'Wrong till'),
        fails('STORE_ACCESS_REQUIRED'),
      );
      await expectLater(pair('cashier', 'Android'), fails('OWNER_REQUIRED'));
      final grant = await pair('owner', 'Android');
      expect((await host.devices()).single.name, 'Android');
      expect(
        (await client.state(grant['staff_credential'] as String))['snapshot'],
        isNotNull,
      );
      expect(host.invitationActive(qr), isTrue);
    },
  );
}
