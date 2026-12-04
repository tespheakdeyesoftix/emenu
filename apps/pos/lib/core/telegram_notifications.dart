import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:http/http.dart' as http;

import '../features/printing/receipt_assets.dart' show receiptLogoUrl;
import '../features/printing/receipt_data.dart';
import '../features/printing/receipt_template.dart';
import '../features/printing/receipt_text.dart';
import '../features/printing/templates/pos_receipt.dart';
import '../features/shifts/summary_report_settings.dart';
import 'pos_api.dart';
import 'register_database.dart';
import 'register_operating.dart';
import 'sale_reference.dart' show displaySaleReference, saleHistoryReference;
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
class TelegramMessageText {
  static const _escape = HtmlEscape(HtmlEscapeMode.element);

  static List<String> preformatted(String text) => [
    for (final part in _splitText(text, 4096))
      '<pre>${_escape.convert(part)}</pre>',
  ];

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

  Future<Json> _savedSettings(String profileId) async {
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

  Future<
    ({
      TelegramSaleDelivery saleDelivery,
      Map<TelegramCloseEvent, TelegramReportDelivery> reports,
    })
  >
  editorSettings(String profileId) async {
    final saved = await _savedSettings(profileId);
    final printSettings = await database.reportSettings(profileId);
    return (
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

  Future<void> saveSettings(
    String profileId, {
    TelegramSaleDelivery? saleDelivery,
    Map<TelegramCloseEvent, TelegramReportDelivery> reports = const {},
  }) => database.transaction(() async {
    final preferences = await _savedSettings(profileId);
    await database.customStatement(
      'INSERT INTO telegram_message_templates(profile_id, templates) VALUES(?, ?) '
      'ON CONFLICT(profile_id) DO UPDATE SET templates = excluded.templates',
      [
        profileId,
        jsonEncode({
          ...preferences,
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
    final saved = await _savedSettings(profileId);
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
          'delivery': delivery
              .copyWith(language: delivery.language.resolved)
              .toJson(),
        },
      );
      return;
    }
    if (result['sale'] is! Map) return;
    final delivery = TelegramSaleDelivery.fromJson(saved['sale_delivery']);
    final setup = delivery.format == TelegramSaleFormat.text
        ? null
        : await database.installation();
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
    if (part == null || format != TelegramSaleFormat.text) {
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
      late final sale = LocalSale.fromJson(_map(snapshot['sale']));
      final day = event == TelegramCloseEvent.working;
      final delivery = TelegramReportDelivery.fromJson(
        _map(snapshot['delivery']),
      );
      if (closing == null && format != TelegramSaleFormat.text) {
        final number = _saleDocumentNumber(sale);
        if (format == TelegramSaleFormat.image) {
          caption = displaySaleReference(sale.id, number);
        } else {
          filename = _pdfFilename(saleHistoryReference(sale.id, number));
        }
      } else if (closing != null && format == TelegramSaleFormat.pdf) {
        filename = _pdfFilename(
          telegramReportFilename(
            closing,
            day: day,
            language: delivery.language,
          ),
        );
        caption = telegramReportCaption(closing, delivery.language);
      }
      if (part == null) {
        if (!canRender()) return null;
        final business = _map(snapshot['business']);
        final List<TelegramReceiptPart>? rendered;
        if (closing == null) {
          rendered = await _saleParts(
            format: format,
            receiptSettings: _map(snapshot['receipt_settings']),
            assets: _map(snapshot['assets']),
            receipt: () => ReceiptData.completed(sale, {'business': business}),
            canRender: canRender,
          );
        } else {
          if (readReport == null) return null;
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
      return _textParts(telegramReportText(lines));
    }
    final pdf = await receiptExporter.exportReportPdf(
      lines: lines,
      canRender: canRender,
    );
    return pdf == null ? null : [(extension: 'pdf', bytes: pdf)];
  }

  Future<List<TelegramReceiptPart>?> _saleParts({
    required TelegramSaleFormat format,
    required Json receiptSettings,
    required Json assets,
    required ReceiptData Function() receipt,
    required bool Function() canRender,
    bool test = false,
  }) {
    if (format != TelegramSaleFormat.text) {
      return receiptExporter.export(
        format: format,
        receiptSettings: receiptSettings,
        assets: assets,
        receipt: receipt,
        canRender: canRender,
      );
    }
    return renderTelegramWhenIdle(canRender, () async {
      final data = receipt()..validateEvent(ReceiptPrintEvent.closeSale);
      final settings = PosReceiptSettings.fromConfig({
        'pos_receipt': receiptSettings,
      });
      final text = receiptText(data, settings.template.layout);
      return _textParts(test ? 'Test receipt\n$text' : text);
    });
  }

  List<TelegramReceiptPart> _textParts(String text) => [
    for (final message in TelegramMessageText.preformatted(text))
      (extension: 'txt', bytes: utf8.encode(message)),
  ];

  Future<void> sendTest({
    required TelegramCloseEvent event,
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
    if (event != TelegramCloseEvent.sale) {
      final day = event == TelegramCloseEvent.working;
      final report = sampleTelegramReport(day: day, currency: currency);
      final language = reportDelivery.language.resolved;
      final parts = await _reportParts(
        report,
        {..._map(context['business']), 'currency': currency},
        reportDelivery.copyWith(language: language),
        day: day,
        manager: true,
        canRender: isCurrent,
        test: true,
      );
      if (parts == null) throw failed;
      final filename = _pdfFilename(
        telegramReportFilename(report, day: day, language: language),
      );
      for (final (index, part) in parts.indexed) {
        if (!isCurrent()) throw unavailable;
        final retry = await _sendPart(
          botToken: botToken,
          chatId: chatId,
          part: index + 1,
          attachment: part,
          filename: filename,
          caption:
              '${language.translate('telegram_test_report')}\n'
              '${telegramReportCaption(report, language)}',
          client: client,
        );
        if (retry != null) throw failed;
      }
      return;
    }
    final config = _map(_map(context['profile'])['config']);
    late final sample = PosReceiptSettings.sample({
      ...context,
      'business': {..._map(context['business']), 'currency': currency},
    }, ReceiptPrintEvent.closeSale);
    final parts = await _saleParts(
      format: saleDelivery.format,
      receiptSettings: saleDelivery.templateSettings(config),
      assets: _receiptAssetScope(context, apiOrigin),
      receipt: () => sample,
      canRender: isCurrent,
      test: true,
    );
    if (parts == null) throw failed;
    final billNumber = _string(_map(sample.value['bill'])['number']);
    final filename = saleDelivery.format == TelegramSaleFormat.pdf
        ? _pdfFilename(billNumber)
        : null;
    final caption = saleDelivery.format == TelegramSaleFormat.image
        ? 'Test receipt\n$billNumber'
        : 'Test receipt';
    for (final (index, attachment) in parts.indexed) {
      if (!isCurrent()) throw unavailable;
      final retry = await _sendPart(
        botToken: botToken,
        chatId: chatId,
        part: index + 1,
        attachment: attachment,
        filename: filename,
        caption: caption,
        client: client,
      );
      if (retry != null) throw failed;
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

Object? _saleDocumentNumber(LocalSale sale) {
  final request = jsonObjectFromString(sale.request);
  final settlement = sale.settlement;
  return (settlement == null
          ? null
          : jsonObjectFromString(settlement)['document_number']) ??
      request['document_number'] ??
      _map(request['draft'])['document_number'] ??
      _map(request['receipt'])['document_number'];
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

Json _map(Object? value) => value is Map ? jsonObject(value) : const {};
String _string(Object? value) => value is String ? value.trim() : '';
