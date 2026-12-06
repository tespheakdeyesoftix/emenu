import 'dart:async';
import 'dart:convert';

import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/settings/app_update_service.dart';
import 'package:emenu_pos/features/settings/widgets/check_for_update_widget.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

const _release = <String, dynamic>{
  'version': '1.10.0',
  'build_number': 18,
  'download_url': 'https://downloads.example.test/epos/installer',
  'published_on': '2026-12-05',
  'release_notes': 'Faster catalog navigation.',
};

http.Response _reply(String platform, Json? release) =>
    http.Response(jsonEncode({'platform': platform, 'release': release}), 200);

Future<void> _mount(
  WidgetTester tester,
  TargetPlatform platform,
  Size size,
  Future<http.Response> Function(http.Request) respond, {
  Future<bool> Function(Uri)? openDownload,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    GetMaterialApp(
      theme: ThemeData(platform: platform),
      locale: const Locale('en'),
      translations: PosTranslations(),
      home: Scaffold(
        body: CheckForUpdateWidget(
          apiOrigin: 'https://pos.example.test',
          service: AppUpdateService(
            apiFactory: (origin) => PosApi(origin, client: MockClient(respond)),
          ),
          openDownload: openDownload,
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('check-for-update')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'ePOS',
      packageName: 'emenu_pos',
      version: '1.9.0',
      buildNumber: '17',
      buildSignature: '',
    );
  });

  test('release comparison uses numeric versions and breaks ties by build', () {
    final installed = AppReleaseVersion('1.9.0', 17);
    expect(
      AppReleaseVersion('1.10.0', 18).compareTo(installed),
      greaterThan(0),
    );
    expect(AppReleaseVersion('1.9.0', 18).compareTo(installed), greaterThan(0));
    expect(AppReleaseVersion('1.9.0', 17).compareTo(installed), 0);
    expect(AppReleaseVersion('1.8.9', 99).compareTo(installed), lessThan(0));
    for (final url in [
      'http://example.test',
      'file:///installer.exe',
      'https://user@example.test',
    ]) {
      expect(
        () => AppRelease.fromJson({..._release, 'download_url': url}),
        throwsFormatException,
      );
    }
  });

  for (final (platform, key, size) in [
    (TargetPlatform.windows, 'windows', const Size(580, 720)),
    (TargetPlatform.android, 'android', const Size(1024, 720)),
    (TargetPlatform.iOS, 'ios', const Size(390, 844)),
  ]) {
    testWidgets(
      '$key checks the installed app and opens the published download',
      (tester) async {
        final ready = Completer<http.Response>();
        final opened = <Uri>[];
        await _mount(
          tester,
          platform,
          size,
          (request) {
            expect(request.method, 'GET');
            expect(
              request.url.path,
              '${ApiEndpoint.prefix}${ApiEndpoint.appRelease}',
            );
            expect(request.url.queryParameters, {'platform': key});
            expect(request.headers['authorization'], isNull);
            return ready.future;
          },
          openDownload: (url) async {
            opened.add(url);
            return opened.length > 1;
          },
        );

        expect(find.text('Checking for updates…'), findsOneWidget);
        expect(
          find.byType(AlertDialog),
          key == 'windows' ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(AppBar),
          key == 'windows' ? findsNothing : findsOneWidget,
        );
        ready.complete(_reply(key, _release));
        await tester.pumpAndSettle();

        expect(find.text('An update is available'), findsOneWidget);
        expect(find.text('v1.9.0+17'), findsOneWidget);
        expect(find.text('v1.10.0+18'), findsOneWidget);
        expect(find.text('05/12/2026'), findsOneWidget);
        expect(find.text('Faster catalog navigation.'), findsOneWidget);
        final button = find.text('Download update');
        expect(opened, isEmpty);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          find.text('Could not open the download link. Try again.'),
          findsOneWidget,
        );
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          opened,
          List.filled(2, Uri.parse(_release['download_url'] as String)),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Android explains endpoint errors and requires a higher build', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'ePOS',
      packageName: 'com.emenu.emenu_pos',
      version: '0.1.3',
      buildNumber: '2004',
      buildSignature: '',
    );
    var requests = 0;
    await _mount(tester, TargetPlatform.android, const Size(390, 844), (
      request,
    ) async {
      requests++;
      return switch (requests) {
        1 => http.Response('{"code":"INVALID_POS_SESSION"}', 401),
        2 => http.Response('{"code":"APP_RELEASE_UNAVAILABLE"}', 503),
        _ => _reply('android', {
          ..._release,
          'version': '0.1.4',
          'build_number': requests == 3 ? 5 : 2005,
        }),
      };
    });
    await tester.pumpAndSettle();
    expect(find.text('v0.1.3+2004'), findsOneWidget);
    final retry = find.text('Check again');
    final download = find.text('Download update');
    for (final message in [
      'app_update_endpoint_missing',
      'app_update_invalid_release',
      'app_update_android_build_too_low',
    ]) {
      expect(find.text(message.tr), findsOneWidget);
      expect(download, findsNothing);
      await tester.tap(retry);
      await tester.pumpAndSettle();
    }
    expect(find.text('v0.1.4+2005'), findsOneWidget);
    expect(download, findsOneWidget);
  });

  testWidgets('retry distinguishes a publish gap, offline and up-to-date app', (
    tester,
  ) async {
    var requests = 0;
    await _mount(tester, TargetPlatform.windows, const Size(1000, 720), (
      request,
    ) async {
      requests++;
      if (requests == 2) throw http.ClientException('Offline');
      return _reply(
        'windows',
        requests == 1
            ? null
            : {..._release, 'version': '1.9.0', 'build_number': 17},
      );
    });
    await tester.pumpAndSettle();
    expect(
      find.text('No release has been published for this platform yet.'),
      findsOneWidget,
    );
    expect(find.text('Download update'), findsNothing);
    final retry = find.text('Check again');
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(
      find.text('Connect to the internet and check again.'),
      findsOneWidget,
    );
    expect(find.text('v1.9.0+17'), findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('Your app is up to date'), findsOneWidget);
    expect(find.text('Download update'), findsNothing);
  });
}
