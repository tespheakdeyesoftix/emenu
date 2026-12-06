import 'package:package_info_plus/package_info_plus.dart';

import '../../core/api_endpoint.dart';
import '../../core/pos_api.dart';

enum AppReleasePlatform { windows, android, ios }

class AppReleaseVersion implements Comparable<AppReleaseVersion> {
  AppReleaseVersion(this.version, this.buildNumber)
    : _parts = version.split('.').map(int.parse).toList() {
    if (_parts.length != 3 ||
        _parts.any((part) => part < 0) ||
        buildNumber < 0) {
      throw const FormatException('Invalid app version');
    }
  }

  final String version;
  final int buildNumber;
  final List<int> _parts;

  String get label => 'v$version${buildNumber == 0 ? '' : '+$buildNumber'}';

  @override
  int compareTo(AppReleaseVersion other) {
    for (var index = 0; index < _parts.length; index++) {
      final comparison = _parts[index].compareTo(other._parts[index]);
      if (comparison != 0) return comparison;
    }
    return buildNumber.compareTo(other.buildNumber);
  }
}

class AppRelease {
  const AppRelease({
    required this.version,
    required this.downloadUrl,
    this.publishedOn,
    this.releaseNotes,
  });

  final AppReleaseVersion version;
  final Uri downloadUrl;
  final DateTime? publishedOn;
  final String? releaseNotes;

  factory AppRelease.fromJson(Json json) {
    final version = json['version'];
    final build = json['build_number'];
    final download = json['download_url'];
    final publishedOn = json['published_on'];
    final notes = json['release_notes'];
    final uri = download is String ? Uri.tryParse(download) : null;
    final date = publishedOn is String ? DateTime.tryParse(publishedOn) : null;
    if (version is! String ||
        build is! int ||
        build < 1 ||
        uri == null ||
        uri.scheme != 'https' ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (publishedOn != null &&
            (date == null ||
                date.toIso8601String().split('T').first != publishedOn)) ||
        (notes != null && notes is! String)) {
      throw const FormatException('Invalid app release');
    }
    return AppRelease(
      version: AppReleaseVersion(version, build),
      downloadUrl: uri,
      publishedOn: date,
      releaseNotes: notes as String?,
    );
  }
}

class AppUpdateService {
  const AppUpdateService({this.apiFactory});

  final PosApi Function(String origin)? apiFactory;

  Future<AppReleaseVersion> installedVersion() async {
    final package = await PackageInfo.fromPlatform();
    return AppReleaseVersion(
      package.version,
      package.buildNumber.isEmpty ? 0 : int.parse(package.buildNumber),
    );
  }

  Future<AppRelease?> latestRelease(
    String origin,
    AppReleasePlatform platform,
  ) async {
    final api = (apiFactory ?? PosApi.new)(origin);
    try {
      final result = await api.request(
        ApiEndpoint.appRelease,
        query: {'platform': platform.name},
      );
      if (result['platform'] != platform.name ||
          !result.containsKey('release')) {
        throw const FormatException('Invalid app release response');
      }
      final release = result['release'];
      return release == null ? null : AppRelease.fromJson(jsonObject(release));
    } finally {
      api.close();
    }
  }
}
