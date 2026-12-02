import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Uses installed package metadata, including build-name/build-number overrides.
class AppVersionLabel extends StatefulWidget {
  const AppVersionLabel({super.key});

  @override
  State<AppVersionLabel> createState() => _AppVersionLabelState();
}

class _AppVersionLabelState extends State<AppVersionLabel> {
  late final Future<String?> version = _readVersion();

  Future<String?> _readVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isEmpty) return null;
      return 'v${info.version}${info.buildNumber.isEmpty ? '' : '+${info.buildNumber}'}';
    } catch (_) {
      // Metadata must never block startup or sign-in on an unsupported host.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: version,
    builder: (context, snapshot) => snapshot.data == null
        ? const SizedBox.shrink()
        : Text(
            snapshot.data!,
            key: const ValueKey('app-version'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
  );
}
