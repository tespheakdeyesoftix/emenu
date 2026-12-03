import 'package:flutter/services.dart';

import '../../core/pos_api.dart';
import 'customer_display_models.dart';

abstract class CustomerDisplayPlatform {
  void Function()? onDisplaysChanged;
  void Function(bool manual)? onClosed;
  Future<List<CustomerScreen>> screens();
  Future<void> open(String id);
  Future<void> close();
  Future<void> stopMedia() async {}
  Future<void> publish(Json snapshot);
  void dispose();
}

class NativeCustomerDisplay extends CustomerDisplayPlatform {
  NativeCustomerDisplay() {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'closed') {
        onClosed?.call(call.arguments != 'system');
      }
      if (call.method == 'displaysChanged') {
        onDisplaysChanged?.call();
      }
    });
  }
  static const channel = MethodChannel('emenu/customer_display');
  @override
  Future<List<CustomerScreen>> screens() async {
    final rows = await channel.invokeListMethod<dynamic>('screens') ?? [];
    return rows.map((row) => CustomerScreen.fromJson(jsonObject(row))).toList();
  }

  @override
  Future<void> open(String id) => channel.invokeMethod('open', {'id': id});
  @override
  Future<void> close() => channel.invokeMethod('close');
  @override
  Future<void> stopMedia() => channel.invokeMethod('stopMedia');
  @override
  Future<void> publish(Json snapshot) =>
      channel.invokeMethod('publish', snapshot);
  @override
  void dispose() => channel.setMethodCallHandler(null);
}
