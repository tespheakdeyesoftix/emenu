import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_access.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/printing/receipt_assets.dart';
import 'package:emenu_pos/features/printing/templates/pos_receipt.dart';
import 'package:emenu_pos/features/settings/setting_services.dart';
import 'package:emenu_pos/features/settings/receipt_settings_update.dart';

import 'package:timezone/data/latest_all.dart' as tz;
import 'package:emenu_pos/features/printing/receipt_printing.dart';
import 'package:emenu_pos/features/printing/printer_mapping_store.dart';
import 'package:emenu_pos/features/printing/receipt_print_service.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_template.dart';

import 'receipt_printing_test.dart' show RecordingPrinter;

const origin = 'https://bakery.example';
const scope = {'_api_origin': origin, '_business_id': 'bakery'};
const png =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAECAYAAACzzX7wAAAAFUlEQVR4nGNkYGD4z4AHMOGTpI4CAIIUAQeqcFo1AAAAAElFTkSuQmCC';

class Access extends RegisterAccess {
  Access(super.db);
  @override
  Future<T> withSession<T>(
    PosApi api,
    String operatorId,
    Future<T> Function(String) request, {
    String? profileId,
  }) {
    expect(profileId, 'register');
    return request('profile-session');
  }
}

class TestRegister extends RegisterController {
  TestRegister(RegisterDatabase db, this.api) : super(db, access: Access(db));
  @override
  final PosApi api;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('receipt-assets-');
  });
  tearDown(() => dir.delete(recursive: true));

  test('shared variant images and fallback are cached once per API and business and reopen offline', () async {
    var online = true;
    final requests = <Uri>[];
    ReceiptAssets cache() => ReceiptAssets(
      directory: () async => dir,
      download: (url) async {
        requests.add(url);
        return online
            ? http.Response.bytes(base64Decode(png), 200)
            : http.Response('offline', 503);
      },
    );
    final config = {
      ...scope,
      'receipt_logo_url': '/media/fallback',
      'pos_receipt': {
        'logo_url': '/media/shared',
        'bank_qr_url': '/media/qr',
        'variants': [
          {'logo_url': '$origin/media/shared', 'bank_qr_url': '/media/qr'},
        ],
      },
    };
    await warmReceiptAssets(config, cache: cache());
    expect(
      requests.map((r) => r.toString()),
      unorderedEquals([
        '$origin/media/shared',
        '$origin/media/qr',
        '$origin/media/fallback',
      ]),
    );
    online = false;
    for (final url in ['/media/shared', '/media/qr', receiptLogoUrl(config)!]) {
      final image = (await cache().image(scope, url))!;
      expect((image.width, image.height), (8, 4));
      image.dispose();
    }
    final mappings = PrinterMappingStore(directory: () async => dir);
    await mappings.save('station', 'receipt', [
      const ReceiptPrinterSettings(name: 'Test'),
    ]);
    final printer = RecordingPrinter();
    final spool = ReceiptPrinting(
      service: ReceiptPrintService(printer: printer),
      mappings: mappings,
      assets: cache(),
    );
    final configForPrint = {
      ...config,
      'pos_receipt': const PosReceiptSettings(bankQrUrl: '/media/qr').toJson(),
      '_printer_scope': 'station',
      '_printer_directory': [
        {'id': 'receipt', 'printer_type': 'Receipt Printer'},
      ],
    };
    for (final event in ReceiptPrintEvent.values) {
      await spool.printBatch(
        [PosReceiptSettings.sample({}, event)],
        configForPrint,
        event,
      );
    }
    expect(printer.jobs, hasLength(2));
    expect(requests, hasLength(3));
    for (final other in [
      {...scope, '_business_id': 'other'},
      {...scope, '_api_origin': 'https://other.example'},
    ]) {
      await expectLater(
        cache().bytes(other, '/media/shared'),
        throwsFormatException,
      );
    }
    expect(requests, hasLength(5));
    final legacy = await cache().extractLegacy(scope, {
      'logo_png': png,
      'variants': [
        {'bank_qr_png': png},
      ],
    });
    expect(jsonEncode(legacy), isNot(contains(png)));
    expect(legacy['logo_url'], legacy['variants'][0]['bank_qr_url']);
    expect(await cache().bytes(scope, legacy['logo_url']), base64Decode(png));
    await cache().rememberTransfer(
      ['scope', 'operator', 'variant'],
      'logo',
      legacy['logo_url'],
    );
    expect(
      await cache().pendingTransfer(['scope', 'operator', 'variant'], 'logo'),
      legacy['logo_url'],
    );
  });

  test(
    'legacy profile cache converts on read and both images survive restart',
    () async {
      final cache = ReceiptAssets(directory: () async => dir);
      final file = File('${dir.path}/register.db');
      var db = RegisterDatabase(NativeDatabase(file), receiptAssets: cache);
      try {
        await db
            .into(db.registerInstallations)
            .insert(
              const RegisterInstallation(
                id: 1,
                apiOrigin: origin,
                businessSlug: 'bakery',
                businessId: 'bakery',
                branchId: 'main',
                profileId: 'register',
              ),
            );
        final legacy = {
          ...const PosReceiptSettings().toJson(),
          'logo_png': png,
          'extra_preference': true,
          'variants': [
            {
              'bank_qr_png': png,
              'template_name': 'KH',
              'template_id': 'pos_receipt',
            },
          ],
        };
        await db
            .into(db.profileSnapshots)
            .insert(
              ProfileSnapshotsCompanion.insert(
                profileId: 'register',
                refreshedAt: DateTime.now(),
                payload: jsonEncode({
                  'context': {
                    'profile': {
                      'config': {'pos_receipt': legacy},
                    },
                  },
                }),
              ),
            );
        await db.readSnapshot('register');
        expect(
          (await db.profileSnapshot('register'))!.payload,
          isNot(contains(png)),
        );
        await db.close();
        db = RegisterDatabase(NativeDatabase(file), receiptAssets: cache);
        final raw = (await db.readSnapshot(
          'register',
        ))!['context']['profile']['config'];
        final variants = PosReceiptSettings.templates(jsonObject(raw));
        expect(variants.first.toJson()['extra_preference'], isTrue);
        expect(variants.last.bankQrUrl, variants.first.logoUrl);
        expect(
          await cache.bytes(scope, variants.first.logoUrl!),
          base64Decode(png),
        );
      } finally {
        await db.close();
      }
    },
  );

  for (final migrationStatus in [200, 409]) {
    test(
      'migration $migrationStatus refreshes active context before using receipt URLs',
      () async {
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final paths = <String>[];
        final api = PosApi(
          origin,
          client: MockClient((request) async {
            paths.add(request.url.path);
            expect(request.headers['authorization'], 'Bearer session');
            if (request.url.path.endsWith('/migrate-images')) {
              expect(request.method, 'POST');
              return http.Response('{}', migrationStatus);
            }
            if (request.url.path.endsWith('/context')) {
              return http.Response(
                jsonEncode({
                  'business': {'id': 'bakery'},
                  'operator': {'role': 'manager'},
                  'profile': {
                    'config': {
                      'pos_receipt': {
                        'template_id': 'pos_receipt',
                        'logo_url': '$origin/media/converted',
                        'variants_version': 4,
                      },
                    },
                  },
                }),
                200,
              );
            }
            return http.Response(
              '{"customers":[],"tables":[],"products":[]}',
              200,
            );
          }),
        );
        addTearDown(api.close);
        final data = await Access(db).prepareProfile(
          api,
          'session',
          context: {
            'operator': {'role': 'manager'},
            'profile': {
              'config': {
                'pos_receipt': {
                  'variants': [
                    {'logo_png': png},
                  ],
                },
              },
            },
          },
        );
        expect(paths.first, endsWith('/migrate-images'));
        expect(paths[1], endsWith('/context'));
        expect(
          data['context']['profile']['config']['pos_receipt']['variants_version'],
          4,
        );
      },
    );
  }
  test('authenticated PNG upload, failure retry, metadata removal and stale version reconciliation', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final bytes = base64Decode(png);
    var fail = true;
    final kinds = <String>[];
    final puts = <Json>[];
    final original = PosReceiptSettings(
      logoUrl: '/media/old',
      footer: 'old',
    ).toJson();
    final client = MockClient((req) async {
      expect(req.headers['Authorization'], 'Bearer profile-session');
      if (req.url.path.endsWith('/images')) {
        final body = latin1.decode(req.bodyBytes);
        final kind = body.contains('\r\nbank_qr\r\n') ? 'bank_qr' : 'logo';
        kinds.add(kind);
        expect(
          req.headers['content-type'],
          startsWith('multipart/form-data; boundary='),
        );
        expect(req.bodyBytes.length, lessThan(192 * 1024));
        expect(body, contains('name="file"'));
        expect(body, contains(latin1.decode(bytes)));
        if (fail) return http.Response('{"error":"Offline"}', 503);
        return http.Response(
          jsonEncode({
            'kind': kind,
            'url': '$origin/media/$kind',
            'id': kind,
            'width': 8,
            'height': 4,
            'bytes': bytes.length,
          }),
          201,
        );
      }
      if (req.method == 'GET')
        return http.Response(
          jsonEncode({
            'pos_receipt': {
              ...original,
              'address': 'Changed remotely',
              'variants_version': 2,
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      final body = jsonObjectFromString(utf8.decode(req.bodyBytes));
      puts.add(body);
      if (puts.length == 1) return http.Response('{"error":"Stale"}', 409);
      return http.Response(
        jsonEncode({
          'pos_receipt': {...body, 'variants_version': 3},
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final register = TestRegister(db, PosApi(origin, client: client));
    addTearDown(register.api.close);
    register.installation.value = const RegisterInstallation(
      id: 1,
      apiOrigin: origin,
      businessSlug: 'bakery',
      businessId: 'bakery',
      branchId: 'main',
      profileId: 'register',
    );
    register.operator.value = const RegisterOperator(
      id: 'manager',
      email: 'm@example.test',
      displayName: 'Manager',
      role: 'manager',
      failedPins: 0,
      accessRevoked: false,
    );
    register.snapshot.value = {
      'context': {
        'profile': {
          'id': 'register',
          'config': {'pos_receipt': original},
        },
      },
    };
    final cache = ReceiptAssets(
      directory: () async => dir,
      download: (_) => throw StateError('Unexpected download'),
    );
    final service = SettingService(register, assets: cache);
    final ref = await cache.stage(scope, bytes);
    await expectLater(
      service.uploadStaged(service.scope, 'logo', ref),
      throwsA(isA<PendingReceiptUpload>()),
    );
    expect(register.config['pos_receipt']['logo_url'], '/media/old');
    fail = false;
    for (final kind in ['logo', 'bank_qr']) {
      final url = await service.uploadStaged(service.scope, kind, ref);
      expect(await cache.bytes(scope, url), bytes);
    }
    expect(kinds, ['logo', 'logo', 'bank_qr']);
    final variant = PosReceiptSettings(
      templateName: 'KH',
      bankQrUrl: '$origin/media/bank_qr',
    );
    await service.saveReceiptVariants(
      service.scope,
      PosReceiptSettings(footer: 'new', bankQrUrl: variant.bankQrUrl),
      [variant],
      expectedVersion: 0,
      baseline: original,
    );
    expect(puts.last['expected_variants_version'], 2);
    expect(puts.last['address'], 'Changed remotely');
    expect(puts.last['footer'], 'new');
    expect(puts.last.containsKey('logo_url'), isTrue);
    expect(puts.last['logo_url'], isNull);
    expect(puts.last['variants'][0]['bank_qr_url'], variant.bankQrUrl);
    await service.saveReceiptVariants(
      service.scope,
      const PosReceiptSettings(),
      const [],
      expectedVersion: 3,
      baseline: jsonObject(register.config['pos_receipt']),
    );
    expect(puts.last.containsKey('bank_qr_url'), isTrue);
    expect(puts.last['bank_qr_url'], isNull);
    expect(puts.last.containsKey('logo_url'), isFalse);
    expect(jsonEncode(puts), isNot(contains('_png')));
    expect(jsonEncode(puts), isNot(contains('local-receipt:')));
    expect(
      () => reconcileReceipt({'footer': 'a'}, {'footer': 'b'}, {'footer': 'c'}),
      throwsFormatException,
    );
  });
}
