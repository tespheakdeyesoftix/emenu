import 'package:flutter/material.dart';

import '../../../../shared/cart_colors.dart';

class BillInfoChip extends StatelessWidget {
  const BillInfoChip({
    super.key,
    required this.icon,
    required this.label,
    this.trailing,
    this.onTap,
    this.tooltip,
    this.onRemove,
    this.removeTooltip,
  });

  final IconData icon;
  final String label;
  final IconData? trailing;
  final VoidCallback? onTap;
  final String? tooltip;
  final VoidCallback? onRemove;
  final String? removeTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const shape = StadiumBorder();
    final chip = Material(
      color: CartColors.of(context).infoChip,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Icon(icon, size: 17, color: theme.colorScheme.onSurfaceVariant),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (trailing != null)
                Icon(
                  trailing,
                  size: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              if (onRemove != null)
                IconButton(
                  tooltip: removeTooltip,
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 16),
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                ),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}
