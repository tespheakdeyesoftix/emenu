import 'package:flutter/material.dart';

class CartColors extends ThemeExtension<CartColors> {
  const CartColors({
    required this.infoChip,
    required this.orderHeader,
    required this.onOrderHeader,
    required this.compactFooter,
  });

  final Color infoChip;
  final Color orderHeader;
  final Color onOrderHeader;
  final Color compactFooter;

  static CartColors of(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return theme.extension<CartColors>() ??
        CartColors(
          infoChip: colors.secondaryContainer,
          orderHeader: colors.inverseSurface,
          onOrderHeader: colors.onInverseSurface,
          compactFooter: colors.primary,
        );
  }

  @override
  CartColors copyWith({
    Color? infoChip,
    Color? orderHeader,
    Color? onOrderHeader,
    Color? compactFooter,
  }) => CartColors(
    infoChip: infoChip ?? this.infoChip,
    orderHeader: orderHeader ?? this.orderHeader,
    onOrderHeader: onOrderHeader ?? this.onOrderHeader,
    compactFooter: compactFooter ?? this.compactFooter,
  );

  @override
  CartColors lerp(CartColors? other, double t) {
    if (other == null) return this;
    return CartColors(
      infoChip: Color.lerp(infoChip, other.infoChip, t)!,
      orderHeader: Color.lerp(orderHeader, other.orderHeader, t)!,
      onOrderHeader: Color.lerp(onOrderHeader, other.onOrderHeader, t)!,
      compactFooter: Color.lerp(compactFooter, other.compactFooter, t)!,
    );
  }
}
