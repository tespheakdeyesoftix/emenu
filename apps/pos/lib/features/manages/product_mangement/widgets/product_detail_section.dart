import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ProductDetailSection extends StatelessWidget {
  const ProductDetailSection(
    this.title,
    this.icon, {
    required this.children,
    this.count,
    this.open = false,
    this.action,
    super.key,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;
  final int? count;
  final bool open;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey(title),
        initiallyExpanded: open,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(icon, color: theme.colorScheme.primary),
        title: Text(title.tr, style: theme.textTheme.titleMedium),
        trailing: null,
        subtitle: count == null ? null : Text('$count ${'pd_configured'.tr}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...children,
          if (action != null)
            Align(alignment: AlignmentDirectional.centerEnd, child: action!),
        ],
      ),
    );
  }
}

class ProductFact extends StatelessWidget {
  const ProductFact(this.label, this.value, {super.key});
  final String label;
  final dynamic value;
  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    if (value == null || value.toString().trim().isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label.tr,
              style: style.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Text(value.toString(), style: style.bodyMedium),
          ),
        ],
      ),
    );
  }
}
