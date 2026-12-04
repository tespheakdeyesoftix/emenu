import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

import '../features/printing/receipt_assets.dart' show receiptLogoUrl;
import '../features/printing/receipt_data.dart';
import '../features/printing/receipt_template.dart';
import '../features/printing/templates/pos_receipt.dart';
import '../features/shifts/summary_report_settings.dart';
import 'bill_information.dart' show billPersonName;
import 'currency_format.dart';
import 'pos_api.dart';
import 'pricing.dart' show lineTotals, saleTaxLines;
import 'register_database.dart';
import 'register_operating.dart';
import 'sale_item_grouping.dart' show groupSaleItems, ticketModifierText;
import 'sale_reference.dart' show saleHistoryReference;
import 'sale_types.dart' show ProfileSaleTypes;
import 'telegram_receipts.dart';
import 'telegram_shift_reports.dart';

enum TelegramCloseEvent {
  sale('sale_closed', 'telegram_sale'),
  cashier('cashier_shift_closed', 'telegram_cashier'),
  working('working_day_closed', 'telegram_working');

  const TelegramCloseEvent(this.key, this.label);

  final String key;
  final String label;

  static TelegramCloseEvent? forAction(RegisterAction action) =>
      switch (action) {
        RegisterAction.checkout => sale,
        RegisterAction.closeShift => cashier,
        RegisterAction.closeDay => working,
        _ => null,
      };

  List<String> get fields => [
    'reference',
    'business',
    'branch',
    'register',
    'closed_by',
    'business_date',
    'closed_at',
    if (this == sale) ...[
      'opened_by',
      'opened_at',
      'table_number',
      'guest_cover',
      'sale_type',
      'delivery_company',
      'exchange_rate',
      'total',
      'products',
      'summary',
      'payments',
    ],
    if (this == cashier) 'closing_counts',
  ];

  String get defaultTemplate {
    final title = switch (this) {
      sale => 'Sale closed',
      cashier => 'Cashier shift closed',
      working => 'Working day closed',
    };
    return [
      title,
      '```',
      'Reference: {{reference}}',
      'Branch: {{branch}}',
      'Register: {{register}}',
      'Business date: {{business_date}}',
      if (this == sale) ...[
        'Opened at: {{opened_at}}',
        'Opened by: {{opened_by}}',
        'Table: {{table_number}}',
        'Guests: {{guest_cover}}',
        'Sale type: {{sale_type}}',
      ],
      'Closed at: {{closed_at}}',
      'Closed by: {{closed_by}}',
      '```',
      if (this == sale) ...[
        'Products',
        '```',
        '{{products}}',
        '```',
        'Summary',
        '```',
        '{{summary}}',
        'Exchange rate: {{exchange_rate}}',
        '```',
      ],
    ].join('\n');
  }
}

class PosTelegramSettings {
  const PosTelegramSettings._(this.chatId, this.events);

  factory PosTelegramSettings(Object? value) {
    final settings = _map(value);
    final chatId = _string(settings['chat_id']);
    return PosTelegramSettings._(chatId, [
      if (settings['has_bot_token'] == true && _chatIdPattern.hasMatch(chatId))
        for (final event in TelegramCloseEvent.values)
          if (settings[event.key] == true) event,
    ]);
  }

  factory PosTelegramSettings.fromContext(Json? context) => PosTelegramSettings(
    _map(_map(context?['profile'])['config'])['telegram_notifications'],
  );

  final String chatId;
  final List<TelegramCloseEvent> events;

  static final _chatIdPattern = RegExp(
    r'^(?:-?[1-9]\d{0,15}|@[A-Za-z0-9_]{5,32})$',
  );
}

/// The editor uses standalone triple-backtick fences. Both the template and
/// substituted values are encoded as text for Telegram's HTML parse mode.
class TelegramMessageTemplate {
  static const fence = '```';
  static const maxLength = 4096;
  static final _placeholder = RegExp(r'\{\{([^{}\r\n]+)\}\}');
  static const _escape = HtmlEscape(HtmlEscapeMode.element);

  static void validate(TelegramCloseEvent event, String template) {
    render(event, template, const {});
  }

  static List<String> report(String text) => [
    for (final part in _splitText(text, maxLength))
      '<pre>${_escape.convert(part)}</pre>',
  ];

  static List<String> render(
    TelegramCloseEvent event,
    String template,
    Map<String, String> values, {
    bool test = false,
  }) {
    if (template.length > maxLength) {
      throw const FormatException('telegram_template_length');
    }
    final messages = <String>[];
    final message = StringBuffer();
    final lines = <String>[];
    var insideCode = false;
    var foundCode = false;
    var textLength = 0;
    final fields = event.fields;
    const testHeader = 'Test notification\n';
    final prefix = test ? testHeader : '';
    final bodyLimit = maxLength - prefix.length;

    void addSection() {
      final text = lines.join('\n');
      lines.clear();
      if (text.trim().isEmpty) return;
      final rendered = text.replaceAllMapped(_placeholder, (match) {
        final name = match[1]!.trim();
        if (!fields.contains(name)) {
          throw const FormatException('telegram_template_field');
        }
        return values[name] ?? match[0]!;
      });
      if (insideCode) foundCode = true;
      for (final part in _splitText(rendered, bodyLimit)) {
        if (textLength + 1 + part.length > bodyLimit && message.isNotEmpty) {
          messages.add('$prefix$message');
          message.clear();
          textLength = 0;
        }
        if (message.isNotEmpty) {
          message.write('\n');
          textLength++;
        }
        final escaped = _escape.convert(part);
        message.write(insideCode ? '<pre>$escaped</pre>' : escaped);
        textLength += part.length;
      }
    }

    for (final line in const LineSplitter().convert(template)) {
      if (line.trim() == fence) {
        addSection();
        insideCode = !insideCode;
      } else {
        lines.add(line);
      }
    }
    if (insideCode) throw const FormatException('telegram_template_code');
    addSection();
    if (!foundCode) throw const FormatException('telegram_template_code');
    if (message.isNotEmpty) messages.add('$prefix$message');
    return messages;
  }

  static Iterable<String> _splitText(String text, int limit) sync* {
    var start = 0;
    while (text.length - start > limit) {
      var end = start + limit;
      final lineBreak = text.lastIndexOf('\n', end);
      if (lineBreak > start) {
        end = lineBreak;
      } else {
        final next = text.codeUnitAt(end);
        if (next >= 0xdc00 && next <= 0xdfff) end--;
      }
      final part = text.substring(start, end);
      if (part.trim().isNotEmpty) yield part;
      start = lineBreak > start ? end + 1 : end;
    }
    final remaining = text.substring(start);
    if (remaining.trim().isNotEmpty) yield remaining;
  }
}

/// Stores templates and committed close messages in the register's local database.
class TelegramNotifications {
  const TelegramNotifications(
    this.database, {
    this.receiptExporter = const TelegramReceiptExporter(),
  });

  final RegisterDatabase database;
  final TelegramReceiptExporter receiptExporter;

  Future<Json> _savedTemplates(String profileId) async {
    final row = await database
        .customSelect(
          'SELECT templates FROM telegram_message_templates WHERE profile_id = ?',
          variables: [Variable.withString(profileId)],
        )
        .getSingleOrNull();
    return row == null
        ? const <String, dynamic>{}
        : jsonObjectFromString(row.read<String>('templates'));
  }

  static Map<TelegramCloseEvent, String> _textTemplates(Json saved) => {
    for (final event in TelegramCloseEvent.values)
      event: saved[event.key] as String? ?? event.defaultTemplate,
  };

  Future<Map<TelegramCloseEvent, String>> templates(String profileId) async =>
      _textTemplates(await _savedTemplates(profileId));

  Future<
    ({
      Map<TelegramCloseEvent, String> templates,
      TelegramSaleDelivery saleDelivery,
      Map<TelegramCloseEvent, TelegramReportDelivery> reports,
    })
  >
  editorSettings(String profileId) async {
    final saved = await _savedTemplates(profileId);
    final printSettings = await database.reportSettings(profileId);
    return (
      templates: _textTemplates(saved),
      saleDelivery: TelegramSaleDelivery.fromJson(saved['sale_delivery']),
      reports: {
        TelegramCloseEvent.cashier: _reportDelivery(
          saved,
          TelegramCloseEvent.cashier,
          printSettings.shift,
        ),
        TelegramCloseEvent.working: _reportDelivery(
          saved,
          TelegramCloseEvent.working,
          printSettings.day,
        ),
      },
    );
  }

  static TelegramReportDelivery _reportDelivery(
    Json saved,
    TelegramCloseEvent event,
    SummaryReportSettings printSettings,
  ) {
    final value = saved['${event.name}_report'];
    return value is Map
        ? TelegramReportDelivery.fromJson(jsonObject(value))
        : TelegramReportDelivery(hidden: printSettings.hidden);
  }

  Future<void> saveTemplates(
    String profileId,
    Map<TelegramCloseEvent, String> edited, {
    TelegramSaleDelivery? saleDelivery,
    Map<TelegramCloseEvent, TelegramReportDelivery> reports = const {},
  }) => database.transaction(() async {
    final preferences = await _savedTemplates(profileId);
    final saved = _textTemplates(preferences);
    for (final entry in edited.entries) {
      TelegramMessageTemplate.validate(entry.key, entry.value);
      saved[entry.key] = entry.value;
    }
    await database.customStatement(
      'INSERT INTO telegram_message_templates(profile_id, templates) VALUES(?, ?) '
      'ON CONFLICT(profile_id) DO UPDATE SET templates = excluded.templates',
      [
        profileId,
        jsonEncode({
          ...preferences,
          for (final entry in saved.entries) entry.key.key: entry.value,
          if (saleDelivery != null) 'sale_delivery': saleDelivery.toJson(),
          for (final entry in reports.entries)
            '${entry.key.name}_report': entry.value.toJson(),
        }),
      ],
    );
  });

  /// Called inside the same local transaction that records completion.
  Future<void> enqueue({
    required String profileId,
    required String commandId,
    required TelegramCloseEvent event,
    required Json context,
    required Json result,
  }) async {
    final settings = PosTelegramSettings.fromContext(context);
    if (!settings.events.contains(event)) return;
    final saved = await _savedTemplates(profileId);
    if (event != TelegramCloseEvent.sale) {
      if (result['id'] is! String || result['closed_at'] == null) return;
      final printSettings = await database.reportSettings(profileId);
      final delivery = _reportDelivery(
        saved,
        event,
        event == TelegramCloseEvent.working
            ? printSettings.day
            : printSettings.shift,
      );
      final business = _map(context['business']);
      final profile = _map(context['profile']);
      await _enqueueJob(
        commandId: commandId,
        profileId: profileId,
        event: event,
        chatId: settings.chatId,
        format: delivery.format.name,
        snapshot: {
          'closing': {
            ...result,
            'business_date':
                result['business_date'] ??
                _map(context['working_day'])['business_date'],
            'timezone': result['timezone'] ?? business['timezone'],
            'branch_name': result['branch_name'] ?? profile['branch_name'],
            'profile_name': result['profile_name'] ?? profile['name'],
            'closed_by_name':
                result['closed_by_name'] ?? _map(context['operator'])['name'],
          },
          'business': business,
          'delivery': delivery.toJson(),
        },
      );
      return;
    }
    final delivery = TelegramSaleDelivery.fromJson(saved['sale_delivery']);
    if (event == TelegramCloseEvent.sale &&
        delivery.format != TelegramSaleFormat.text) {
      if (result['sale'] is Map) {
        final setup = await database.installation();
        await _enqueueReceipt(
          commandId: commandId,
          profileId: profileId,
          chatId: settings.chatId,
          delivery: delivery,
          context: context,
          sale: jsonObject(result['sale']),
          apiOrigin: setup?.apiOrigin,
        );
      }
      return;
    }
    final values = _closedValues(event, context, result);
    if (values == null) return;
    final template = saved[event.key] as String? ?? event.defaultTemplate;
    List<String> messages;
    try {
      messages = TelegramMessageTemplate.render(event, template, values);
    } on FormatException {
      messages = TelegramMessageTemplate.render(
        event,
        event.defaultTemplate,
        values,
      );
    }
    await database.batch((batch) {
      for (final (index, message) in messages.indexed) {
        batch.customStatement(
          'INSERT OR IGNORE INTO telegram_notification_outbox'
          '(command_id, profile_id, event, chat_id, message) VALUES(?, ?, ?, ?, ?)',
          [
            index == 0 ? commandId : '$commandId:$index',
            profileId,
            event.key,
            settings.chatId,
            message,
          ],
        );
      }
    });
  }

  Future<void> _enqueueReceipt({
    required String commandId,
    required String profileId,
    required String chatId,
    required TelegramSaleDelivery delivery,
    required Json context,
    required Json sale,
    required String? apiOrigin,
  }) async {
    final profile = _map(context['profile']);
    final config = _map(profile['config']);
    await _enqueueJob(
      commandId: commandId,
      profileId: profileId,
      event: TelegramCloseEvent.sale,
      chatId: chatId,
      format: delivery.format.name,
      snapshot: {
        'sale': sale,
        'business': context['business'],
        'receipt_settings': delivery.templateSettings(config),
        'assets': _receiptAssetScope(context, apiOrigin),
      },
    );
  }

  Future<void> _enqueueJob({
    required String commandId,
    required String profileId,
    required TelegramCloseEvent event,
    required String chatId,
    required String format,
    required Json snapshot,
  }) async {
    await database.batch((batch) {
      batch.customStatement(
        'INSERT OR IGNORE INTO telegram_notification_outbox'
        '(command_id, profile_id, event, chat_id, message) VALUES(?, ?, ?, ?, ?)',
        [commandId, profileId, event.key, chatId, ''],
      );
      batch.customStatement(
        'INSERT OR IGNORE INTO telegram_receipt_jobs(command_id, format, snapshot) VALUES(?, ?, ?)',
        [commandId, format, jsonEncode(snapshot)],
      );
    });
  }

  /// Sends the oldest queued close for this profile. Recheck live settings so
  /// an old message is discarded if its event or destination was changed.
  Future<Duration?> deliverNext({
    required String profileId,
    required Future<Json> Function() readCredentials,
    required bool Function() isCurrent,
    bool Function()? canRenderReceipt,
    Future<Json> Function(Json)? readReport,
    bool manager = false,
    http.Client? client,
  }) async {
    final row = await database
        .customSelect(
          'SELECT command_id, chat_id, event, message FROM telegram_notification_outbox '
          'WHERE profile_id = ? ORDER BY rowid LIMIT 1',
          variables: [Variable.withString(profileId)],
        )
        .getSingleOrNull();
    if (row == null || !isCurrent()) return null;

    final credentials = _map(
      (await readCredentials())['telegram_notifications'],
    );
    if (!isCurrent()) return null;
    final settings = PosTelegramSettings(credentials);
    final chatId = row.read<String>('chat_id');
    final command = row.read<String>('command_id');
    final event = settings.events
        .where((event) => event.key == row.read<String>('event'))
        .firstOrNull;
    if (settings.chatId == chatId && event != null) {
      final job = await database
          .customSelect(
            'SELECT format FROM telegram_receipt_jobs WHERE command_id = ?',
            variables: [Variable.withString(command)],
          )
          .getSingleOrNull();
      if (!isCurrent()) return null;
      final botToken = _string(credentials['bot_token']);
      if (job != null) {
        return _deliverJob(
          command: command,
          event: event,
          format: TelegramSaleFormat.values.byName(job.read<String>('format')),
          botToken: botToken,
          chatId: chatId,
          isCurrent: isCurrent,
          canRender: () => isCurrent() && (canRenderReceipt?.call() ?? true),
          readReport: readReport,
          manager: manager,
          client: client,
        );
      }
      final retry = await _send(
        botToken: botToken,
        chatId: chatId,
        message: row.read<String>('message'),
        client: client,
      );
      if (retry != null) return retry;
    }
    await _removeDelivery(command);
    return null;
  }

  Future<void> _removeDelivery(String command) => database.customStatement(
    'DELETE FROM telegram_notification_outbox WHERE command_id = ?',
    [command],
  );

  Future<Duration?> _deliverJob({
    required String command,
    required TelegramCloseEvent event,
    required TelegramSaleFormat format,
    required String botToken,
    required String chatId,
    required bool Function() isCurrent,
    required bool Function() canRender,
    required Future<Json> Function(Json)? readReport,
    required bool manager,
    http.Client? client,
  }) async {
    Future<QueryRow?> nextPart() => database
        .customSelect(
          'SELECT part, extension, bytes FROM telegram_receipt_parts '
          'WHERE command_id = ? ORDER BY part LIMIT 1',
          variables: [Variable.withString(command)],
        )
        .getSingleOrNull();

    var part = await nextPart();
    if (part == null && !canRender()) return null;
    String? filename;
    var caption = '';
    if (part == null || format == TelegramSaleFormat.pdf) {
      final job = await database
          .customSelect(
            'SELECT snapshot FROM telegram_receipt_jobs WHERE command_id = ?',
            variables: [Variable.withString(command)],
          )
          .getSingleOrNull();
      if (job == null || !isCurrent()) return null;
      final snapshot = jsonObjectFromString(job.read<String>('snapshot'));
      final closing = event == TelegramCloseEvent.sale
          ? null
          : _map(snapshot['closing']);
      final day = event == TelegramCloseEvent.working;
      if (format == TelegramSaleFormat.pdf) {
        if (closing == null) {
          filename = _salePdfFilename(
            LocalSale.fromJson(_map(snapshot['sale'])),
          );
        } else {
          filename = _pdfFilename(telegramReportFilename(closing, day: day));
          caption = telegramReportCaption(closing);
        }
      }
      if (part == null) {
        if (!canRender()) return null;
        final business = _map(snapshot['business']);
        final List<TelegramReceiptPart>? rendered;
        if (closing == null) {
          rendered = await receiptExporter.export(
            format: format,
            receiptSettings: _map(snapshot['receipt_settings']),
            assets: _map(snapshot['assets']),
            receipt: () => ReceiptData.completed(
              LocalSale.fromJson(_map(snapshot['sale'])),
              {'business': business},
            ),
            canRender: canRender,
          );
        } else {
          if (readReport == null) return null;
          final delivery = TelegramReportDelivery.fromJson(
            _map(snapshot['delivery']),
          );
          final report = await readReport({
            'kind': day ? 'day' : 'summary',
            'id': closing['id'],
            'historical': true,
            if (delivery.includeBills) 'include_bills': true,
          });
          if (!isCurrent()) return null;
          if (report['id'] != closing['id']) {
            throw const FormatException('SHIFT_DETAILS_UNAVAILABLE');
          }
          final expectedClose = DateTime.tryParse(
            _string(closing['closed_at']),
          );
          final reportedClose = DateTime.tryParse(_string(report['closed_at']));
          if (reportedClose == null ||
              expectedClose == null ||
              !reportedClose.isAtSameMomentAs(expectedClose)) {
            // A reopened shift can have new sales for the same ID.
            await _removeDelivery(command);
            return null;
          }
          rendered = await _reportParts(
            {
              ...report,
              for (final key in [
                'closed_by_name',
                'business_date',
                'timezone',
                'branch_name',
                'profile_name',
              ])
                if (report[key] == null) key: closing[key],
            },
            business,
            delivery,
            day: day,
            manager: manager,
            canRender: canRender,
          );
        }
        final parts = rendered;
        if (parts == null || !isCurrent()) return null;
        await database.batch((batch) {
          for (final (index, part) in parts.indexed) {
            batch.customStatement(
              'INSERT OR IGNORE INTO telegram_receipt_parts(command_id, part, extension, bytes) '
              'SELECT ?, ?, ?, ? WHERE EXISTS (SELECT 1 FROM telegram_receipt_jobs WHERE command_id = ?)',
              [command, index + 1, part.extension, part.bytes, command],
            );
          }
        });
        part = await nextPart();
      }
    }
    if (part == null || !isCurrent()) return null;
    final number = part.read<int>('part');
    final retry = await _sendPart(
      botToken: botToken,
      chatId: chatId,
      part: number,
      filename: filename,
      caption: caption,
      attachment: (
        extension: part.read<String>('extension'),
        bytes: part.read<Uint8List>('bytes'),
      ),
      client: client,
    );
    if (retry != null) return retry;
    await database.transaction(() async {
      await database.customStatement(
        'DELETE FROM telegram_receipt_parts WHERE command_id = ? AND part = ?',
        [command, number],
      );
      final remaining = await database
          .customSelect(
            'SELECT 1 FROM telegram_receipt_parts WHERE command_id = ? LIMIT 1',
            variables: [Variable.withString(command)],
          )
          .getSingleOrNull();
      if (remaining == null) await _removeDelivery(command);
    });
    return null;
  }

  Future<List<TelegramReceiptPart>?> _reportParts(
    Json report,
    Json business,
    TelegramReportDelivery delivery, {
    required bool day,
    required bool manager,
    required bool Function() canRender,
    bool test = false,
  }) async {
    final lines = await renderTelegramWhenIdle(
      canRender,
      () => telegramReportLines(
        report,
        business,
        delivery,
        day: day,
        manager: manager,
        test: test,
      ),
    );
    if (lines == null) return null;
    if (delivery.format == TelegramReportFormat.text) {
      return [
        for (final message in TelegramMessageTemplate.report(
          telegramReportText(lines),
        ))
          (extension: 'txt', bytes: utf8.encode(message)),
      ];
    }
    final pdf = await receiptExporter.exportReportPdf(
      lines: lines,
      canRender: canRender,
    );
    return pdf == null ? null : [(extension: 'pdf', bytes: pdf)];
  }

  Future<void> sendTest({
    required TelegramCloseEvent event,
    required String template,
    required String currency,
    required String chatId,
    required Future<Json> Function() readCredentials,
    required bool Function() isCurrent,
    TelegramSaleDelivery saleDelivery = const TelegramSaleDelivery(),
    TelegramReportDelivery reportDelivery = const TelegramReportDelivery(),
    Json context = const {},
    String? apiOrigin,
    http.Client? client,
  }) async {
    final sendReceipt =
        event == TelegramCloseEvent.sale &&
        saleDelivery.format != TelegramSaleFormat.text;
    final sendReport = event != TelegramCloseEvent.sale;
    final messages = sendReceipt || sendReport
        ? const <String>[]
        : TelegramMessageTemplate.render(
            event,
            template,
            _sampleValues(event, currency),
            test: true,
          );
    const unavailable = FormatException('telegram_template_unavailable');
    if (!isCurrent()) throw unavailable;
    final credentials = _map(
      (await readCredentials())['telegram_notifications'],
    );
    final settings = PosTelegramSettings(credentials);
    if (settings.chatId != chatId || !settings.events.contains(event)) {
      throw unavailable;
    }
    const failed = FormatException('telegram_test_failed');
    final botToken = _string(credentials['bot_token']);
    if (sendReport) {
      final day = event == TelegramCloseEvent.working;
      final report = sampleTelegramReport(day: day, currency: currency);
      final parts = await _reportParts(
        report,
        {..._map(context['business']), 'currency': currency},
        reportDelivery,
        day: day,
        manager: true,
        canRender: isCurrent,
        test: true,
      );
      if (parts == null) throw failed;
      final filename = _pdfFilename(telegramReportFilename(report, day: day));
      for (final (index, part) in parts.indexed) {
        if (!isCurrent()) throw unavailable;
        final retry = await _sendPart(
          botToken: botToken,
          chatId: chatId,
          part: index + 1,
          attachment: part,
          filename: filename,
          caption: 'Test report\n${telegramReportCaption(report)}',
          client: client,
        );
        if (retry != null) throw failed;
      }
      return;
    }
    if (sendReceipt) {
      final config = _map(_map(context['profile'])['config']);
      late final sample = PosReceiptSettings.sample({
        ...context,
        'business': {..._map(context['business']), 'currency': currency},
      }, ReceiptPrintEvent.closeSale);
      final parts = await receiptExporter.export(
        format: saleDelivery.format,
        receiptSettings: saleDelivery.templateSettings(config),
        assets: _receiptAssetScope(context, apiOrigin),
        receipt: () => sample,
        canRender: isCurrent,
      );
      if (parts == null) throw failed;
      final filename = saleDelivery.format == TelegramSaleFormat.pdf
          ? _pdfFilename(_string(_map(sample.value['bill'])['number']))
          : null;
      for (final (index, attachment) in parts.indexed) {
        if (!isCurrent()) throw unavailable;
        final retry = await _sendPart(
          botToken: botToken,
          chatId: chatId,
          part: index + 1,
          attachment: attachment,
          filename: filename,
          caption: 'Test receipt',
          client: client,
        );
        if (retry != null) throw failed;
      }
      return;
    }
    for (final message in messages) {
      if (!isCurrent()) throw unavailable;
      final retry = await _send(
        botToken: botToken,
        chatId: chatId,
        message: message,
        client: client,
      );
      if (retry != null) {
        throw failed;
      }
    }
  }

  static final _botTokenPattern = RegExp(r'^\d{1,20}:[A-Za-z0-9_-]{20,100}$');

  static Future<Duration?> _send({
    required String botToken,
    required String chatId,
    required String message,
    TelegramReceiptPart? attachment,
    int part = 1,
    String? filename,
    http.Client? client,
  }) async {
    const retry = Duration(minutes: 1);
    if (!_botTokenPattern.hasMatch(botToken)) return retry;
    final transport = client ?? http.Client();
    try {
      final uri = Uri.https(
        'api.telegram.org',
        '/bot$botToken/${attachment == null
            ? 'sendMessage'
            : attachment.extension == 'pdf'
            ? 'sendDocument'
            : 'sendPhoto'}',
      );
      final http.BaseRequest request;
      if (attachment == null) {
        request = http.Request('POST', uri)
          ..headers['Content-Type'] = 'application/json; charset=utf-8'
          ..body = jsonEncode({
            'chat_id': chatId,
            'text': message,
            'parse_mode': 'HTML',
            'link_preview_options': {'is_disabled': true},
          });
      } else {
        final field = attachment.extension == 'pdf' ? 'document' : 'photo';
        final uploadName = field == 'document'
            ? filename ?? 'receipt.pdf'
            : 'receipt-$part.${attachment.extension}';
        request = http.MultipartRequest('POST', uri)
          ..fields['chat_id'] = chatId
          ..fields.addAll({if (message.isNotEmpty) 'caption': message})
          ..files.add(
            http.MultipartFile.fromBytes(
              field,
              attachment.bytes,
              filename: uploadName,
            ),
          );
      }
      request.followRedirects = false;
      final response = await transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(Duration(seconds: attachment == null ? 12 : 30));
      final body = _map(jsonDecode(response.body));
      if (response.statusCode == 200 && body['ok'] == true) return null;
      final retryAfter = _map(body['parameters'])['retry_after'];
      return response.statusCode == 429 && retryAfter is int
          ? Duration(seconds: retryAfter.clamp(1, 3600))
          : retry;
    } on Exception {
      // Transport errors may contain the request URI, which includes the token.
      return retry;
    } finally {
      if (client == null) transport.close();
    }
  }
}

Json _receiptAssetScope(Json context, String? origin) => {
  '_api_origin': origin,
  '_business_id': _map(context['business'])['id'],
  'receipt_logo_url': receiptLogoUrl(_map(_map(context['profile'])['config'])),
};

String _salePdfFilename(LocalSale sale) {
  final request = jsonObjectFromString(sale.request);
  final settlement = sale.settlement;
  final number =
      (settlement == null
          ? null
          : jsonObjectFromString(settlement)['document_number']) ??
      request['document_number'] ??
      _map(request['draft'])['document_number'] ??
      _map(request['receipt'])['document_number'];
  return _pdfFilename(saleHistoryReference(sale.id, number));
}

String _pdfFilename(String reference) {
  final stem = reference
      .trim()
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f\x7f]'), '-')
      .replaceAll(RegExp(r'^\.+|\.+$'), '');
  return '${stem.isEmpty ? 'receipt' : stem}.pdf';
}

Future<Duration?> _sendPart({
  required String botToken,
  required String chatId,
  required int part,
  required TelegramReceiptPart attachment,
  String? filename,
  String caption = '',
  http.Client? client,
}) => attachment.extension == 'txt'
    ? TelegramNotifications._send(
        botToken: botToken,
        chatId: chatId,
        message: utf8.decode(attachment.bytes),
        client: client,
      )
    : client == null
    ? _uploadReceiptInWorker(
        botToken,
        chatId,
        part,
        attachment,
        caption,
        filename,
      )
    : TelegramNotifications._send(
        botToken: botToken,
        chatId: chatId,
        message: caption,
        attachment: attachment,
        part: part,
        filename: filename,
        client: client,
      );

Future<Duration?> _uploadReceiptInWorker(
  String botToken,
  String chatId,
  int part,
  TelegramReceiptPart attachment,
  String caption,
  String? filename,
) => Isolate.run(
  () => TelegramNotifications._send(
    botToken: botToken,
    chatId: chatId,
    message: caption,
    attachment: attachment,
    part: part,
    filename: filename,
  ),
);

Map<String, String>? _closedValues(
  TelegramCloseEvent event,
  Json context,
  Json result,
) {
  final profile = _map(context['profile']);
  final business = _map(context['business']);
  final operator = _map(context['operator']);
  final day = _map(context['working_day']);
  var close = result;
  var receipt = const <String, dynamic>{};
  var saleFields = const <String, String>{};
  if (event == TelegramCloseEvent.sale) {
    if (result['sale'] is! Map) return null;
    final sale = LocalSale.fromJson(_map(result['sale']));
    final request = jsonObjectFromString(sale.request);
    receipt = _map(request['receipt']);
    close = {
      ...request,
      'id': sale.id,
      'closed_at':
          request['settled_at'] ?? sale.createdAt.toUtc().toIso8601String(),
    };
    saleFields = _saleValues(
      request,
      receipt,
      sale.total,
      sale.currency,
      context,
    );
  }
  if (close['id'] == null) return null;
  final closedAt = _timestamp(
    close['closed_at'],
    close['timezone'] ?? business['timezone'],
  );
  if (closedAt == null) return null;
  final businessDate =
      receipt['business_date'] ??
      close['business_date'] ??
      day['business_date'] ??
      context['local_date'];
  return {
    'reference': _value(
      close['document_number'] ?? receipt['document_number'] ?? close['id'],
    ),
    'business': _value(receipt['business_name'] ?? business['name']),
    'branch': _value(receipt['branch_name'] ?? profile['branch_name']),
    'register': _value(receipt['profile_name'] ?? profile['name']),
    'closed_by': _value(close['closed_by_name'] ?? operator['name']),
    'business_date': _date(
      DateTime.tryParse(_string(businessDate)) ?? closedAt,
    ),
    'closed_at': _dateTime(closedAt),
    ...saleFields,
    if (event == TelegramCloseEvent.cashier)
      'closing_counts': _closingCounts(close['closing_counts']),
  };
}

Map<String, String> _saleValues(
  Json request,
  Json receipt,
  int total,
  String currency,
  Json context,
) {
  final payments = _salePayments(request, receipt);
  return {
    ..._saleDetails(request, receipt, currency, context),
    'total': total.toMinorCurrency(currency),
    'products': _saleProducts(request, currency),
    'summary': _saleSummary(request, receipt, total, currency, payments),
    'payments': payments.isEmpty ? '—' : payments.map(_paymentLine).join('\n'),
  };
}

Map<String, String> _saleDetails(
  Json request,
  Json receipt,
  String currency,
  Json context,
) {
  final draft = _map(request['draft']);
  final openedAt = _timestamp(
    request['created_at'] ?? draft['created_at'] ?? request['opened_at'],
    request['timezone'] ?? _map(context['business'])['timezone'],
  );
  final type = request['sale_type'] ?? draft['sale_type'];
  final types = ProfileSaleTypes(context);
  final typeName = billPersonName([
    receipt['sale_type_name'],
    request['sale_type_name'],
    if (type is String) types.typeName(type),
  ]);
  final companyId = request['delivery_company'] ?? draft['delivery_company'];
  final company = type == 'delivery'
      ? billPersonName([
          receipt['delivery_company_name'],
          request['delivery_company_name'],
          if (companyId is String) types.companyName(companyId),
        ])
      : null;
  final tableNumber = billPersonName([
    receipt['table_code']?.toString(),
    request['table_code']?.toString(),
    receipt['table_label'],
    request['table_label'],
  ]);
  final guestCover =
      receipt['guest_cover'] ?? request['guest_cover'] ?? draft['guest_cover'];
  final rate = request['exchange_rate'] ?? draft['exchange_rate'];
  return {
    'opened_by': _value(
      billPersonName([
        request['created_by_name'],
        receipt['created_by_name'],
        draft['created_by_name'],
      ]),
    ),
    'opened_at': openedAt == null ? '—' : _dateTime(openedAt),
    'table_number': _value(tableNumber),
    'guest_cover': guestCover?.toString() ?? '—',
    'sale_type': typeName == null
        ? _value(company)
        : [typeName, ?company].join(' · '),
    'delivery_company': _value(company),
    'exchange_rate': rate == null
        ? '—'
        : exchangeRateLabel(rate.toString(), currency) ?? '—',
  };
}

String _saleSummary(
  Json request,
  Json receipt,
  int total,
  String currency,
  List<_SalePayment> payments,
) {
  final snapshot = {...receipt, ...request, ..._map(request['bill_totals'])};
  final items = jsonRows(request['quote']);
  int sum(String field) =>
      items.fold(0, (amount, row) => amount + (row[field] as int? ?? 0));
  final subtotal = snapshot['subtotal_minor'] as int? ?? sum('subtotal_minor');
  final discount =
      snapshot['discount_minor'] as int? ??
      sum('discount_minor') +
          (request['bill_discount_amount_minor'] as int? ?? 0);
  final taxes = saleTaxLines(
    {...snapshot, 'tax_minor': snapshot['tax_minor'] ?? sum('tax_minor')},
    taxLabel: 'Tax',
    unitemizedLabel: 'Tax',
    labelWithRate: (name, percent) => '$name ($percent%)',
  );
  final splitRounding = snapshot['split_rounding_minor'] as int? ?? 0;
  final tip = snapshot['tip_minor'] as int? ?? 0;
  final currencyRounding = snapshot['currency_rounding_minor'] as int? ?? 0;
  final change = <String, int>{};
  final tenders = <String>[];
  for (final payment in payments) {
    if (payment.isChange) {
      change.update(
        payment.currency,
        (amount) => amount + payment.amount,
        ifAbsent: () => payment.amount,
      );
    } else {
      tenders.add(_paymentLine(payment));
    }
  }
  return [
    'Subtotal: ${subtotal.toMinorCurrency(currency)}',
    if (discount != 0) 'Discount: ${(-discount).toMinorCurrency(currency)}',
    for (final tax in taxes)
      if (tax['amount_minor'] != 0)
        '${tax['label']}: ${_amount(tax['amount_minor'], currency)}',
    if (splitRounding != 0)
      'Bill rounding: ${splitRounding.toMinorCurrency(currency)}',
    if (tip != 0) 'Tip: ${tip.toMinorCurrency(currency)}',
    if (currencyRounding != 0)
      'Currency rounding: ${currencyRounding.toMinorCurrency(currency)}',
    'Total: ${(total + tip + currencyRounding).toMinorCurrency(currency)}',
    'Payments:',
    if (tenders.isEmpty) '  —',
    for (final tender in tenders) '  $tender',
    if (change.isEmpty) 'Change: ${0.toMinorCurrency(currency)}',
    for (final entry in change.entries)
      'Change: ${entry.value.toMinorCurrency(entry.key)}',
  ].join('\n');
}

Map<String, String> _sampleValues(TelegramCloseEvent event, String currency) {
  final scale = currency == 'KHR' ? 40 : 1;
  return {
    'reference': 'SAMPLE-001',
    'business': 'Sample Business',
    'branch': 'Main Branch',
    'register': 'Front Register',
    'closed_by': 'Sample Cashier',
    'business_date': '03/12/2026',
    'closed_at': '03/12/2026 15:30',
    if (event == TelegramCloseEvent.sale) ..._sampleSale(currency, scale),
    if (event == TelegramCloseEvent.cashier)
      'closing_counts': 'Cash: ${(12500 * scale).toMinorCurrency(currency)}',
  };
}

Map<String, String> _sampleSale(String currency, int scale) {
  final coffee = lineTotals(
    unitPrice: 350 * scale,
    quantity: 2,
    discount: 25 * scale,
    taxMode: 'exclusive',
    taxRateBps: 1000,
  );
  final pastry = lineTotals(
    unitPrice: 250 * scale,
    quantity: 1,
    taxMode: 'exclusive',
    taxRateBps: 1000,
  );
  final total = coffee.total + pastry.total;
  final tip = 100 * scale;
  final cash = 500 * scale;
  return _saleValues(
    {
      'created_at': '2026-12-03T14:55:00+07:00',
      'created_by_name': 'Sample Server',
      'exchange_rate': currency == 'KHR' ? '0.00025' : '4000',
      'sale_type': 'delivery',
      'quote': [
        {
          'product_name': 'Iced Coffee',
          'portion_name': 'Large',
          'modifiers': ['Oat milk'],
          'quantity': 2,
          'unit_price_minor': 350 * scale,
          ...coffee.amounts,
        },
        {
          'product_name': 'Croissant',
          'quantity': 1,
          'unit_price_minor': 250 * scale,
          ...pastry.amounts,
        },
      ],
      'tax_rule': {
        'tax_mode': 'exclusive',
        'tax_1_name': 'VAT',
        'tax_1_rate': 10,
      },
      'bill_totals': {'tax_1_amount': coffee.tax1 + pastry.tax1},
      'tip_minor': tip,
      'payments': [
        {
          'payment_type_name': 'Cash',
          'currency': currency,
          'amount_minor': cash + 100 * scale,
        },
        {
          'payment_type_name': 'Cash',
          'currency': currency,
          'amount_minor': 100 * scale,
          'entry_type': 'change',
        },
        {
          'payment_type_name': 'Card',
          'currency': currency,
          'amount_minor': total + tip - cash,
        },
      ],
    },
    const {
      'sale_type_name': 'Delivery',
      'delivery_company_name': 'Sample Courier',
      'table_code': 'A12',
      'guest_cover': 2,
    },
    total,
    currency,
    const {
      'business': {'timezone': 'Asia/Phnom_Penh'},
    },
  );
}

String _saleProducts(Json request, String currency) {
  final products = groupSaleItems([
    for (final row in jsonRows(request['quote']))
      if (row['total_minor'] == null && row['total_amount'] is int)
        {...row, 'total_minor': row['total_amount']}
      else
        row,
  ], matchProductId: true);
  final items = <String>[];
  for (final row in products) {
    final name = _string(
      row['product_name'] ??
          row['name_en'] ??
          row['name_km'] ??
          row['product_code'] ??
          row['product_id'],
    );
    final portion = _string(row['portion_name']);
    final options = [
      if (!const {'', 'normal', 'unit'}.contains(portion.toLowerCase()))
        portion,
      ...const LineSplitter().convert(
        ticketModifierText(row['modifiers'], 'en'),
      ),
    ];
    final quantity = row['quantity'] ?? '—';
    final unitPrice = _amount(row['unit_price_minor'], currency);
    final discount = _amount(row['discount_minor'] ?? 0, currency);
    final amount = _amount(row['total_minor'], currency);
    final note = _string(row['note']);
    items.add(
      [
        if (name.isNotEmpty) name,
        if (options.isNotEmpty) '  ${options.join(' · ')}',
        '  Qty $quantity × $unitPrice | Discount $discount | Amount $amount',
        if (note.isNotEmpty) '  Note: $note',
      ].join('\n'),
    );
  }
  final billDiscount = request['bill_discount_amount_minor'];
  final lines = [
    if (items.isNotEmpty) items.join('\n------------------------\n'),
    if (billDiscount is int && billDiscount > 0)
      'Bill discount: ${billDiscount.toMinorCurrency(currency)}',
  ];
  return lines.isEmpty ? '—' : lines.join('\n');
}

typedef _SalePayment = ({
  String name,
  String currency,
  int amount,
  bool isChange,
});

List<_SalePayment> _salePayments(Json request, Json receipt) {
  final names = _map(receipt['payment_type_names']);
  final payments = <_SalePayment>[];
  for (final row in jsonRows(request['payments'])) {
    final currency = row['currency'];
    final amount = row['amount_minor'];
    if ((currency != 'USD' && currency != 'KHR') || amount is! int) continue;
    final type = row['payment_type_id'];
    payments.add((
      name: _value(row['payment_type_name'] ?? names[type] ?? type),
      currency: currency as String,
      amount: amount,
      isChange: row['entry_type'] == 'change',
    ));
  }
  return payments;
}

String _paymentLine(_SalePayment payment) {
  final name = payment.isChange ? '${payment.name} (Change)' : payment.name;
  final amount = payment.isChange ? -payment.amount : payment.amount;
  return '$name: ${amount.toMinorCurrency(payment.currency)}';
}

String _amount(Object? value, String currency) =>
    value is int ? value.toMinorCurrency(currency) : '—';

String _closingCounts(Object? counts) {
  final rows = counts is List ? counts.take(20) : const [];
  final lines = [
    for (final row in rows.map(_map))
      if (row['declared_minor'] case final int amount)
        if (row['currency'] == 'USD' || row['currency'] == 'KHR')
          '${_value(row['payment_type_name'])}: ${amount.toMinorCurrency(row['currency'] as String)}',
  ];
  return lines.isEmpty ? '—' : lines.join('\n');
}

DateTime? _timestamp(Object? value, Object? timezone) {
  final instant = DateTime.tryParse(_string(value));
  if (instant == null || timezone is! String) return instant;
  try {
    return tz.TZDateTime.from(instant, tz.getLocation(timezone));
  } on tz.LocationNotFoundException {
    return instant;
  }
}

String _date(DateTime date) =>
    '${_two(date.day)}/${_two(date.month)}/${date.year.toString().padLeft(4, '0')}';
String _dateTime(DateTime date) =>
    '${_date(date)} ${_two(date.hour)}:${_two(date.minute)}';
String _two(int number) => number.toString().padLeft(2, '0');
Json _map(Object? value) => value is Map ? jsonObject(value) : const {};
String _string(Object? value) => value is String ? value.trim() : '';
String _value(Object? value) {
  final text = _string(value);
  if (text.isEmpty) return '—';
  return String.fromCharCodes(text.runes.take(120));
}
