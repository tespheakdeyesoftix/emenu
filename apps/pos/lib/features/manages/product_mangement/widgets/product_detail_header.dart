import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../helpers/helper.dart';
import '../../../../core/currency_format.dart';
import '../../../../shared/network_cached_image_widget.dart';
import '../product_detail_controller.dart';

class ProductDetailHeader extends StatelessWidget {
  const ProductDetailHeader(this.c, {super.key});
  final ProductDetailController c;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), p = c.product, name = catalogLabel(p);
    final price = (p['price_cents'] as num).toCurrency(c.currency);
    final max = p['max_price'] as num?;
    final published = productFlag(p['is_available']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20, top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox.square(
                  dimension: 90,
                  child: NetworkCachedImageWidget(
                    imageUrl: p['image_url'] as String?,
                    label: name,
                  ),
                ),
              ),
              if (c.data.value?['read_only'] != true)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: IconButton.filled(
                    tooltip: 'manage_change_photo'.tr,
                    onPressed: c.editable ? c.changePhoto : null,
                    icon: c.picking.value
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.camera_alt_outlined, size: 18),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                Text(name, style: theme.textTheme.titleLarge),
                if (p['code'] != null)
                  Text(p['code'], style: theme.textTheme.bodySmall),
                Text(
                  max != null && max > (p['price_cents'] as num)
                      ? '$price – ${max.toCurrency(c.currency)}'
                      : price,
                  style: theme.textTheme.titleMedium,
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    Text(
                      (published ? 'pd_chip_published' : 'pd_chip_unpublished')
                          .tr,
                    ),
                    if (productFlag(p['is_featured']))
                      Icon(
                        Icons.star_rounded,
                        size: 18,
                        semanticLabel: 'pd_chip_favorite'.tr,
                        color: theme.colorScheme.primary,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
