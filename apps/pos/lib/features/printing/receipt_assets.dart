import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/pos_api.dart';
import 'templates/pos_receipt.dart';

Future<Directory> receiptDirectory() async {
  final root = await getApplicationSupportDirectory();
  return Directory('${root.path}/receipt-printing').create(recursive: true);
}

String? receiptLogoUrl(Json config) {
  final primary =
      config['receipt_logo_url'] ??
      (config['assets'] as Map?)?['print_logo_url'];
  return primary is String && primary.trim().isNotEmpty ? primary : null;
}

Future<ui.Image> decodeReceiptPng(String encoded) async {
  final codec = await ui.instantiateImageCodec(base64Decode(encoded));
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<ui.Image?> receiptLogo(Json config) async {
  try {
    final uploaded = (config['pos_receipt'] as Map?)?['logo_png'];
    if (uploaded is String && uploaded.isNotEmpty) {
      return await decodeReceiptPng(uploaded);
    }
    final url = receiptLogoUrl(config);
    if (url == null) return null;
    return await _loadLogo(url);
  } on Exception catch (error) {
    debugPrint('Receipt logo unavailable: ${error.runtimeType}');
    return null;
  }
}

Future<ui.Image> _loadLogo(String url) async {
  final directory = await receiptDirectory();
  final file = File(
    '${directory.path}/${sha256.convert(utf8.encode(url))}.image',
  );
  if (!await file.exists()) {
    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200 ||
        response.bodyBytes.length > 8 * 1024 * 1024) {
      throw const FormatException('receipt_logo_unavailable');
    }
    // Decode before caching so an HTML error page cannot poison the offline cache.
    final codec = await ui.instantiateImageCodec(response.bodyBytes);
    final frame = await codec.getNextFrame();
    frame.image.dispose();
    codec.dispose();
    await file.writeAsBytes(response.bodyBytes, flush: true);
  }
  final codec = await ui.instantiateImageCodec(await file.readAsBytes());
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

Future<void> warmReceiptAssets(Json config) async {
  if (!PosReceiptSettings.fromConfig(config).showLogo) return;
  try {
    (await receiptLogo(config))?.dispose();
  } catch (_) {
    /* Retry when printing or reconnecting. */
  }
}
