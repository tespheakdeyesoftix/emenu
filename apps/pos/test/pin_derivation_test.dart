import 'package:emenu_pos/core/pin_derivation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native PIN verification matches the existing PBKDF2 format', () async {
    final bytes = await deriveRegisterPin(
      '012345',
      List.generate(32, (i) => i),
    );
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    expect(
      hex,
      '7a364d38526800dc43cf8348ed8ad08ebc05489889caf604b6b2b6042776c1cf',
    );
  });
}
