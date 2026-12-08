import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/network_cached_image_widget.dart';
import '../sale_screen_settings.dart';

class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.name,
    required this.price,
    required this.onTap,
    this.orderedQuantity = 0,
    this.code,
    this.imageUrl,
    this.layout = ProductCardLayout.imageTop,
    this.settings = const SaleScreenSettings(),
    this.isFavorite = false,
    this.onFavoriteTap,
  });

  static const _photoHeight = 88.0;
  static const _sidePhotoSize = 76.0;
  static const _favoriteSize = 36.0;

  static double gridExtent(
    BuildContext context, [
    ProductCardLayout layout = ProductCardLayout.imageTop,
    SaleScreenSettings settings = const SaleScreenSettings(),
  ]) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final scale = textScale.clamp(1.0, double.infinity);
    final extra = ((settings.productNameSize - 14).clamp(0, 10) * 2 +
        (settings.productPriceSize - 16).clamp(0, 8)) * 1.45 * scale;
    return extra + switch (layout) {
      ProductCardLayout.imageTop =>
        (settings.showProductImages ? _photoHeight : 0) +
            20 +
            (settings.showProductImages ? 76 : 92) * scale,
      ProductCardLayout.imageLeft => 20 + 92 * scale,
    };
  }

  final String name;
  final String price;
  final num orderedQuantity;
  final String? code;
  final String? imageUrl;
  final VoidCallback onTap;
  final ProductCardLayout layout;
  final SaleScreenSettings settings;
  final bool isFavorite;
  final VoidCallback? onFavoriteTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final type = theme.textTheme;
    final productCode = code?.trim() ?? '';
    final imageLeft = layout == ProductCardLayout.imageLeft;
    final codeStyle = type.labelSmall?.copyWith(color: colors.onSurfaceVariant);
    final favoriteShadows =
        settings.showProductImages && imageUrl?.trim().isNotEmpty == true
        ? [Shadow(color: colors.surface.withValues(alpha: .75), blurRadius: 3)]
        : null;
    Widget orderedBadge() => DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.primary,
        shape: StadiumBorder(side: BorderSide(color: colors.onPrimary)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '×$orderedQuantity',
            semanticsLabel: "${'cart_total_quantity'.tr} $orderedQuantity",
            style: type.labelSmall?.copyWith(
              color: colors.onPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
    final photo = settings.showProductImages
        ? ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetworkCachedImageWidget(
                  imageUrl: imageUrl,
                  cacheWidth: imageLeft ? 240 : 480,
                  label: name,
                ),
                if (!imageLeft && productCode.isNotEmpty)
                  PositionedDirectional(
                    top: 8,
                    start: 8,
                    end: onFavoriteTap == null ? 8 : _favoriteSize + 8,
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface.withValues(alpha: .9),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          productCode,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: codeStyle,
                        ),
                      ),
                    ),
                  ),
                if (orderedQuantity > 0)
                  PositionedDirectional(
                    start: 4,
                    end: 4,
                    bottom: 4,
                    child: Align(
                      alignment: AlignmentDirectional.bottomEnd,
                      child: orderedBadge(),
                    ),
                  ),
              ],
            ),
          )
        : null;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if ((imageLeft || !settings.showProductImages) &&
            (productCode.isNotEmpty ||
                (!settings.showProductImages && orderedQuantity > 0)))
          Row(
            children: [
              Expanded(
                child: productCode.isEmpty
                    ? const SizedBox.shrink()
                    : Text(
                        productCode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: codeStyle,
                      ),
              ),
              if (!settings.showProductImages && orderedQuantity > 0)
                orderedBadge(),
            ],
          ),
        Text(
          name,
          style: type.titleSmall?.copyWith(fontWeight: FontWeight.w600, fontSize: settings.productNameSize.toDouble()),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const Spacer(),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            price,
            style: type.titleMedium?.copyWith(
              color: settings.productPriceColor == null ? colors.primary :
                  Color(0xff000000 | int.parse(settings.productPriceColor!.substring(1), radix: 16)),
              fontSize: settings.productPriceSize.toDouble(),
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
          ),
        ),
      ],
    );

    final content = imageLeft
        ? Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              spacing: 10,
              children: [
                if (photo != null)
                  SizedBox.square(dimension: _sidePhotoSize, child: photo),
                Expanded(child: details),
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (photo != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                  child: SizedBox(height: _photoHeight, child: photo),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: details,
                ),
              ),
            ],
          );

    return Card(
      margin: EdgeInsets.zero,
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MergeSemantics(
            child: Semantics(
              button: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  content,
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: onTap),
                  ),
                ],
              ),
            ),
          ),
          if (onFavoriteTap != null)
            PositionedDirectional(
              top: imageLeft ? 12 : 10,
              start: imageLeft ? _sidePhotoSize + 4 - _favoriteSize : null,
              end: imageLeft ? null : 10,
              child: Material(
                type: MaterialType.transparency,
                child: IconButton(
                  tooltip: (isFavorite
                          ? 'catalog_remove_favorite'
                          : 'catalog_add_favorite')
                      .tr,
                  isSelected: isFavorite,
                  iconSize: 16,
                  icon: Icon(
                    Icons.favorite_border_rounded,
                    color: colors.onSurfaceVariant.withValues(alpha: .72),
                    shadows: favoriteShadows,
                  ),
                  selectedIcon: Icon(
                    Icons.favorite_rounded,
                    color: colors.error,
                    shadows: favoriteShadows,
                  ),
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(_favoriteSize),
                    minimumSize: const Size.square(_favoriteSize),
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onFavoriteTap,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
