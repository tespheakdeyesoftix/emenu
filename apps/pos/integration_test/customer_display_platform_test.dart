import 'dart:io';
import 'dart:ui' as ui;

import 'package:barcode/barcode.dart';
import 'package:emenu_pos/main.dart' as pos;
import 'package:emenu_pos/features/customer_display/customer_display_models.dart';
import 'package:emenu_pos/features/customer_display/customer_display_media.dart';
import 'package:emenu_pos/features/customer_display/customer_display_platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

@pragma('vm:entry-point')
void customerDisplayMain() => pos.customerDisplayMain();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native customer screen renders all modes and reopens independently',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: Text('Cashier remains on the main screen')),
          ),
        ),
      );
      final platform = NativeCustomerDisplay();
      final screens = await platform.screens();
      expect(
        screens,
        isNotEmpty,
        reason: 'Connect an external monitor or enable an Android simulated secondary display.',
      );
      final folder = await getTemporaryDirectory();
      final qr = File('${folder.path}/customer-display-smoke-qr.png');
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
      final paint = Paint()..color = Colors.black;
      for (final element in Barcode.qrCode().make(
        'CUSTOMER DISPLAY TEST - NOT FOR PAYMENT',
        width: 256,
        height: 256,
      )) {
        if (element is BarcodeBar && element.black) {
          canvas.drawRect(
            Rect.fromLTWH(
              element.left,
              element.top,
              element.width,
              element.height,
            ),
            paint,
          );
        }
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage(256, 256);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await qr.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
      Future<Map<String, dynamic>> status(String expected) async {
        for (var attempt = 0; attempt < 80; attempt++) {
          final state = await NativeCustomerDisplay.channel
              .invokeMapMethod<String, dynamic>('status');
          if (state?['mode'] == expected) {
            expect(state!['last_error'], isNull);
            expect(state['width'], greaterThan(0));
            expect(state['width'], screens.first.width);
            expect(state['height'], screens.first.height);
            return state;
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        fail('Customer engine did not render $expected');
      }

      final base = <String, dynamic>{
        'business': 'The Garden Café',
        'language': 'en',
        'currency': 'USD',
        'settings': const CustomerDisplaySettings(enabled: true).toJson(),
        'lines': [
          {
            'name': 'Signature coffee',
            'quantity': 2,
            'details': 'Large · Oat milk',
            'total': 800,
          },
        ],
        'total': 800,
        'subtotal': 800,
        'payment': {
          'name': 'BANK QR · DEMO',
          'currency': 'USD',
          'amount': 800,
          'qr': qr.path,
        },
        'success': {
          'total': 800,
          'currency': 'USD',
          'received': {'USD': 1000},
          'change': {'USD': 200},
        },
      };
      try {
        await platform.open(screens.first.id);
        await tester.runAsync(() => status('idle'));
        for (final mode in ['order', 'payment', 'success', 'idle']) {
          await platform.publish({...base, 'mode': mode});
          final state = await tester.runAsync(() => status(mode));
          debugPrint(
            'Customer screen rendered $mode at ${state!['width']} × ${state['height']}',
          );
          await tester.pump(const Duration(milliseconds: 400));
        }
        const videoUrl = String.fromEnvironment('CUSTOMER_DISPLAY_VIDEO_URL');
        if (videoUrl.isNotEmpty) {
          final media = CustomerDisplayMedia();
          try {
            final path = await tester.runAsync(
              () => media.resolve(
                'display-integration-test',
                Uri.parse(videoUrl),
                videoUrl,
                video: true,
              ),
            );
            await platform.publish({
              ...base,
              'mode': 'idle',
              'settings': const CustomerDisplaySettings(
                enabled: true,
                promotionMode: 'video',
              ).toJson(),
              'media': [
                {'type': 'video', 'path': path},
              ],
            });
            await tester.runAsync(() async {
              for (var attempt = 0; attempt < 150; attempt++) {
                final state = await NativeCustomerDisplay.channel
                    .invokeMapMethod<String, dynamic>('status');
                expect(state?['last_error'], isNull);
                expect(state?['video_error'], isNull);
                if (state?['video_playing'] == true) {
                  debugPrint('Customer display video playback verified');
                  return;
                }
                await Future<void>.delayed(const Duration(milliseconds: 100));
              }
              fail('Video did not start on the secondary screen');
            });
            await platform.stopMedia();
            final stopped = await NativeCustomerDisplay.channel
                .invokeMapMethod<String, dynamic>('status');
            expect(stopped?['video_playing'], isFalse);
            await platform.publish({...base, 'mode': 'idle'});
          } finally {
            media.dispose();
          }
        }
        await platform.stopMedia();
        await platform.close();
        expect(
          await NativeCustomerDisplay.channel.invokeMethod('status'),
          isNull,
        );
        await platform.open(screens.first.id);
        await tester.runAsync(() => status('idle'));
        expect(find.text('Cashier remains on the main screen'), findsOneWidget);
      } finally {
        await platform.stopMedia();
        await platform.close();
        platform.dispose();
        await qr.delete();
      }
    },
  );
}
