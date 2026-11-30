import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../shared/network_cached_image_widget.dart';

class SelectDeliveryCompanyDialogWidget extends StatelessWidget {
  const SelectDeliveryCompanyDialogWidget({
    super.key,
    required this.companies,
    this.selected,
  });
  final List<Json> companies;
  final String? selected;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('choose_delivery_company'.tr),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            if (companies.isEmpty) Text('no_delivery_companies'.tr),
            for (final company in companies)
              Card(
                child: ListTile(
                  leading: SizedBox.square(
                    dimension: 36,
                    child: NetworkCachedImageWidget(
                      imageUrl: company['logo_url'] as String?,
                      fit: BoxFit.contain,
                      fallback: const Icon(Icons.local_shipping_outlined),
                    ),
                  ),
                  title: Text(company['name']),
                  trailing: company['id'] == selected
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(context, company['id']),
                ),
              ),
          ],
        ),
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
