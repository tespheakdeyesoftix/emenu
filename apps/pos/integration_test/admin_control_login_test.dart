import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_access.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/settings/admin_control_view.dart';
import 'package:emenu_pos/features/settings/operator_admin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _TestAccess extends RegisterAccess {
  _TestAccess(super.database);
  String? token;

  @override
  Future<String?> passwordSessionForOperator(String operatorId) async => token;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Admin Control shows its web login for missing and expired POS sessions and preserves denied access',
    (tester) async {
      expect(
        AdminControlView.configuredUrl(),
        isNotNull,
        reason: 'Run with --dart-define-from-file=config/production.json or a local Control deployment.',
      );
      final db = RegisterDatabase(NativeDatabase.memory());
      final access = _TestAccess(db);
      final register = RegisterController(db, access: access);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var status = HttpStatus.unauthorized;
      var requests = 0;
      server.listen((request) async {
        requests++;
        await request.drain<void>();
        request.response.statusCode = status;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          '{"code":"PERMISSION_DENIED","error":"Test response"}',
        );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      addTearDown(db.close);
      register.stage.value = RegisterStage.ready;
      register.operator.value = const RegisterOperator(
        id: 'fixture',
        email: 'owner@example.test',
        displayName: 'Test owner',
        role: 'owner',
        failedPins: 0,
        accessRevoked: false,
      );
      register.installation.value = RegisterInstallation(
        id: 1,
        apiOrigin: 'http://127.0.0.1:${server.port}',
        businessSlug: 'fixture',
        businessId: 'fixture',
        branchId: 'branch',
        profileId: 'profile',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => OperatorAdminScreen.open(context, register),
                child: const Text('Open Control'),
              ),
            ),
          ),
        ),
      );

      Future<void> waitFor(bool Function() condition) async {
        final timer = Stopwatch()..start();
        while (!condition() && timer.elapsed < const Duration(seconds: 55)) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(condition(), isTrue);
      }

      for (final token in [null, 'expired-test-session']) {
        access.token = token;
        await tester.tap(find.text('Open Control'));
        await waitFor(
          () =>
              find.byType(InAppWebView).evaluate().isNotEmpty &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty,
        );
        // On /login the loading indicator clears only after the HTML password
        // field has a rendered layout box inside the native browser.
        expect(requests, token == null ? 0 : 1);
        await tester.tap(find.byIcon(Icons.close));
        await waitFor(() => find.text('Open Control').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
      }
      status = HttpStatus.forbidden;
      await tester.tap(find.text('Open Control'));
      await waitFor(() => find.text('PERMISSION_DENIED').evaluate().isNotEmpty);
      expect(find.byType(InAppWebView), findsNothing);
    },
  );
}
