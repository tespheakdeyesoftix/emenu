import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import '../../../../core/currency_format.dart';
import '../../../../helpers/helper.dart';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../cart_line.dart';
import '../employee_commission.dart';
import '../../../../core/pricing.dart';
import '../../../../shared/network_cached_image_widget.dart';
import '../../../../shared/app_theme.dart';
import 'employee_avatar.dart';

class CartItemRow extends StatelessWidget {
  const CartItemRow({
    super.key,
    required this.line,
    this.productLanguage,
    required this.statusColor,
    required this.amountAfterDiscount,
    required this.discountAmount,
    required this.currency,
    required this.selected,
    required this.onSelect,
    required this.onQuantity,
    required this.onEditQuantity,
    this.actions,
    this.employeePhoto,
    this.onRemoveEmployee,
    this.showProductImage = true,
  });

  final CartLine line;
  final String? productLanguage;
  final Color statusColor;
  final int amountAfterDiscount;
  final int discountAmount;
  final String currency;
  final bool selected;
  final VoidCallback onSelect;
  final ValueChanged<num>? onQuantity;
  final VoidCallback? onEditQuantity;
  final Widget? actions;
  final Future<Uint8List?>? Function(String)? employeePhoto;
  final ValueChanged<String>? onRemoveEmployee;
  final bool showProductImage;

  static const _quantityHeight = 28.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final type = theme.textTheme;
    final scroll = ScrollConfiguration.of(context);
    final assignments = <String, List<EmployeeCommission>>{};
    for (final commission in line.commissions ?? const <EmployeeCommission>[]) {
      (assignments[commission.employeeId] ??= []).add(commission);
    }
    final name = line.name(productLanguage ?? Get.locale?.languageCode ?? 'km');
    final code = line.product['code']?.toString().trim();
    final portion = line.portion;
    final portionLabel = portion == null
        ? line.product['unit']?.toString().trim()
        : catalogLabel(portion);
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 4),
      elevation: 0,
      color: selected ? colors.primaryContainer : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            selected: selected,
            child: InkWell(
              onTap: line.voided ? null : onSelect,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    if (showProductImage)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox.square(
                          dimension: 32,
                          child: NetworkCachedImageWidget(
                            imageUrl: line.product['image_url']?.toString(),
                            cacheWidth: 96,
                            label: name,
                          ),
                        ),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            code == null || code.isEmpty || code == name
                                ? name
                                : '$code · $name',
                            style: type.titleSmall,
                          ),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 5,
                            runSpacing: 2,
                            children: [
                              _tag(
                                context,
                                (line.voided
                                        ? 'sales_void'
                                        : line.submitted
                                        ? 'sales_submitted'
                                        : 'cart_new_line')
                                    .tr,
                                color: statusColor,
                              ),
                              if (portionLabel?.isNotEmpty ?? false)
                                _tag(context, portionLabel!),
                              if (line.isFree)
                                _tag(
                                  context,
                                  'cart_free'.tr,
                                  color: AppColors.success,
                                ),
                              Text(
                                '${line.quantity} × ${line.unit.toMinorCurrency(currency)}',
                                style: type.labelSmall?.copyWith(
                                  color: selected
                                      ? colors.onPrimaryContainer
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          if (line.modifiers.isNotEmpty)
                            Text(
                              line.modifiers
                                  .map((option) {
                                    final label = catalogLabel(option);
                                    final price = option['price_minor'] as int;
                                    return price == 0 || line.isFree
                                        ? label
                                        : '$label (${price.toMinorCurrency(currency)})';
                                  })
                                  .join(', '),
                              style: type.bodySmall,
                            ),
                          if (line.note != null)
                            Text(line.note!, style: type.bodySmall),
                          if (line.hasDiscount)
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: "${'cart_discount'.tr} · "),
                                  TextSpan(
                                    text: displayDiscount(
                                      -discountAmount,
                                      currency,
                                      rateBps: line.discountBps,
                                    ),
                                    style: TextStyle(color: colors.error),
                                  ),
                                  if (line.discountNote case final note?)
                                    TextSpan(text: ' · $note'),
                                ],
                              ),
                              style: type.bodySmall,
                            ),
                          if (line.freeReason case final reason?)
                            Text(
                              '${'cart_free'.tr} · $reason',
                              style: type.bodySmall,
                            ),
                          if (line.order['void_reason']
                              case final String reason)
                            Text(reason, style: type.bodySmall),
                        ],
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 128),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        spacing: 2,
                        children: [
                          Text(
                            amountAfterDiscount.toMinorCurrency(currency),
                            style: type.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              decoration: line.voided
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: selected
                                  ? colors.onPrimaryContainer
                                  : colors.primary,
                            ),
                            textAlign: TextAlign.end,
                          ),
                          if (!line.voided)
                            DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: StadiumBorder(
                                  side: BorderSide(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                                color: colors.surface,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _step(-1),
                                  Flexible(
                                    child: InkWell(
                                      onTap: onEditQuantity,
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minWidth: 20,
                                          minHeight: _quantityHeight,
                                        ),
                                        child: Center(
                                          widthFactor: 1,
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              '${line.quantity}',
                                              style: type.labelLarge?.copyWith(
                                                fontWeight: FontWeight.w700,
                                                color: onEditQuantity == null
                                                    ? theme.disabledColor
                                                    : null,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  _step(1),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (assignments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 3),
              child: ScrollConfiguration(
                behavior: scroll.copyWith(
                  dragDevices: {...scroll.dragDevices, PointerDeviceKind.mouse},
                ),
                child: SingleChildScrollView(
                  key: const ValueKey('cart-employee-assignments'),
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 4,
                    children: [
                      for (final rows in assignments.values)
                        _employeeChip(context, rows),
                    ],
                  ),
                ),
              ),
            ),
          if (actions != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 5),
              child: actions,
            ),
        ],
      ),
    );
  }

  Widget _employeeChip(BuildContext context, List<EmployeeCommission> rows) {
    final employee = rows.first;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final remove = selected ? onRemoveEmployee : null;
    final rates = [
      for (final row in rows)
        [
          if (row.type == CommissionRateType.overtime) 'commission_ot_short'.tr,
          row.rate.toMinorCurrency(currency),
        ].join(' '),
    ].join(' · ');
    final details = [
      employee.employeeName,
      for (final row in rows)
        [
          row.type.label.tr,
          row.rate.toMinorCurrency(currency),
          if (row.durationMinutes case final minutes?)
            'commission_duration_minutes'.trParams({'count': '$minutes'}),
        ].join(' · '),
    ].join('\n');
    return Material(
      key: ValueKey('cart-employee-${employee.employeeId}'),
      color: colors.surfaceContainerLow,
      shape: StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          8,
          3,
          remove == null ? 8 : 3,
          3,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            EmployeeAvatar(
              name: employee.employeeName,
              photo: employeePhoto?.call(employee.employeeId),
              size: 22,
            ),
            Tooltip(
              message: details,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(
                      employee.employeeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                  Text(
                    rates,
                    maxLines: 1,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (remove != null)
              IconButton(
                tooltip: 'remove'.tr,
                onPressed: () => remove(employee.employeeId),
                icon: const Icon(Icons.close, size: 16),
                style: IconButton.styleFrom(
                  minimumSize: Size.zero,
                  fixedSize: const Size.square(36),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _step(int delta) => IconButton(
    style: IconButton.styleFrom(
      minimumSize: Size.zero,
      fixedSize: const Size.square(_quantityHeight),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    padding: EdgeInsets.zero,
    tooltip: (delta < 0 ? 'cart_decrease' : 'cart_increase').tr,
    icon: Icon(delta < 0 ? Icons.remove : Icons.add, size: 16),
    onPressed:
        onQuantity != null &&
            validSaleQuantity(normalizedQuantity(line.quantity + delta))
        ? () => onQuantity!(normalizedQuantity(line.quantity + delta))
        : null,
  );

  Widget _tag(BuildContext context, String label, {Color? color}) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: color ?? Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1, horizontal: 5),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color == null
                  ? null
                  : color.computeLuminance() > 0.179
                  ? Colors.black
                  : Colors.white,
              fontWeight: color == null ? null : FontWeight.w700,
            ),
          ),
        ),
      );
}
