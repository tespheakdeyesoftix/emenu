import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'customer_display.dart';

/// Imported by package URI so Android can find this library in both production
/// and integration-test bundles, regardless of the cashier's root entrypoint.
@pragma('vm:entry-point')
void customerDisplayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const CustomerDisplayApp());
}
