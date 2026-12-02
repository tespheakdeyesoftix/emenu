import 'dart:convert';

import 'package:emenu_pos/core/store_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final endpoint = StoreEndpoint('https://192.168.1.25:8879', 'a' * 64);
  const setup = StorePairingSetup(
    businessId: '12345678-1234-1234-1234-123456789abc',
    businessSlug: 'my-restaurant-with-a-long-business-name-in-the-city',
    branchId: '12345678-1234-1234-1234-123456789def',
    profileId: '12345678-1234-1234-1234-123456789012',
  );

  test(
    'setup QR round trips business IDs beyond the old code length limit',
    () {
      final invite = StoreInvitation(endpoint, 'b' * 43, setup: setup);
      final code = invite.encode();
      expect(code.length, greaterThan(512));
      expect(code.length, lessThan(StoreInvitation.maxLength));
      final decoded = StoreInvitation.parse(code);
      expect(decoded.setup!.toJson(), setup.toJson());
      expect(decoded.endpoint.fingerprint, endpoint.fingerprint);
      expect(decoded.secret, invite.secret);
    },
  );

  test('legacy invitation remains valid for already activated tills', () {
    final invite = StoreInvitation(endpoint, 'b' * 43);
    expect(StoreInvitation.parse(invite.encode()).setup, isNull);
  });

  test('incomplete or malformed setup metadata is rejected', () {
    for (final invalid in [
      <String, dynamic>{},
      {...setup.toJson(), 'business_id': ''},
      {...setup.toJson(), 'profile_id': 42},
      {...setup.toJson(), 'branch_id': ' branch'},
      {...setup.toJson(), 'business_slug': 'shop\nspoofed'},
    ]) {
      final payload = {
        'url': endpoint.uri.toString(),
        'pin': endpoint.fingerprint,
        'secret': 'b' * 43,
        'setup': invalid,
      };
      final code =
          'EMPOS1.${base64UrlEncode(utf8.encode(jsonEncode(payload)))}';
      expect(() => StoreInvitation.parse(code), throwsFormatException);
    }
    expect(
      () => StoreInvitation.parse('EMPOS1.${'a' * 2048}'),
      throwsFormatException,
    );
  });
}
