import 'package:flutter/material.dart';

import '../../shared/brand_mark.dart';
import '../../ui/shared_widgets.dart';

class AccessAppBar extends StatelessWidget implements PreferredSizeWidget {
  const AccessAppBar({super.key, this.businessSelector});

  final Widget? businessSelector;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    title: LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 90
          ? BrandMark(size: constraints.maxWidth.clamp(0.0, 34.0))
          : const Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                BrandMark(size: 34),
                Flexible(child: Text('ePOS', overflow: TextOverflow.ellipsis)),
              ],
            ),
    ),
    actions: [
      ?businessSelector,
      const LanguageButton(),
      const SizedBox(width: 16),
    ],
  );
}
