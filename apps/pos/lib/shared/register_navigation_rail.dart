import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Keeps the profile visible and collapses utility actions when all navigation
/// items cannot fit at their normal touch-target size.
class RegisterNavigationRail extends StatelessWidget {
  const RegisterNavigationRail({
    super.key,
    required this.header,
    required this.destinations,
    required this.footer,
    required this.overflowMenu,
    required this.profile,
    this.overflowSelected = false,
  });

  final List<Widget> header, destinations, footer, overflowMenu;
  final Widget profile;
  final bool overflowSelected;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ...header,
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) {
            final compact =
                box.maxHeight <
                (destinations.length + footer.length + 1) *
                    RegisterRailItem.extent;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: ListView(children: destinations)),
                if (compact)
                  MenuAnchor(
                    key: const ValueKey('register-rail-more'),
                    menuChildren: overflowMenu,
                    builder: (context, menu, _) => RegisterRailItem(
                      icon: const Icon(Icons.more_horiz),
                      label: 'cart_more'.tr,
                      selected: overflowSelected,
                      onTap: () => menu.isOpen ? menu.close() : menu.open(),
                    ),
                  )
                else
                  ...footer,
                profile,
              ],
            );
          },
        ),
      ),
    ],
  );
}

class RegisterRailItem extends StatelessWidget {
  const RegisterRailItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  static const _height = 56.0;
  static const _spacing = 10.0;
  static const extent = _height + _spacing;

  final Widget icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: _spacing),
      child: Semantics(
        button: true,
        selected: selected,
        child: Tooltip(
          message: label,
          child: Material(
            color: selected ? colors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(18),
              hoverColor: colors.primary.withValues(alpha: .06),
              child: Container(
                constraints: const BoxConstraints(minHeight: _height),
                alignment: Alignment.center,
                child: IconTheme.merge(
                  data: IconThemeData(
                    color: selected
                        ? colors.onPrimary
                        : colors.onSurfaceVariant,
                  ),
                  child: icon,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
