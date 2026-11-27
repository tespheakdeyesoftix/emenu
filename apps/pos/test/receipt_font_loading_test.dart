import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a failed font load can be retried by the next receipt', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    try {
      await expectLater(ReceiptFonts.load(), throwsA(isA<FlutterError>()));
    } finally {
      messenger.setMockMessageHandler('flutter/assets', null);
    }

    await ReceiptFonts.load();
  });
}
