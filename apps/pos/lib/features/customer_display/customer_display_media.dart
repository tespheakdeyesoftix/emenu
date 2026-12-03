import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Cache files are shared with the display engine, never cashier credentials.
class CustomerDisplayMedia {
  CustomerDisplayMedia({http.Client? client, this.directory})
    : client = client ?? http.Client();
  final Future<Directory> Function()? directory;
  final http.Client client;
  final Map<String, Future<String>> _pending = {};
  static const maxImageBytes = 8 * 1024 * 1024;
  static const maxVideoBytes = 50 * 1024 * 1024;
  static const cacheBytes = 1024 * 1024 * 1024;

  Future<String> resolve(
    String scope,
    Uri origin,
    String url, {
    bool video = false,
    int? maxBytes,
  }) {
    final uri = origin.resolve(url);
    if (!{'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return Future.error(const FormatException('cd_media_failed'));
    }
    final limit = maxBytes ?? (video ? maxVideoBytes : maxImageBytes);
    final key = sha256
        .convert(utf8.encode('$scope|$uri|$video|$limit'))
        .toString();
    return _pending.putIfAbsent(
      key,
      () => _load(key, uri, video, limit).whenComplete(() {
        _pending.remove(key);
      }),
    );
  }

  Future<String> _load(String key, Uri uri, bool video, int limit) async {
    final folder = await _directory();
    final file = File('${folder.path}/$key.${video ? 'mp4' : 'image'}');
    if (await file.exists() && await file.length() > 0) {
      await file.setLastModified(DateTime.now());
      return file.path;
    }
    final response = await client
        .send(http.Request('GET', uri))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200 || (response.contentLength ?? 0) > limit) {
      await response.stream.listen((_) {}).cancel();
      throw const FormatException('cd_media_failed');
    }
    final type = response.headers['content-type']?.split(';').first;
    if (type != null &&
        !(video
                ? {'video/mp4', 'application/octet-stream'}
                : {
                    'image/png',
                    'image/jpeg',
                    'image/webp',
                    'application/octet-stream',
                  })
            .contains(type)) {
      await response.stream.listen((_) {}).cancel();
      throw const FormatException('cd_media_failed');
    }
    final temp = await folder.createTemp('download-');
    try {
      final staged = File('${temp.path}/media');
      final sink = staged.openWrite();
      var length = 0;
      final prefix = <int>[];
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 30),
        )) {
          length += chunk.length;
          if (length > limit) throw const FormatException('cd_media_failed');
          if (prefix.length < 16) prefix.addAll(chunk.take(16 - prefix.length));
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      final image =
          prefix.length >= 12 &&
          ((prefix[0] == 137 &&
                  prefix[1] == 80 &&
                  prefix[2] == 78 &&
                  prefix[3] == 71) ||
              (prefix[0] == 255 && prefix[1] == 216 && prefix[2] == 255) ||
              (String.fromCharCodes(prefix.take(4)) == 'RIFF' &&
                  String.fromCharCodes(prefix.skip(8).take(4)) == 'WEBP'));
      final mp4 =
          prefix.length >= 12 &&
          String.fromCharCodes(prefix.skip(4).take(4)) == 'ftyp';
      if (length == 0 || !(video ? mp4 : image)) {
        throw const FormatException('cd_media_failed');
      }
      await staged.rename(file.path);
      return file.path;
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<void> prune(Set<String> protectedPaths) async {
    final directory = await _directory();
    if (!await directory.exists()) return;
    final files = await directory
        .list()
        .where((item) => item is File)
        .cast<File>()
        .toList();
    final stats = <File, FileStat>{
      for (final file in files) file: await file.stat(),
    };
    var total = stats.values.fold<int>(0, (sum, stat) => sum + stat.size);
    files.sort((a, b) => stats[a]!.modified.compareTo(stats[b]!.modified));
    for (final file in files) {
      if (total <= cacheBytes) break;
      if (protectedPaths.contains(file.path)) continue;
      await file.delete();
      total -= stats[file]!.size;
    }
  }

  void dispose() => client.close();

  Future<Directory> _directory() async {
    if (directory != null) return (await directory!()).create(recursive: true);
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/customer-display-media')
        .create(recursive: true);
  }
}
