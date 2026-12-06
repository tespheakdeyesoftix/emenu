import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/pos_api.dart';
import '../../../shared/detail_dialog.dart';
import '../app_update_service.dart';
import 'settings_row.dart';

class CheckForUpdateWidget extends StatelessWidget {
  const CheckForUpdateWidget({
    super.key,
    required this.apiOrigin,
    this.service = const AppUpdateService(),
    this.openDownload,
  });

  final String? apiOrigin;
  final AppUpdateService service;
  final Future<bool> Function(Uri)? openDownload;

  @override
  Widget build(BuildContext context) => SettingsRow(
    key: const ValueKey('check-for-update'),
    icon: Icons.system_update_outlined,
    title: 'app_update_title'.tr,
    description: 'app_update_hint'.tr,
    onTap: () {
      final platform = switch (Theme.of(context).platform) {
        TargetPlatform.windows => AppReleasePlatform.windows,
        TargetPlatform.android => AppReleasePlatform.android,
        TargetPlatform.iOS => AppReleasePlatform.ios,
        _ => null,
      };
      final fullScreen =
          platform == AppReleasePlatform.android ||
          platform == AppReleasePlatform.ios;
      showResponsiveDialog<void>(
        context: context,
        fullScreen: fullScreen,
        builder: (_) => _AppUpdateView(
          apiOrigin: apiOrigin,
          platform: platform,
          fullScreen: fullScreen,
          service: service,
          openDownload:
              openDownload ??
              (url) => launchUrl(url, mode: LaunchMode.externalApplication),
        ),
      );
    },
  );
}

class _AppUpdateView extends StatefulWidget {
  const _AppUpdateView({
    required this.apiOrigin,
    required this.platform,
    required this.fullScreen,
    required this.service,
    required this.openDownload,
  });

  final String? apiOrigin;
  final AppReleasePlatform? platform;
  final bool fullScreen;
  final AppUpdateService service;
  final Future<bool> Function(Uri) openDownload;

  @override
  State<_AppUpdateView> createState() => _AppUpdateViewState();
}

class _AppUpdateViewState extends State<_AppUpdateView> {
  AppReleaseVersion? _installed;
  AppRelease? _release;
  String? _error;
  bool _checking = false, _opening = false, _downloadFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _release = null;
      _error = null;
      _downloadFailed = false;
    });
    try {
      final installed = _installed ?? await widget.service.installedVersion();
      if (!mounted) return;
      setState(() => _installed = installed);
      final platform = widget.platform;
      if (platform == null) return;
      final origin = widget.apiOrigin;
      if (origin == null) throw const FormatException('Missing POS API origin');
      final release = await widget.service.latestRelease(origin, platform);
      if (mounted) setState(() => _release = release);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = switch (error) {
            PosApiError(status: 0) => 'app_update_offline',
            PosApiError(status: 401 || 403 || 404) =>
              'app_update_endpoint_missing',
            PosApiError(code: 'APP_RELEASE_UNAVAILABLE') =>
              'app_update_invalid_release',
            _ => 'app_update_check_failed',
          },
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _download(Uri url) async {
    setState(() {
      _opening = true;
      _downloadFailed = false;
    });
    var opened = false;
    try {
      opened = await widget.openDownload(url);
    } catch (_) {
      // A missing browser or rejected launch can be retried from this view.
    } finally {
      if (mounted) {
        setState(() {
          _opening = false;
          _downloadFailed = !opened;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final installed = _installed;
    final release = _release;
    final newer =
        release != null &&
        installed != null &&
        release.version.compareTo(installed) > 0;
    final androidBuildTooLow =
        newer &&
        widget.platform == AppReleasePlatform.android &&
        release.version.buildNumber <= installed.buildNumber;
    final update = newer && !androidBuildTooLow ? release : null;
    final status = switch ((_checking, _error, widget.platform, release)) {
      (true, _, _, _) => 'app_update_checking',
      (_, final String error, _, _) => error,
      (_, _, null, _) => 'app_update_unsupported',
      (_, _, _, null) => 'app_update_not_published',
      _ when androidBuildTooLow => 'app_update_android_build_too_low',
      _ => update == null ? 'app_update_current' : 'app_update_available',
    };
    final theme = Theme.of(context);

    return ResponsiveFormDialog(
      fullScreen: widget.fullScreen,
      title: Text('app_update_title'.tr),
      constraints: const BoxConstraints(maxWidth: 480),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(status.tr, style: theme.textTheme.titleMedium),
            ),
            if (_checking) const LinearProgressIndicator(),
            if (installed != null || release != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      if (installed != null)
                        _versionLine(
                          theme,
                          'app_update_installed'.tr,
                          installed.label,
                        ),
                      if (release != null)
                        _versionLine(
                          theme,
                          'app_update_latest'.tr,
                          release.version.label,
                        ),
                      if (release?.publishedOn case final DateTime date)
                        _versionLine(
                          theme,
                          'app_update_published'.tr,
                          [
                            date.day.toString().padLeft(2, '0'),
                            date.month.toString().padLeft(2, '0'),
                            date.year.toString().padLeft(4, '0'),
                          ].join('/'),
                        ),
                    ],
                  ),
                ),
              ),
            if (update?.releaseNotes case final String notes
                when notes.isNotEmpty)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    'app_update_notes'.tr,
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(notes),
                ],
              ),
            if (_downloadFailed)
              Text(
                'app_update_download_failed'.tr,
                style: TextStyle(color: theme.colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        if (!widget.fullScreen)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('close'.tr),
          ),
        if (widget.platform != null)
          OutlinedButton(
            onPressed: _checking || _opening ? null : _check,
            child: Text('app_update_check_again'.tr),
          ),
        if (update != null)
          FilledButton.icon(
            onPressed: _opening ? null : () => _download(update.downloadUrl),
            icon: const Icon(Icons.download_outlined),
            label: Text('app_update_download'.tr),
          ),
      ],
    );
  }

  Widget _versionLine(ThemeData theme, String label, String value) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      Text(label, style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    ],
  );
}
