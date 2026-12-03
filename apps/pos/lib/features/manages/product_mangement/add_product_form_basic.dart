import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'add_product_controller.dart';
import 'widgets/add_product_fields.dart';

class AddProductFormBasic extends GetView<AddProductController> {
  const AddProductFormBasic({super.key});

  Future<void> _save(BuildContext context, {required bool startNew}) async {
    final c = controller;
    if (!await c.save(startNew: startNew) ||
        !context.mounted ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    if (startNew) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('manage_product_saved'.tr)));
      c.nameFocus.requestFocus();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final busy = c.saving.value || c.picking.value;
    final canSave = !busy && !c.loading.value && c.categories.isNotEmpty;
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !c.saving.value,
      child: Scaffold(
        appBar: AppBar(title: Text('manage_add_product'.tr)),
        body: !c.service.allowed
            ? Center(child: Text('PERMISSION_DENIED'.tr))
            : SafeArea(
                top: false,
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: Form(
                              key: c.form,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 12,
                                children: [
                                  AddProductPhoto(c, enabled: !busy),
                                  AddProductDetails(c, enabled: !busy),
                                  AddProductCategory(c, enabled: !busy),
                                  if (c.menusEnabled.value)
                                    AddProductMenus(c, enabled: !busy),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    ColoredBox(
                      color: colors.surface,
                      child: Column(
                        children: [
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 640,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 8,
                                  children: [
                                    if (c.error.value case final error?)
                                      Text(
                                        error,
                                        style: TextStyle(color: colors.error),
                                      ),
                                    OverflowBar(
                                      alignment: MainAxisAlignment.end,
                                      spacing: 8,
                                      overflowSpacing: 8,
                                      children: [
                                        OutlinedButton(
                                          onPressed: canSave
                                              ? () => _save(
                                                  context,
                                                  startNew: true,
                                                )
                                              : null,
                                          child: Text('manage_save_and_new'.tr),
                                        ),
                                        FilledButton(
                                          onPressed: canSave
                                              ? () => _save(
                                                  context,
                                                  startNew: false,
                                                )
                                              : null,
                                          child: Text(
                                            (c.saving.value
                                                    ? 'pd_saving'
                                                    : 'save')
                                                .tr,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  });
}
