import 'dart:convert';
import 'dart:typed_data';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_shift_reports.dart';
import 'package:emenu_pos/core/telegram_notifications.dart';
import 'package:emenu_pos/core/telegram_receipts.dart';
import 'package:emenu_pos/core/telegram_shift_reports.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/settings/widgets/telegram_notification_setting.dart';
import 'package:emenu_pos/features/shifts/thermal_report_paper.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

const _profileSettings = {
  'chat_id': '-1001234567890',
  'has_bot_token': true,
  'sale_closed': true,
  'working_day_closed': true,
};
const _fakeToken = '123456789:fake-test-bot-token-000000';

Json _credentials([Map<String, Object?> changes = const {}]) => {
  'telegram_notifications': {
    ..._profileSettings,
    'bot_token': _fakeToken,
    ...changes,
  },
};

Future<ReceiptTestRegister> _register() async {
  final register = await ReceiptTestRegister.create((_, _, _) async {});
  addTearDown(register.database.close);
  final snapshot = register.snapshot.value!;
  snapshot['context']['profile']['config']['telegram_notifications'] =
      _profileSettings;
  await register.database.saveSnapshot('front', snapshot);
  return register;
}

class _TestMessageRegister extends ReceiptTestRegister {
  _TestMessageRegister(ReceiptTestRegister fixture)
    : super(fixture.database, fixture.printReceipts, fixture.openDrawer) {
    installation.value = fixture.installation.value;
    operator.value = fixture.operator.value;
    snapshot.value = fixture.snapshot.value;
  }

  TelegramCloseEvent? sent;
  TelegramSaleDelivery? sentDelivery;
  TelegramReportDelivery? sentReport;

  @override
  Future<void> sendTelegramTest(
    TelegramCloseEvent event, {
    TelegramSaleDelivery saleDelivery = const TelegramSaleDelivery(),
    TelegramReportDelivery reportDelivery = const TelegramReportDelivery(),
  }) async {
    sent = event;
    sentDelivery = saleDelivery;
    sentReport = reportDelivery;
  }
}

class _TestReceiptExporter extends TelegramReceiptExporter {
  int renders = 0;

  @override
  Future<List<TelegramReceiptPart>?> export({
    required TelegramSaleFormat format,
    required Json receiptSettings,
    required Json assets,
    required ReceiptData Function() receipt,
    required bool Function() canRender,
  }) async {
    renders++;
    expect(format, TelegramSaleFormat.image);
    expect(receiptSettings['template_name'], 'Compact');
    expect(receipt().status, 'paid');
    return [
      (extension: 'png', bytes: Uint8List.fromList('image-one'.codeUnits)),
      (extension: 'jpg', bytes: Uint8List.fromList('image-two'.codeUnits)),
    ];
  }
}

Json _withCompactReceipt(ReceiptTestRegister register) {
  final context = register.context;
  final profile = context['profile'] as Map;
  final config = profile['config'] as Map;
  final receipt = jsonObject(config['pos_receipt']);
  config['pos_receipt'] = {
    ...receipt,
    'variants': [
      {
        ...receipt,
        'template_name': 'Compact',
        'paper_mm': 58,
        'show_logo': false,
        'paid_title': 'Telegram Receipt',
        'footer': 'Thank you for visiting',
        'product_language': 'en',
        'items': {'item_divider': true},
      },
    ],
  };
  return context;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz.initializeTimeZones);

  test('only configured close events are enabled', () {
    expect(PosTelegramSettings(_profileSettings).events, [
      TelegramCloseEvent.sale,
      TelegramCloseEvent.working,
    ]);
    expect(
      PosTelegramSettings({..._profileSettings, 'has_bot_token': false}).events,
      isEmpty,
    );
    expect(
      PosTelegramSettings({..._profileSettings, 'chat_id': ''}).events,
      isEmpty,
    );
  });

  test('working day report language can override or follow the POS', () async {
    final original = Get.locale;
    addTearDown(() => Get.locale = original);
    Get.locale = const Locale('km');
    final report = sampleTelegramReport(day: true, currency: 'USD');
    for (final (language, title, dateLabel) in [
      (TelegramReportLanguage.pos, 'របាយការណ៍ថ្ងៃធ្វើការ', 'កាលបរិច្ឆេទ'),
      (TelegramReportLanguage.km, 'របាយការណ៍ថ្ងៃធ្វើការ', 'កាលបរិច្ឆេទ'),
      (TelegramReportLanguage.en, 'Working Day Report', 'Date'),
    ]) {
      final saved = TelegramReportDelivery(language: language).toJson();
      final delivery = TelegramReportDelivery.fromJson(saved);
      expect(delivery.language, language);
      final lines = await telegramReportLines(
        report,
        const {'currency': 'USD'},
        delivery,
        day: true,
        manager: true,
      );
      expect(lines.first.label, title);
      expect(
        lines.singleWhere((line) => line.label == dateLabel).amount,
        '04/12/2026',
      );
      expect(lines.map((line) => line.amount), contains('Sample Manager'));
      expect(Get.locale, const Locale('km'));
    }
    expect(
      TelegramReportDelivery.fromJson({}).language,
      TelegramReportLanguage.pos,
    );
  });

  test('long receipts split into safe, preformatted Telegram messages', () {
    final longText = 'x' * 4095;
    final messages = TelegramMessageText.preformatted(
      '$longText😀\nExtra & <milk>',
    );
    expect(messages, [
      '<pre>$longText</pre>',
      '<pre>😀\nExtra &amp; &lt;milk&gt;</pre>',
    ]);
  });

  test(
    'Telegram report places values on one right edge and wraps long fields',
    () {
      final rows = telegramReportText(const [
        TicketLine.section('Sales'),
        TicketLine.divider(),
        TicketLine('Total', r'$1,234.50'),
        TicketLine('Cash', r'$20.00'),
        TicketLine('Closed by', 'Sample Cashier with a long name'),
        TicketLine('Received cash after currency rounding', r'$10.00'),
      ]).split('\n');
      expect(rows[1], 'Sales');
      expect(rows[2].length, 36);
      expect(rows[3], startsWith('Total'));
      expect(rows[3], endsWith(r'$1,234.50'));
      expect(rows[4], startsWith('Cash'));
      expect(rows[4], endsWith(r'$20.00'));
      expect(rows[5], endsWith('Sample Cashier with a'));
      expect(rows[6], endsWith('long name'));
      expect(rows[7], endsWith(r'$10.00'));
      expect(rows[7], startsWith('Received cash after currency'));
      expect(rows[8], 'rounding');
      for (final row in rows.sublist(3, 8)) {
        expect(row.length, 36);
      }
    },
  );

  test(
    'checkout queues a receipt and deletes each attachment after delivery',
    () async {
      final register = await _register();
      _withCompactReceipt(register);
      await register.database.saveSnapshot('front', register.snapshot.value!);
      final exporter = _TestReceiptExporter();
      final service = TelegramNotifications(
        register.database,
        receiptExporter: exporter,
      );
      const options = TelegramSaleDelivery(
        format: TelegramSaleFormat.image,
        templateKey: 'compact',
      );
      await service.saveSettings('front', saleDelivery: options);
      expect(
        (await service.editorSettings('front')).saleDelivery.toJson(),
        options.toJson(),
      );
      register.addSampleSale();
      final paid = await register.sales.checkout([
        {
          'payment_type_id': 'cash',
          'currency': 'USD',
          'amount_minor': register.sales.cartTotal,
          'entry_type': 'tender',
        },
      ], printReceipt: false);
      expect(paid, isNotNull);
      expect(
        await register.database
            .customSelect('SELECT part FROM telegram_receipt_parts')
            .get(),
        isEmpty,
      );
      // The queued job retains the selected settings even after this template changes.
      await service.saveSettings(
        'front',
        saleDelivery: const TelegramSaleDelivery(),
      );

      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return requests.length == 2
            ? http.Response('{"ok":false,"parameters":{"retry_after":2}}', 429)
            : http.Response('{"ok":true}', 200);
      });
      addTearDown(client.close);
      Future<Duration?> deliver({bool idle = true}) => service.deliverNext(
        profileId: 'front',
        readCredentials: () async => _credentials(),
        isCurrent: () => true,
        canRenderReceipt: () => idle,
        client: client,
      );
      Future<List<int>> storedParts() async =>
          (await register.database
                  .customSelect(
                    'SELECT part FROM telegram_receipt_parts ORDER BY part',
                  )
                  .get())
              .map((row) => row.read<int>('part'))
              .toList();
      expect(await deliver(idle: false), isNull);
      expect(exporter.renders, 0);
      expect(requests, isEmpty);
      expect(await deliver(), isNull);
      expect(await storedParts(), [2]);
      expect(await deliver(), const Duration(seconds: 2));
      expect(await storedParts(), [2]);
      expect(await deliver(), isNull);
      expect(await storedParts(), isEmpty);
      expect(await deliver(), isNull);
      expect(exporter.renders, 1);
      expect(requests, hasLength(3));
      expect(
        requests.every((request) => request.url.path.endsWith('/sendPhoto')),
        isTrue,
      );
      expect(requests[0].body, contains('receipt-1.png'));
      expect(requests[1].body, contains('receipt-2.jpg'));
      expect(requests[2].body, contains('receipt-2.jpg'));
      final receipt = ReceiptData.completed(
        LocalSale.fromJson(jsonObject(paid!['sale'])),
        register.context,
      );
      final billNumber = receipt.value['bill']['number'];
      expect(
        requests.map((request) => request.body),
        everyElement(contains('name="caption"\r\n\r\n$billNumber\r\n')),
      );
      expect(
        await register.database
            .customSelect('SELECT command_id FROM telegram_receipt_jobs')
            .get(),
        isEmpty,
      );
      expect(
        await register.database
            .customSelect('SELECT command_id FROM telegram_notification_outbox')
            .get(),
        isEmpty,
      );
    },
  );

  test('send test uploads a rendered photo and a compressed PDF', () async {
    final register = await _register();
    final context = _withCompactReceipt(register);
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{"ok":true}', 200);
    });
    addTearDown(client.close);
    for (final format in [TelegramSaleFormat.image, TelegramSaleFormat.pdf]) {
      await register.telegramNotifications.sendTest(
        event: TelegramCloseEvent.sale,
        currency: 'USD',
        chatId: _profileSettings['chat_id'] as String,
        readCredentials: () async => _credentials(),
        isCurrent: () => true,
        context: context,
        apiOrigin: register.installation.value!.apiOrigin,
        saleDelivery: TelegramSaleDelivery(
          format: format,
          templateKey: 'compact',
        ),
        client: client,
      );
    }
    expect(requests.map((request) => request.url.pathSegments.last), [
      'sendPhoto',
      'sendDocument',
    ]);
    final photo = String.fromCharCodes(requests.first.bodyBytes);
    final pdf = String.fromCharCodes(requests.last.bodyBytes);
    expect(photo, contains('name="photo"'));
    expect(photo, contains('Test receipt\nSAMPLE-POS-PRINT-TEST'));
    expect(
      pdf,
      contains('name="document"; filename="SAMPLE-POS-PRINT-TEST.pdf"'),
    );
    expect(pdf, contains('%PDF'));
    expect(pdf, contains('/DCTDecode'));
  });

  for (final format in [TelegramSaleFormat.image, TelegramSaleFormat.pdf]) {
    test(
      'queued ${format.name} receipts use the bill number on upload and retry',
      () async {
        final register = await _register();
        final service = register.telegramNotifications;
        final context = _withCompactReceipt(register);
        await service.saveSettings(
          'front',
          saleDelivery: TelegramSaleDelivery(
            format: format,
            templateKey: 'compact',
          ),
        );
        final sale = LocalSale(
          id: 'local-sale',
          profileId: 'front',
          operatorId: 'owner',
          createdAt: DateTime.utc(2026, 12, 4, 4),
          total: 250,
          currency: 'USD',
          request: jsonEncode({
            'document_number': 'INV/0001',
            'exchange_rate': '4000',
            'quote': [
              {
                'product_name': 'Coffee',
                'quantity': 1,
                'unit_price_minor': 250,
                'subtotal_minor': 250,
                'total_minor': 250,
              },
            ],
          }),
        );
        await service.enqueue(
          profileId: 'front',
          commandId: 'receipt-a',
          event: TelegramCloseEvent.sale,
          context: context,
          result: {'sale': sale.toJson()},
        );

        final bodies = <String>[];
        final client = MockClient((request) async {
          bodies.add(String.fromCharCodes(request.bodyBytes));
          return bodies.length == 1
              ? http.Response(
                  '{"ok":false,"parameters":{"retry_after":2}}',
                  429,
                )
              : http.Response('{"ok":true}', 200);
        });
        addTearDown(client.close);
        Future<Duration?> deliver({required bool canRender}) =>
            service.deliverNext(
              profileId: 'front',
              readCredentials: () async => _credentials(),
              isCurrent: () => true,
              canRenderReceipt: () => canRender,
              client: client,
            );
        expect(await deliver(canRender: true), const Duration(seconds: 2));
        expect(await deliver(canRender: false), isNull);
        expect(bodies, hasLength(2));
        expect(
          bodies,
          everyElement(
            contains(
              format == TelegramSaleFormat.pdf
                  ? 'name="document"; filename="INV-0001.pdf"'
                  : 'name="caption"\r\n\r\nINV/0001\r\n',
            ),
          ),
        );
      },
    );
  }

  test(
    'a committed checkout queues one profile-specific Telegram message',
    () async {
      final register = await _register();
      final telegram = register.telegramNotifications;
      _withCompactReceipt(register);
      const options = TelegramSaleDelivery(templateKey: 'compact');
      await telegram.saveSettings('front', saleDelivery: options);
      expect(
        (await telegram.editorSettings('other')).saleDelivery.templateKey,
        '',
      );
      final snapshot = register.snapshot.value!;
      final catalog = jsonObject(snapshot['catalog']);
      final products = jsonRows(catalog['products']);
      const portion = {'id': 'large', 'label': 'Large', 'price_minor': 300};
      const oat = {'id': 'oat', 'label': 'Oat & milk', 'price_minor': 50};
      final coffee = {
        ...products.first,
        'name': 'Coffee <Special>',
        'portions': [portion],
        'modifier_groups': [
          {
            'id': 'milk',
            'label': 'Milk',
            'options': [oat],
          },
        ],
      };
      catalog['products'] = [coffee, products.last];
      snapshot['catalog'] = catalog;
      final context = jsonObject(snapshot['context']);
      final business = jsonObject(context['business']);
      business['sale_types'] = [
        {'code': 'dine_in', 'name': 'Dine-in'},
      ];
      context['business'] = business;
      context['payment_types'] = [
        ...jsonRows(context['payment_types']),
        {'id': 'card', 'name': 'Card', 'kind': 'card', 'currency': 'USD'},
      ];
      snapshot['context'] = context;
      await register.database.saveSnapshot('front', snapshot);
      register.sales.tableId.value = 'table';
      register.sales.guestCover.value = 3;
      register.sales.add(
        CartLine(
          coffee,
          portion: portion,
          modifiers: [oat],
          quantity: 2,
          discount: 25,
          note: 'Less ice',
        ),
      );
      register.sales.add(CartLine(products.last));
      register.sales.add(
        CartLine(
          coffee,
          portion: portion,
          modifiers: [oat],
          discount: 25,
          note: 'Extra ice',
        ),
      );
      register.sales.add(CartLine(coffee, portion: portion));
      final amount = register.sales.cartTotal;
      const tip = 100;
      final paid = await register.sales.checkout(
        [
          {
            'payment_type_id': 'cash',
            'currency': 'USD',
            'amount_minor': 600,
            'entry_type': 'tender',
          },
          {
            'payment_type_id': 'cash',
            'currency': 'USD',
            'amount_minor': 100,
            'entry_type': 'change',
          },
          {
            'payment_type_id': 'card',
            'currency': 'USD',
            'amount_minor': amount + tip - 500,
            'entry_type': 'tender',
          },
        ],
        tip: tip,
        printReceipt: false,
      );
      expect(paid, isNotNull);

      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (requests.length == 1) {
          return http.Response(
            '{"ok":false,"parameters":{"retry_after":3}}',
            429,
          );
        }
        return http.Response('{"ok":true}', 200);
      });
      addTearDown(client.close);
      Future<Duration?> send() => telegram.deliverNext(
        profileId: 'front',
        isCurrent: () => true,
        readCredentials: () async => _credentials(),
        client: client,
      );
      expect(await send(), const Duration(seconds: 3));
      expect(await send(), isNull);
      await send();
      expect(requests, hasLength(2));
      final request = requests.last;
      expect(request.method, 'POST');
      expect(
        request.url,
        Uri.https('api.telegram.org', '/bot$_fakeToken/sendMessage'),
      );
      expect(request.followRedirects, isFalse);
      final body = jsonObjectFromString(request.body);
      expect(body['chat_id'], _profileSettings['chat_id']);
      expect(body['parse_mode'], 'HTML');
      final message = body['text'] as String;
      expect(message, startsWith('<pre>'));
      expect(message, contains('Telegram Receipt'));
      expect(message, contains('Table A12'));
      expect(message, contains('Coffee'));
      expect(message, contains('&lt;Special&gt;'));
      expect(message, contains('Oat &amp;'));
      expect(message, contains('Less ice'));
      expect(message, contains('Extra ice'));
      expect(message, contains(RegExp(r'Subtotal +\$16\.00')));
      expect(message, contains(RegExp(r'Tip +\$1\.00')));
      expect(message, contains(RegExp(r'Total +\$18\.06')));
      expect(message, contains(RegExp(r'Cash USD +\$6\.00')));
      expect(message, contains(RegExp(r'Card +\$13\.06')));
      expect(message, contains(RegExp(r'Change · Cash USD +\$1\.00')));
      expect(message, contains('Thank you for visiting'));
      final rows = message.split('\n');
      expect(
        rows.where((line) => line == '-' * 34).length,
        greaterThanOrEqualTo(5),
      );
    },
  );

  test(
    'a test sends sample data directly and verifies the live chat',
    () async {
      final register = await _register();
      final telegram = register.telegramNotifications;
      final context = _withCompactReceipt(register);
      final sent = <Json>[];
      final client = MockClient((request) async {
        sent.add(jsonObjectFromString(request.body));
        return http.Response('{"ok":true}', 200);
      });
      addTearDown(client.close);
      Future<void> send(Json credentials) => telegram.sendTest(
        event: TelegramCloseEvent.sale,
        currency: 'USD',
        chatId: _profileSettings['chat_id'] as String,
        context: context,
        saleDelivery: const TelegramSaleDelivery(templateKey: 'compact'),
        readCredentials: () async => credentials,
        isCurrent: () => true,
        client: client,
      );
      await send(_credentials());
      expect(sent.single['chat_id'], _profileSettings['chat_id']);
      final message = sent.single['text'] as String;
      expect(message, startsWith('<pre>Test receipt\n'));
      expect(message, contains('Telegram Receipt'));
      expect(message, contains('SAMPLE-POS-PRINT-TEST'));
      expect(message, contains('Milk'));
      expect(message, contains('Oat milk'));
      expect(message, contains(RegExp(r'Total +\$8\.25')));
      expect(message, contains(RegExp(r'Cash +\$8\.25')));
      await expectLater(
        send(_credentials({'chat_id': '@another_chat'})),
        throwsFormatException,
      );
      expect(sent, hasLength(1));
      expect(
        await register.database
            .customSelect('SELECT command_id FROM telegram_notification_outbox')
            .get(),
        isEmpty,
      );
    },
  );

  test(
    'a close uses the business date and drops a changed destination',
    () async {
      final register = await _register();
      final telegram = register.telegramNotifications;
      final close = <String, dynamic>{
        'id': 'day',
        'business_date': '2026-12-03',
        'closed_at': '2026-12-03T17:30:00Z',
      };
      Future<void> enqueue(String id) => telegram.enqueue(
        profileId: 'front',
        commandId: id,
        event: TelegramCloseEvent.working,
        context: register.context,
        result: close,
      );
      await enqueue('stale');
      final rejectStale = MockClient(
        (_) async => throw StateError('Destination changed'),
      );
      addTearDown(rejectStale.close);
      await telegram.deliverNext(
        profileId: 'front',
        isCurrent: () => true,
        readCredentials: () async => _credentials({'chat_id': '@different'}),
        client: rejectStale,
      );
      await enqueue('current');
      final client = MockClient((request) async {
        final body = jsonObjectFromString(request.body);
        expect(body['text'], contains(RegExp(r'Date +03/12/2026')));
        expect(
          body['text'],
          contains(RegExp(r'Closed At +04/12/2026 · 00:30')),
        );
        return http.Response('{"ok":true}', 200);
      });
      addTearDown(client.close);
      await telegram.deliverNext(
        profileId: 'front',
        isCurrent: () => true,
        readCredentials: () async => _credentials(),
        readReport: (_) async => close,
        client: client,
      );
      expect(
        await register.database
            .customSelect('SELECT command_id FROM telegram_notification_outbox')
            .get(),
        isEmpty,
      );
    },
  );

  test(
    'Send test uses report sections for text and names the shift PDF',
    () async {
      final register = await _register();
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response('{"ok":true}', 200);
      });
      addTearDown(client.close);
      for (final format in TelegramReportFormat.values) {
        await register.telegramNotifications.sendTest(
          event: TelegramCloseEvent.cashier,
          currency: 'USD',
          chatId: _profileSettings['chat_id'] as String,
          readCredentials: () async =>
              _credentials({'cashier_shift_closed': true}),
          isCurrent: () => true,
          reportDelivery: TelegramReportDelivery(
            format: format,
            hidden: const {'cart_note'},
          ),
          client: client,
        );
      }
      final text = jsonObjectFromString(requests.first.body)['text'];
      expect(text, contains('Test report'));
      expect(text, contains('Payment Breakdown'));
      expect(text, isNot(contains('Sample closing note')));
      final pdf = String.fromCharCodes(requests.last.bodyBytes);
      expect(
        pdf,
        contains('filename="Cashier Shift - SAMPLE-SH-001 - 04-12-2026.pdf"'),
      );
      expect(pdf, contains('Closed By: Sample Manager'));
      expect(pdf, contains('%PDF'));
    },
  );

  test('a store close queues one report per period with independent sections and formats', () async {
    final register = await _register();
    final original = Get.locale;
    addTearDown(() => Get.locale = original);
    Get.locale = const Locale('km');
    final snapshot = register.snapshot.value!;
    final profile = snapshot['context']['profile'] as Map;
    profile['config'] = <String, dynamic>{
      ...jsonObject(profile['config']),
      'working_day_enabled': true,
      'cashier_shift_enabled': true,
      'telegram_notifications': {
        ..._profileSettings,
        'cashier_shift_closed': true,
      },
    };
    await register.database.saveSnapshot('front', snapshot);
    await register.telegramNotifications.saveSettings(
      'front',
      reports: const {
        TelegramCloseEvent.cashier: TelegramReportDelivery(
          language: TelegramReportLanguage.en,
          hidden: {
            'report_payment_breakdown',
            'report_sale_transactions',
            'report_void_bills',
            'report_revenue_group_breakdown',
          },
        ),
        TelegramCloseEvent.working: TelegramReportDelivery(
          format: TelegramReportFormat.pdf,
          language: TelegramReportLanguage.km,
        ),
      },
    );
    await register.database.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
    final authority = RegisterAuthority(
      register.database,
      now: () => DateTime.utc(2026, 12, 4, 10),
    );
    Future<Json> command(String id, RegisterAction action, Json body) =>
        authority.execute(
          commandId: id,
          operatorId: 'owner',
          action: action,
          body: body,
        );

    await command('open-day', RegisterAction.openDay, {});
    final shift = await command('open-shift', RegisterAction.openShift, {
      'day_id': 'open-day',
    });
    final closeShift = {
      'shift_id': 'open-shift',
      'activity_revision': shift['activity_revision'],
      'counts': [
        for (final count in jsonRows(shift['counts']))
          {
            'payment_type_id': count['payment_type_id'],
            'currency': count['currency'],
            'declared_minor': count['expected_minor'],
          },
      ],
    };
    await command('close-shift', RegisterAction.closeShift, closeShift);
    await command('close-shift', RegisterAction.closeShift, closeShift);
    await command('close-day', RegisterAction.closeDay, {'day_id': 'open-day'});
    final notifications = await register.database
        .customSelect(
          'SELECT event, format FROM telegram_notification_outbox '
          'JOIN telegram_receipt_jobs USING(command_id) ORDER BY telegram_notification_outbox.rowid',
        )
        .get();
    expect(notifications.map((row) => row.read<String>('event')), [
      'cashier_shift_closed',
      'working_day_closed',
    ]);
    expect(notifications.map((row) => row.read<String>('format')), [
      'text',
      'pdf',
    ]);
    final requests = <http.Request>[];
    final loaded = <Json>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{"ok":true}', 200);
    });
    addTearDown(client.close);
    for (var index = 0; index < 2; index++) {
      await register.telegramNotifications.deliverNext(
        profileId: 'front',
        isCurrent: () => true,
        manager: true,
        readCredentials: () async =>
            _credentials({'cashier_shift_closed': true}),
        readReport: (query) {
          loaded.add(query);
          return RegisterShiftReports(register.database)
              .read('front', 'owner', query);
        },
        client: client,
      );
    }
    expect(loaded.map((query) => query['kind']), ['summary', 'day']);
    expect(loaded.first.containsKey('include_bills'), isFalse);
    expect(loaded.last['include_bills'], isTrue);
    expect(requests.map((request) => request.url.pathSegments.last), [
      'sendMessage',
      'sendDocument',
    ]);
    final text = jsonObjectFromString(requests.first.body)['text'];
    expect(text, contains(RegExp(r'Closed By +Dara')));
    expect(text, contains('Sale Breakdown'));
    expect(text, isNot(contains('Payment Breakdown')));
    expect(text, isNot(contains('Void Bill')));
    final pdf = utf8.decode(requests.last.bodyBytes, allowMalformed: true);
    expect(pdf, contains('filename="ថ្ងៃធ្វើការ - OPEN-DAY - 04-12-2026.pdf"'));
    expect(pdf, contains('បិទដោយ: Dara'));
    expect(pdf, contains('%PDF'));
  });

  testWidgets(
    'settings send the selected receipt and independent report languages on test',
    (tester) async {
      final register = _TestMessageRegister(
        (await tester.runAsync(_register))!,
      );
      final config = _withCompactReceipt(register)['profile']['config'] as Map;
      config['telegram_notifications'] = {
        ..._profileSettings,
        'cashier_shift_closed': true,
      };
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(body: TelegramNotificationSetting(register: register)),
        ),
      );
      await tester.tap(find.text('Telegram notifications'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sale'), findsOneWidget);
      expect(find.text('Working Day'), findsOneWidget);
      expect(find.text('Cashier Shift'), findsOneWidget);
      final dialogCard = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.type == MaterialType.card,
        ),
      );
      expect(tester.getSize(dialogCard).width, 680);
      expect(find.byType(TextField), findsNothing);
      expect(
        find.byType(DropdownButtonFormField<TelegramReportLanguage>),
        findsNothing,
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compact').last);
      await tester.pumpAndSettle();
      final sendTest = find.text('Send test');
      await tester.ensureVisible(sendTest);
      await tester.tap(sendTest);
      await tester.pumpAndSettle();
      expect(register.sent, TelegramCloseEvent.sale);
      expect(register.sentDelivery?.format, TelegramSaleFormat.text);
      expect(register.sentDelivery?.templateKey, 'compact');
      expect(find.text('Test message sent to Telegram.'), findsOneWidget);
      final delivery = find.byType(DropdownButtonFormField<TelegramSaleFormat>);
      await tester.ensureVisible(delivery);
      await tester.tap(delivery);
      await tester.pumpAndSettle();
      await tester.tap(find.text('PDF').last);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compact').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(sendTest);
      await tester.tap(sendTest);
      await tester.pumpAndSettle();
      expect(register.sentDelivery?.format, TelegramSaleFormat.pdf);
      expect(register.sentDelivery?.templateKey, 'compact');
      await tester.ensureVisible(find.text('Working Day'));
      await tester.tap(find.text('Working Day'));
      await tester.pumpAndSettle();
      expect(tester.getSize(dialogCard).width, 680);
      expect(find.byType(TextField), findsNothing);
      expect(
        find.byType(DropdownButtonFormField<TelegramReportFormat>),
        findsOneWidget,
      );
      final language = find.byType(
        DropdownButtonFormField<TelegramReportLanguage>,
      );
      expect(find.text('Send language'), findsOneWidget);
      await tester.ensureVisible(language);
      await tester.tap(language);
      await tester.pumpAndSettle();
      expect(find.text('POS language'), findsWidgets);
      expect(find.text('English'), findsOneWidget);
      await tester.tap(find.text('Khmer').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Payment Breakdown'));
      await tester.tap(find.text('Payment Breakdown'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(sendTest);
      await tester.tap(sendTest);
      await tester.pumpAndSettle();
      expect(register.sent, TelegramCloseEvent.working);
      expect(register.sentReport?.language, TelegramReportLanguage.km);
      expect(register.sentReport?.hidden, contains('report_payment_breakdown'));

      await tester.ensureVisible(find.text('Cashier Shift'));
      await tester.tap(find.text('Cashier Shift'));
      await tester.pumpAndSettle();
      expect(find.text('POS language'), findsOneWidget);
      await tester.ensureVisible(language);
      await tester.tap(language);
      await tester.pumpAndSettle();
      await tester.tap(find.text('English').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(sendTest);
      await tester.tap(sendTest);
      await tester.pumpAndSettle();
      expect(register.sent, TelegramCloseEvent.cashier);
      expect(register.sentReport?.language, TelegramReportLanguage.en);

      await tester.ensureVisible(find.text('Working Day'));
      await tester.tap(find.text('Working Day'));
      await tester.pumpAndSettle();
      expect(find.text('Khmer'), findsOneWidget);
    },
  );

  testWidgets(
    'phone settings open a bottom sheet with actions above the keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      final register = (await tester.runAsync(_register))!;
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(body: TelegramNotificationSetting(register: register)),
        ),
      );
      await tester.tap(find.text('Telegram notifications'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      final save = find.widgetWithText(FilledButton, 'Save');
      expect(sheet, findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.getRect(sheet).bottom, 844);
      expect(save.hitTestable(), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(544));
      expect(save.hitTestable(), findsOneWidget);

      tester.view.physicalSize = const Size(844, 390);
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      await tester.pumpAndSettle();
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(100));
      expect(save.hitTestable(), findsOneWidget);
    },
  );
}
