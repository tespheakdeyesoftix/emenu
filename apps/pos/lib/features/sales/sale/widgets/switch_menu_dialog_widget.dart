import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../helpers/helper.dart';

class SwitchMenuDialogWidget extends StatelessWidget {
  const SwitchMenuDialogWidget({
    super.key,
    required this.menus,
    required this.currentMenuId,
  });

  final List<Json> menus;
  final String? currentMenuId;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: Text('sale_change_menu'.tr),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            for (final menu in menus)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(catalogLabel(menu)),
                selected: menu['id'] == currentMenuId,
                selectedTileColor: colors.primaryContainer,
                trailing: menu['id'] == currentMenuId
                    ? const Icon(Icons.check_rounded)
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onTap: () =>
                    Navigator.pop<String>(context, menu['id'] as String),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
      ],
    );
  }
}
