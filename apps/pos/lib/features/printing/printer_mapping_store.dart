import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../core/pos_api.dart';
import 'receipt_assets.dart';
import 'receipt_printer.dart';

/// Only physical-device assignments live here. The server owns logical printers.
class PrinterMappingStore {
  PrinterMappingStore({Future<Directory> Function()? directory})
    : directory = directory ?? receiptDirectory;
  static final instance = PrinterMappingStore();
  final Future<Directory> Function() directory;
  Future<void> _writes = Future.value();

  static String scope(String origin, String business, String profile) =>
      jsonEncode([origin, business, profile]);

  Future<File> _file(String scope) async => File(
    '${(await directory()).path}/mappings-${sha256.convert(utf8.encode(scope))}.json',
  );

  Future<Map<String, List<ReceiptPrinterSettings>>> read(String scope) async {
    await _writes;
    final file = await _file(scope);
    if (!await file.exists()) return {};
    final data = jsonObject(jsonDecode(await file.readAsString()));
    return data.map(
      (id, value) => MapEntry(
        id,
        jsonRows(value).map(ReceiptPrinterSettings.fromJson).toList(),
      ),
    );
  }

  Future<void> save(
    String scope,
    String printerId,
    List<ReceiptPrinterSettings> devices,
  ) {
    final previous = _writes;
    final job = previous.then((_) async {
      final file = await _file(scope);
      final data = await file.exists()
          ? jsonObject(jsonDecode(await file.readAsString()))
          : <String, dynamic>{};
      data[printerId] = {for (final device in devices) device.identity: device}
          .values
          .map((device) => device.toJson())
          .toList();
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(jsonEncode(data), flush: true);
      await temporary.rename(file.path);
    });
    _writes = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  Future<List<ReceiptPrinterSettings>> receiptTargets(
    String scope,
    List<Json> printers,
  ) async {
    final mappings = await read(scope);
    return {
      for (final printer in printers)
        if (printer['printer_type'] == 'Receipt Printer')
          for (final device
              in mappings[printer['id']] ?? <ReceiptPrinterSettings>[])
            device.identity: device,
    }.values.toList();
  }
}
