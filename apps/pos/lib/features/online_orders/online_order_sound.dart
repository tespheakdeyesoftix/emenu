import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Uses the device's alert volume and sound preferences.
class OnlineOrderSound {
  static const _channel = MethodChannel('emenu/notification_sound');

  static Future<void> play() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _channel.invokeMethod<void>('play');
      } else {
        await SystemSound.play(SystemSoundType.alert);
      }
    } catch (error) {
      // Audio failure must not interrupt receiving or reviewing an order.
      debugPrint('Online-order notification sound unavailable: $error');
    }
  }
}
