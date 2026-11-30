import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/pos_api.dart';

Future<Directory> receiptDirectory() async {
  final root = await getApplicationSupportDirectory();
  return Directory('${root.path}/receipt-printing').create(recursive: true);
}

String? receiptLogoUrl(Json config) {
  final value =
      config['receipt_logo_url'] ??
      (config['assets'] as Map?)?['print_logo_url'];
  return value is String && value.isNotEmpty ? value : null;
}

Future<ui.Image> decodeReceiptBytes(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

class ReceiptAssets {
  ReceiptAssets({this.directory = receiptDirectory, this.download = http.get});
  static final instance = ReceiptAssets();
  final Future<Directory> Function() directory;
  final Future<http.Response> Function(Uri) download;
  final _pending = <String, Future<Uint8List>>{};
  static bool local(String url) =>
      RegExp(r'^local-receipt:[0-9a-f]{64}$').hasMatch(url);

  Uri resolve(Json scope, String value) {
    final origin = PosApi.parseOrigin(scope['_api_origin'] as String);
    final uri = origin.resolve(value);
    if (!{'https', 'http'}.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.host.isEmpty) {
      throw const FormatException('receipt_image_unavailable');
    }
    return uri;
  }

  String key(Json scope, String ref) {
    final tenant = scope['_business_id'];
    if (tenant is! String || tenant.isEmpty) {
      throw const FormatException('receipt_image_unavailable');
    }
    final origin = PosApi.parseOrigin(scope['_api_origin'] as String).origin;
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              origin,
              tenant,
              local(ref) ? ref : resolve(scope, ref).toString(),
            ]),
          ),
        )
        .toString();
  }

  Future<File> _file(String key) async =>
      File('${(await directory()).path}/$key.image');
  Future<void> store(Json scope, String ref, Uint8List bytes) async {
    final file = await _file(key(scope, ref));
    (await decodeReceiptBytes(bytes)).dispose();
    final temp = await file.parent.createTemp('receipt-');
    try {
      final staged = await File('${temp.path}/asset')
          .writeAsBytes(bytes, flush: true);
      await staged.rename(file.path);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<File> _transferFile(List<String> identity, String kind) async {
    final id = sha256.convert(utf8.encode(jsonEncode([...identity, kind])));
    return File('${(await directory()).path}/pending-$id.json');
  }

  Future<void> rememberTransfer(
    List<String> identity,
    String kind,
    String ref,
  ) async {
    final file = await _transferFile(identity, kind);
    final temp = await file.parent.createTemp('pending-');
    try {
      await (await File(
        '${temp.path}/ref',
      ).writeAsString(ref, flush: true)).rename(file.path);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<String?> pendingTransfer(List<String> identity, String kind) async {
    final file = await _transferFile(identity, kind);
    if (!await file.exists()) return null;
    final ref = await file.readAsString();
    return local(ref) ? ref : null;
  }

  Future<void> forgetTransfer(List<String> identity, String kind) async {
    final file = await _transferFile(identity, kind);
    if (await file.exists()) await file.delete();
  }

  Future<String> stage(Json scope, Uint8List bytes) async {
    final ref = 'local-receipt:${sha256.convert(bytes)}';
    await store(scope, ref, bytes);
    return ref;
  }

  Future<Uint8List> bytes(Json scope, String ref) async {
    try {
      final id = key(scope, ref);
      return await (_pending[id] ??= _load(scope, ref, id).whenComplete(() {
        _pending.remove(id);
      }));
    } catch (_) {
      throw const FormatException('receipt_image_unavailable');
    }
  }

  Future<Uint8List> _load(Json scope, String ref, String id) async {
    final file = await _file(id);
    if (await file.exists()) {
      final cached = await file.readAsBytes();
      try {
        (await decodeReceiptBytes(cached)).dispose();
        return cached;
      } catch (_) {
        if (local(ref)) rethrow;
      }
    }
    if (local(ref)) throw const FormatException('receipt_image_unavailable');
    final uri = resolve(scope, ref);
    // Prior releases stored only the profile fallback logo under its absolute URL.
    if (ref == receiptLogoUrl(scope) &&
        uri.origin ==
            PosApi.parseOrigin(scope['_api_origin'] as String).origin) {
      final old = File(
        '${file.parent.path}/${sha256.convert(utf8.encode(ref))}.image',
      );
      if (await old.exists()) {
        final bytes = await old.readAsBytes();
        try {
          await store(scope, ref, bytes);
          return bytes;
        } on Exception {
          /* Fetch a fresh copy if the old file is unreadable. */
        }
      }
    }
    final response = await download(uri).timeout(const Duration(seconds: 8));
    if (response.statusCode != 200 ||
        response.bodyBytes.length > 8 * 1024 * 1024) {
      throw const FormatException('receipt_image_unavailable');
    }
    await store(scope, ref, response.bodyBytes);
    return response.bodyBytes;
  }

  Future<ui.Image?> image(Json scope, String? ref) async =>
      ref == null ? null : decodeReceiptBytes(await bytes(scope, ref));

  static bool needsExtraction(Map settings) =>
      [settings, ...jsonRows(settings['variants'])].any(
        (row) => ['logo', 'bank_qr'].any(
          (kind) =>
              row.containsKey('${kind}_png') ||
              (row['${kind}_url'] is String &&
                  (row['${kind}_url'] as String).startsWith('data:')),
        ),
      );

  Future<Json> extractLegacy(Json scope, Json settings) async {
    final result = {...settings};
    for (final kind in ['logo', 'bank_qr']) {
      var embedded = result.remove('${kind}_png');
      final url = result['${kind}_url'];
      if (url is String && url.startsWith('data:')) {
        final data = Uri.tryParse(url)?.data;
        if (data == null || data.mimeType != 'image/png' || !data.isBase64) {
          throw const FormatException('receipt_image_unavailable');
        }
        embedded = data.contentText;
        result.remove('${kind}_url');
      }
      if (embedded is String &&
          embedded.isNotEmpty &&
          result['${kind}_url'] == null) {
        result['${kind}_url'] = await stage(scope, base64Decode(embedded));
      }
    }
    if (result['variants'] is List) {
      result['variants'] = await Future.wait(
        jsonRows(result['variants']).map((v) => extractLegacy(scope, v)),
      );
    }
    return result;
  }
}

Future<ui.Image?> receiptLogo(Json config, {ReceiptAssets? cache}) =>
    (cache ?? ReceiptAssets.instance).image(
      config,
      (config['pos_receipt'] as Map?)?['logo_url'] as String? ??
          receiptLogoUrl(config),
    );
Future<ui.Image?> receiptBankQr(Json config, {ReceiptAssets? cache}) =>
    (cache ?? ReceiptAssets.instance).image(
      config,
      (config['pos_receipt'] as Map?)?['bank_qr_url'] as String?,
    );

Future<void> warmReceiptAssets(Json config, {ReceiptAssets? cache}) async {
  final primary = config['pos_receipt'] as Map?;
  final refs = <String>{
    if (receiptLogoUrl(config) case final String fallback) fallback,
  };
  for (final template in [?primary, ...jsonRows(primary?['variants'])]) {
    for (final key in ['logo_url', 'bank_qr_url']) {
      if (template[key] case final String url) refs.add(url);
    }
  }
  await Future.wait(
    refs.map((url) async {
      try {
        await (cache ?? ReceiptAssets.instance).bytes(config, url);
      } catch (_) {
        // A later context refresh or an explicit preview/print retries the download.
      }
    }),
  );
}
