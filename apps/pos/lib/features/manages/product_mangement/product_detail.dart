import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'product_detail_controller.dart';
import 'widgets/product_detail_actions.dart';
import 'widgets/product_detail_header.dart';
import 'widgets/product_information_sections.dart';
import 'widgets/product_option_section.dart';
import 'widgets/product_settings_editors.dart';

class ProductDetail extends GetView<ProductDetailController> {
  const ProductDetail({super.key});
  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final allowed = c.service.allowed,
        loaded = c.data.value != null,
        editable = c.editable;
    final error = c.loadError.value ?? c.editError.value;
    return PopScope(
      canPop: !c.saving.value,
      child: Scaffold(
        appBar: AppBar(
          title: Text('manage_product_details'.tr),
          actions: [
            if (allowed && loaded && c.data.value?['read_only'] != true) ...[
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'pd_edit_product'.tr,
                onPressed: editable ? () => editBasics(context, c) : null,
              ),
              ProductDetailActions(c, enabled: editable),
            ],
          ],
        ),
        body: !allowed
            ? Center(child: Text('PERMISSION_DENIED'.tr))
            : !loaded && c.loading.value
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 780),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                      children: [
                        if (error != null)
                          Card(
                            child: ListTile(
                              title: Text(error),
                              trailing: TextButton(
                                onPressed: c.loading.value ? null : c.reload,
                                child: Text('refresh'.tr),
                              ),
                            ),
                          ),
                        if (loaded) ...[
                          ProductDetailHeader(c),
                          ProductOverviewSection(c),
                          ProductPriceSection(c),
                          ProductOptionSection(c, portion: true),
                          ProductOptionSection(c, portion: false),
                          ProductConfigurationSections(c),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  });
}
