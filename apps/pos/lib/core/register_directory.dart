import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:path_provider_windows/path_provider_windows.dart';

Future<Directory> registerSupportDirectory() async {
  if (!Platform.isWindows) return getApplicationSupportDirectory();
  // Read FOLDERID_RoamingAppData without first creating the new product folder.
  final Future<String?> roamingPath = PathProviderWindows().getPath(
    '{3EB685DB-65F9-4CF6-A03A-E3EF65729F3D}',
  );
  final roaming = await roamingPath;
  if (roaming == null) return getApplicationSupportDirectory();

  final company = Directory('$roaming\\com.emenu');
  final legacy = Directory('${company.path}\\eMenu POS');
  if (!await legacy.exists()) return getApplicationSupportDirectory();

  // Secure storage resolves the Windows ProductName independently. Point its
  // new directory at the same files, and keep the original path for vault keys
  // derived from the absolute register directory.
  final current = Directory('${company.path}\\ePOS');
  if (!await current.exists()) {
    final shell = '${Platform.environment['SystemRoot']}\\System32\\cmd.exe';
    final result = await Process.run(shell, const [
      '/d',
      '/c',
      'mklink',
      '/J',
      'ePOS',
      'eMenu POS',
    ], workingDirectory: company.path);
    if (result.exitCode != 0 && !await current.exists()) {
      throw FileSystemException(
        'Could not link the existing register data',
        current.path,
      );
    }
  }
  if (!await FileSystemEntity.identical(
    await current.resolveSymbolicLinks(),
    await legacy.resolveSymbolicLinks(),
  )) {
    throw FileSystemException(
      'Two separate register data folders exist',
      company.path,
    );
  }
  return legacy;
}
