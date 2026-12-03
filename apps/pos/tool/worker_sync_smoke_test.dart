import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'worker_sync_smoke.dart' as smoke;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  test(
    'paired tills replay offline operations against the isolated Worker',
    () async {
      await smoke.runSmoke(
        report: (result) => print('POS_SMOKE_RESULT ${jsonEncode(result)}'),
      );
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
