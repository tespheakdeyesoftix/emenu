import 'package:emenu_pos/features/mini_apps/mini_app_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bridge accepts only the exact trusted web origin', () {
    final expected = Uri.parse('https://bookings.example.com/bookings');
    expect(
      miniAppOriginAllowed(
        expected,
        Uri.parse('https://bookings.example.com/details/1'),
      ),
      isTrue,
    );
    for (final attack in [
      'https://bookings.example.com.attacker.test',
      'https://evil.test',
      'http://bookings.example.com',
      'https://bookings.example.com:444',
      'data:text/html,hello',
      'file:///test',
      'about:blank',
    ]) {
      expect(
        miniAppOriginAllowed(expected, Uri.parse(attack)),
        isFalse,
        reason: attack,
      );
    }
    expect(miniAppOriginAllowed(expected, null), isFalse);
  });
  test('HTTP is accepted only on loopback origins with an exact port', () {
    for (final host in ['localhost', '127.0.0.1', '[::1]']) {
      final expected = Uri.parse('http://$host:5177/bookings');
      expect(miniAppOriginAllowed(expected, expected), isTrue);
      expect(
        miniAppOriginAllowed(expected, Uri.parse('http://$host:5178')),
        isFalse,
      );
    }
    final remote = Uri.parse('http://192.168.1.10:5177');
    expect(miniAppOriginAllowed(remote, remote), isFalse);
  });
}
