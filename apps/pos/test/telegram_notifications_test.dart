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
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
const _fence = TelegramMessageTemplate.fence;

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

  (TelegramCloseEvent, String)? sent;
  TelegramSaleDelivery? sentDelivery;
  TelegramReportDelivery? sentReport;

  @override
  Future<void> sendTelegramTest(
    TelegramCloseEvent event,
    String template, {
    TelegramSaleDelivery saleDelivery = const TelegramSaleDelivery(),
    TelegramReportDelivery reportDelivery = const TelegramReportDelivery(),
  }) async {
    sent = (event, template);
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

  test('templates support multiple code blocks and escape inserted text', () {
    final html = TelegramMessageTemplate.render(
      TelegramCloseEvent.sale,
      'Sale <closed>\n$_fence\n{{register}}\n$_fence\n$_fence\n{{total}}\n$_fence',
      {'register': '<Cafe> & Store', 'total': 'USD 10'},
    );
    expect(
      html.single,
      'Sale &lt;closed&gt;\n<pre>&lt;Cafe&gt; &amp; Store</pre>\n<pre>USD 10</pre>',
    );
    expect(
      () => TelegramMessageTemplate.validate(
        TelegramCloseEvent.working,
        '$_fence\n{{total}}\n$_fence',
      ),
      throwsFormatException,
    );
    expect(
      () => TelegramMessageTemplate.validate(
        TelegramCloseEvent.sale,
        '$_fence\n{{total}}',
      ),
      throwsFormatException,
    );
  });

  test('long product details split into valid Telegram code blocks', () {
    final longText = 'x' * (TelegramMessageTemplate.maxLength - 1);
    final messages = TelegramMessageTemplate.render(
      TelegramCloseEvent.sale,
      '$_fence\n{{products}}\n$_fence',
      {'products': '$longText😀\nExtra & milk'},
    );
    expect(messages, [
      '<pre>$longText</pre>',
      '<pre>😀\nExtra &amp; milk</pre>',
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
      await service.saveTemplates('front', {}, saleDelivery: options);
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
      await service.saveTemplates(
        'front',
        {},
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
        template: '',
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
    expect(photo, contains('Test receipt'));
    expect(
      pdf,
      contains('name="document"; filename="SAMPLE-POS-PRINT-TEST.pdf"'),
    );
    expect(pdf, contains('%PDF'));
    expect(pdf, contains('/DCTDecode'));
  });

  test(
    'queued PDFs use the sale document number on upload and retry',
    () async {
      final register = await _register();
      final service = register.telegramNotifications;
      final context = _withCompactReceipt(register);
      await service.saveTemplates(
        'front',
        {},
        saleDelivery: const TelegramSaleDelivery(
          format: TelegramSaleFormat.pdf,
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
            ? http.Response('{"ok":false,"parameters":{"retry_after":2}}', 429)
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
        everyElement(contains('name="document"; filename="INV-0001.pdf"')),
      );
    },
  );

  test(
    'a committed checkout queues one profile-specific Telegram message',
    () async {
      final register = await _register();
      final telegram = register.telegramNotifications;
      const custom =
          'Paid\n$_fence\n{{register}} {{total}}\n'
          'Opened: {{opened_by}} · {{opened_at}}\n'
          'Table: {{table_number}} · Guests: {{guest_cover}}\n'
          'Sale type: {{sale_type}}\nExchange: {{exchange_rate}}\n'
          '{{products}}\n{{summary}}\n$_fence';
      await telegram.saveTemplates('front', {TelegramCloseEvent.sale: custom});
      expect(
        (await telegram.templates('other'))[TelegramCloseEvent.sale],
        isNot(custom),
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
      expect(message, startsWith('Paid\n<pre>Front '));
      expect(
        message,
        matches(RegExp(r'Opened: Dara · \d{2}/\d{2}/\d{4} \d{2}:\d{2}')),
      );
      for (final line in [
        'Table: A12 · Guests: 3',
        'Sale type: Dine-in',
        'Exchange: 1 USD = 4,000 KHR',
        'Coffee &lt;Special&gt;\n  Large · Milk Oat &amp; milk',
        r'Qty 3 × $3.50 | Discount $0.50 | Amount $11.01',
        'Note: 2 × Less ice\n1 × Extra ice',
        r'Qty 1 × $3.00 | Discount $0.00 | Amount $3.30',
        r'Subtotal: $16.00',
        r'Discount: -$0.50',
        r'Tax (10%): $1.56',
        r'Tip: $1.00',
        r'Total: $18.06',
        'Payments:\n  Cash USD: \$6.00\n  Card: \$13.06\nChange: \$1.00',
      ]) {
        expect(message, contains(line));
      }
      final sections = message.split('\n------------------------\n');
      expect(sections, hasLength(3));
      expect(sections[0], contains(r'Qty 3 × $3.50'));
      expect(sections[1], contains(r'Qty 1 × $2.50'));
      expect(sections[2], startsWith('Coffee &lt;Special&gt;'));
    },
  );

  test(
    'a test sends sample data directly and verifies the live chat',
    () async {
      final register = await _register();
      final telegram = register.telegramNotifications;
      const draft =
          'Draft {{reference}}\n$_fence\n'
          '{{opened_by}} / {{opened_at}}\n'
          '{{table_number}} / {{guest_cover}}\n'
          '{{sale_type}} / {{delivery_company}}\n'
          '{{exchange_rate}}\n{{summary}}\n{{payments}}\n$_fence';
      final sent = <Json>[];
      final client = MockClient((request) async {
        sent.add(jsonObjectFromString(request.body));
        return http.Response('{"ok":true}', 200);
      });
      addTearDown(client.close);
      Future<void> send(Json credentials) => telegram.sendTest(
        event: TelegramCloseEvent.sale,
        template: draft,
        currency: 'USD',
        chatId: _profileSettings['chat_id'] as String,
        readCredentials: () async => credentials,
        isCurrent: () => true,
        client: client,
      );
      await send(_credentials());
      expect(sent.single['chat_id'], _profileSettings['chat_id']);
      expect(
        sent.single['text'],
        startsWith('Test notification\nDraft SAMPLE-001'),
      );
      final message = sent.single['text'];
      for (final line in [
        'Sample Server / 03/12/2026 14:55',
        'A12 / 2',
        'Delivery · Sample Courier / Sample Courier',
        '1 USD = 4,000 KHR',
        r'VAT (10%): $0.93',
        r'Total: $11.18',
        'Payments:\n  Cash: \$6.00\n  Card: \$6.18\nChange: \$1.00',
        r'Cash (Change): -$1.00',
      ]) {
        expect(message, contains(line));
      }
      await expectLater(
        send(_credentials({'chat_id': '@another_chat'})),
        throwsFormatException,
      );
      expect(sent, hasLength(1));
      expect(
        (await telegram.templates('front'))[TelegramCloseEvent.sale],
        TelegramCloseEvent.sale.defaultTemplate,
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
        expect(body['text'], contains(RegExp(r'report_date +03/12/2026')));
        expect(
          body['text'],
          contains(RegExp(r'report_closed_at +04/12/2026 · 00:30')),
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
          template: '',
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
      expect(text, contains('report_payment_breakdown'));
      expect(text, isNot(contains('Sample closing note')));
      final pdf = String.fromCharCodes(requests.last.bodyBytes);
      expect(
        pdf,
        contains('filename="Cashier Shift - SAMPLE-SH-001 - 04-12-2026.pdf"'),
      );
      expect(pdf, contains('report_closed_by: Sample Manager'));
      expect(pdf, contains('%PDF'));
    },
  );

  test('a store close queues one report per period with independent sections and formats', () async {
    final register = await _register();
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
    await register.telegramNotifications.saveTemplates(
      'front',
      {},
      reports: const {
        TelegramCloseEvent.cashier: TelegramReportDelivery(
          hidden: {
            'report_payment_breakdown',
            'report_sale_transactions',
            'report_void_bills',
            'report_revenue_group_breakdown',
          },
        ),
        TelegramCloseEvent.working: TelegramReportDelivery(
          format: TelegramReportFormat.pdf,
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
    expect(text, contains(RegExp(r'report_closed_by +Dara')));
    expect(text, contains('report_sale_breakdown'));
    expect(text, isNot(contains('report_payment_breakdown')));
    expect(text, isNot(contains('report_void_bills')));
    final pdf = String.fromCharCodes(requests.last.bodyBytes);
    expect(pdf, contains('filename="Working Day - OPEN-DAY - 04-12-2026.pdf"'));
    expect(pdf, contains('report_closed_by: Dara'));
    expect(pdf, contains('%PDF'));
  });

  testWidgets(
    'the editor offers enabled fields and can send an unsaved draft',
    (tester) async {
      final register = _TestMessageRegister(
        (await tester.runAsync(_register))!,
      );
      _withCompactReceipt(register);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TelegramNotificationSetting(register: register)),
        ),
      );
      await tester.tap(find.text('telegram_notification_settings'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(find.text('telegram_sale'), findsOneWidget);
      expect(find.text('telegram_working'), findsOneWidget);
      final dialogCard = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.type == MaterialType.card,
        ),
      );
      expect(tester.getSize(dialogCard).width, 680);
      expect(find.text('telegram_cashier'), findsNothing);
      expect(find.textContaining('Reference: {{reference}}'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '{{products}}'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '{{summary}}'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '{{payments}}'), findsOneWidget);
      expect(
        find.widgetWithText(ActionChip, '{{exchange_rate}}'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(ActionChip, '{{delivery_company}}'),
        findsOneWidget,
      );
      const draft = 'My test\n$_fence\n{{summary}}\n$_fence';
      await tester.enterText(find.byType(TextField), draft);
      final sendTest = find.text('telegram_send_test');
      await tester.ensureVisible(sendTest);
      await tester.tap(sendTest);
      await tester.pumpAndSettle();
      expect(register.sent, (TelegramCloseEvent.sale, draft));
      expect(find.text('telegram_test_sent'), findsOneWidget);
      final delivery = find.byType(DropdownButtonFormField<TelegramSaleFormat>);
      await tester.ensureVisible(delivery);
      await tester.tap(delivery);
      await tester.pumpAndSettle();
      await tester.tap(find.text('telegram_format_pdf').last);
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
      await tester.ensureVisible(find.text('telegram_working'));
      await tester.tap(find.text('telegram_working'));
      await tester.pumpAndSettle();
      expect(tester.getSize(dialogCard).width, 680);
      expect(find.widgetWithText(ActionChip, '{{products}}'), findsNothing);
      expect(find.widgetWithText(ActionChip, '{{summary}}'), findsNothing);
      expect(find.widgetWithText(ActionChip, '{{payments}}'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(
        find.byType(DropdownButtonFormField<TelegramReportFormat>),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('report_payment_breakdown'));
      await tester.tap(find.text('report_payment_breakdown'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(sendTest);
      await tester.tap(sendTest);
      await tester.pumpAndSettle();
      expect(register.sent, (TelegramCloseEvent.working, ''));
      expect(register.sentReport?.hidden, contains('report_payment_breakdown'));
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
        MaterialApp(
          home: Scaffold(body: TelegramNotificationSetting(register: register)),
        ),
      );
      await tester.tap(find.text('telegram_notification_settings'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      final save = find.widgetWithText(FilledButton, 'save');
      expect(sheet, findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.getRect(sheet).bottom, 844);
      expect(save.hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.byType(TextField));
      await tester.tap(find.byType(TextField));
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
