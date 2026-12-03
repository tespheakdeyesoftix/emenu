import 'package:flutter/material.dart';

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTile(
      enabled: onTap != null,
      onTap: onTap,
      shape: const RoundedRectangleBorder(),
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 5, 12, 5),
      horizontalTitleGap: 12,
      leading: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: destructive ? colors.errorContainer : colors.surfaceContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          size: 21,
          color: destructive ? colors.error : colors.onSurface,
        ),
      ),
      titleTextStyle: theme.textTheme.titleMedium?.copyWith(
        color: destructive ? colors.error : colors.onSurface,
      ),
      subtitleTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: colors.onSurfaceVariant,
      ),
      title: Text(title),
      subtitle: Text(description, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Icon(
        Icons.chevron_right,
        size: 18,
        color: colors.onSurfaceVariant,
      ),
    );
  }
}
