import 'package:flutter/material.dart';

/// Keeps desktop search centered independently of the title and action widths.
class RegisterAppBar extends StatelessWidget {
  const RegisterAppBar({
    super.key,
    required this.title,
    required this.actions,
    this.leading,
    this.search,
    this.onCloseProductSearch,
    this.center,
    this.toolbar,
    this.compactSearchOpen,
  });

  final Widget title;
  final Widget? leading, search, center, toolbar;
  final VoidCallback? onCloseProductSearch;
  final List<Widget> actions;
  final bool? compactSearchOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final heading = Row(
        spacing: 6,
        children: [
          ?leading,
          Expanded(child: title),
        ],
      );
      if (search != null && onCloseProductSearch != null) {
        return _CompactProductBar(
          heading: heading,
          search: search!,
          actions: actions,
          onClose: onCloseProductSearch!,
        );
      }
      final controls = Align(
        alignment: AlignmentDirectional.centerEnd,
        widthFactor: 1,
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: actions,
        ),
      );
      if (toolbar != null) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        return Row(
          spacing: compactSearchOpen == null ? 16 : 4,
          children: [
            if (compactSearchOpen == null)
              SizedBox(width: 210 * scale, child: heading)
            else if (!compactSearchOpen!)
              Expanded(child: heading),
            if (compactSearchOpen == false)
              toolbar!
            else
              Expanded(child: toolbar!),
            if (actions.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .22),
                child: controls,
              ),
          ],
        );
      }
      final middle = center ?? search;
      if (middle != null && box.maxWidth >= (center == null ? 600 : 900)) {
        final fraction = center != null
            ? .52
            : box.maxWidth < 900 && actions.length >= 3
            ? .30
            : .40;
        final width = (box.maxWidth * fraction).clamp(180.0, 640.0);
        return Row(
          key: const ValueKey('register-app-bar-row'),
          spacing: 12,
          children: [
            Expanded(child: heading),
            SizedBox(
              key: ValueKey(
                center == null
                    ? 'centered-register-search'
                    : 'centered-register-tabs',
              ),
              width: width,
              child: middle,
            ),
            Expanded(child: controls),
          ],
        );
      }
      final primary = Row(
        spacing: 8,
        children: [
          Expanded(child: heading),
          if (actions.isNotEmpty) Expanded(child: controls),
        ],
      );
      return middle == null
          ? primary
          : Column(spacing: 6, children: [primary, middle]);
    },
  );
}

class _CompactProductBar extends StatefulWidget {
  const _CompactProductBar({
    required this.heading,
    required this.search,
    required this.actions,
    required this.onClose,
  });

  final Widget heading, search;
  final List<Widget> actions;
  final VoidCallback onClose;

  @override
  State<_CompactProductBar> createState() => _CompactProductBarState();
}

class _CompactProductBarState extends State<_CompactProductBar> {
  bool searching = false;

  @override
  Widget build(BuildContext context) {
    final labels = MaterialLocalizations.of(context);
    return Row(
      children: [
        if (searching) ...[
          IconButton(
            tooltip: labels.closeButtonTooltip,
            icon: const BackButtonIcon(),
            onPressed: () {
              widget.onClose();
              setState(() => searching = false);
            },
          ),
          Expanded(child: widget.search),
        ] else ...[
          Expanded(child: widget.heading),
          IconButton(
            tooltip: labels.searchFieldLabel,
            icon: const Icon(Icons.search),
            onPressed: () => setState(() => searching = true),
          ),
          ...widget.actions,
        ],
      ],
    );
  }
}
